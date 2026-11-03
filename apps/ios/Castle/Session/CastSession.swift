import Foundation
import Observation
import CastleKit

/// One active cast session (architecture: Session, `CastSession`): the queue, the receiver's
/// status, commands and reconnection. For receivers without a native queue (AirPlay, DLNA)
/// it keeps an `AppQueue` and loads the next item when the current one ends.
@MainActor @Observable
final class CastSession: Identifiable {
    enum Phase: Equatable {
        case connecting
        case active
        /// The status stream dropped; the connection is retrying.
        case reconnecting
        case failed(String)
        case stopped
    }

    let id = UUID()
    let receiver: Receiver
    let endpoint: Endpoint
    private(set) var capabilities: Capabilities
    private(set) var phase: Phase = .connecting
    private(set) var status: Status?
    /// Local time the last status arrived, for interpolating the position between updates.
    private(set) var statusReceivedAt = Date()
    /// The last command failure, in words.
    var lastError: String?
    /// Items left out by the compatibility check, with reasons (spec F3).
    private(set) var refused: [(item: MediaItem, reason: IncompatibilityReason)] = []

    @ObservationIgnored private let adapter: any ReceiverAdapter
    @ObservationIgnored private let senderId: String
    @ObservationIgnored private var connection: (any Connection)?
    @ObservationIgnored private var appQueue: AppQueue?
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    /// True once the current app-queue item has been seen playing, so a renderer's initial
    /// STOPPED is not mistaken for the item ending.
    @ObservationIgnored private var sawPlaybackOfCurrent = false
    @ObservationIgnored var onStatus: ((CastSession) -> Void)?

    init(receiver: Receiver, endpoint: Endpoint, adapter: any ReceiverAdapter, senderId: String) {
        self.receiver = receiver
        self.endpoint = endpoint
        self.adapter = adapter
        self.senderId = senderId
        self.capabilities = endpoint.capabilities ?? Capabilities(kinds: [], formats: [], containers: [], queue: false, seek: false, volume: false)
    }

    // MARK: Derived state

    var usesAppQueue: Bool { appQueue != nil }
    var queue: [MediaItem] { status?.queue ?? [] }
    var currentItem: MediaItem? { status?.currentItem }
    var state: PlaybackState { status?.state ?? .idle }
    var isPlaying: Bool { state == .playing || state == .buffering || state == .loading }

    /// Local files play only while this phone's media server runs (spec F6).
    var playsLocalFiles: Bool { queue.contains { $0.origin == .local } }

    /// Another sender is in control and is playing something Castle did not send from here (spec F5).
    var isForeign: Bool {
        guard let controller = status?.controller else { return false }
        return controller != senderId && !(status?.queue.isEmpty ?? true)
    }

    var hasNext: Bool {
        if let appQueue { return appQueue.hasNext }
        guard let s = status, let i = s.index else { return false }
        return i + 1 < s.queue.count || s.repeatMode == .all
    }

    var hasPrevious: Bool { currentItem != nil }

    /// The position now, interpolated while playing.
    func position(at date: Date = Date()) -> Int {
        guard let s = status else { return 0 }
        var p = s.positionMs
        if s.state == .playing { p += Int(date.timeIntervalSince(statusReceivedAt) * 1000) }
        if let d = s.durationMs, d > 0 { p = min(p, d) }
        return max(0, p)
    }

    // MARK: Lifecycle

    /// Connects and follows the receiver without changing what it plays (used for re-attaching, F5).
    func attach() async {
        phase = .connecting
        do {
            let c = try await adapter.connect(to: endpoint)
            connection = c
            capabilities = await c.capabilities
            follow(c)
            phase = .active
        } catch {
            phase = .failed(Self.describe(error))
        }
    }

    /// Connects (if needed) and starts playing `items` in order, leaving out refused ones.
    func start(items: [MediaItem], refused: [(MediaItem, IncompatibilityReason)], startIndex: Int = 0) async {
        self.refused = refused.map { (item: $0.0, reason: $0.1) }
        if connection == nil { await attach() }
        guard let connection, phase == .active, !items.isEmpty else { return }
        do {
            if capabilities.queue {
                appQueue = nil
                apply(try await connection.send(.load(items: items, startIndex: startIndex, startPositionMs: nil, autoplay: true)))
            } else {
                var q = AppQueue()
                try q.load(items, startIndex: startIndex)
                appQueue = q
                try await loadCurrentAppItem()
            }
        } catch {
            lastError = Self.describe(error)
        }
    }

    /// Adds to the end of the queue (or plays, when idle).
    func add(_ items: [MediaItem]) async {
        guard !items.isEmpty else { return }
        if appQueue != nil {
            do {
                if try appQueue?.add(items) != nil { try await loadCurrentAppItem() } else { publishAppQueue() }
            } catch { lastError = Self.describe(error) }
        } else {
            await run(.queueAdd(items: items, position: .end))
        }
    }

    func end() async {
        statusTask?.cancel()
        statusTask = nil
        await connection?.close()
        connection = nil
        phase = .stopped
    }

    // MARK: Commands

    func togglePlay() async {
        await run(isPlaying ? .pause : .play)
    }

    func play() async { await run(.play) }
    func pause() async { await run(.pause) }

    func seek(to ms: Int) async {
        await run(.seek(.absolute(positionMs: max(0, ms))))
    }

    func skip(by deltaMs: Int) async {
        await run(.seek(.relative(deltaMs: deltaMs)))
    }

    func next() async {
        if appQueue != nil {
            do {
                if try appQueue?.next() != nil { try await loadCurrentAppItem() } else { await stopRenderer(); publishAppQueue() }
            } catch { lastError = Self.describe(error) }
        } else {
            await run(.next)
        }
    }

    func previous() async {
        if appQueue != nil {
            do {
                guard let result = try appQueue?.previous(positionMs: position()) else { return }
                if result.restart { await run(.seek(.absolute(positionMs: 0))) } else { try await loadCurrentAppItem() }
            } catch { lastError = Self.describe(error) }
        } else {
            await run(.previous)
        }
    }

    func jump(to itemId: String) async {
        if appQueue != nil {
            do {
                _ = try appQueue?.jump(to: itemId)
                try await loadCurrentAppItem()
            } catch { lastError = Self.describe(error) }
        } else {
            await run(.jump(itemId: itemId))
        }
    }

    func remove(_ itemId: String) async {
        if appQueue != nil {
            do {
                guard let r = try appQueue?.remove([itemId]) else { return }
                if r.currentRemoved {
                    if r.nowPlaying != nil { try await loadCurrentAppItem() } else { await stopRenderer() }
                }
                publishAppQueue()
            } catch { lastError = Self.describe(error) }
        } else {
            await run(.queueRemove(itemIds: [itemId]))
        }
    }

    func move(_ itemId: String, to index: Int) async {
        if appQueue != nil {
            do { try appQueue?.move(itemId, to: index); publishAppQueue() } catch { lastError = Self.describe(error) }
        } else {
            await run(.queueMove(itemId: itemId, toIndex: index))
        }
    }

    func setRepeat(_ mode: RepeatMode) async {
        if appQueue != nil {
            appQueue?.repeatMode = mode
            publishAppQueue()
        } else {
            await run(.setRepeat(mode))
        }
    }

    func setTextTrack(_ trackId: String?) async { await run(.setTextTrack(trackId: trackId)) }
    func setVolume(_ level: Double) async { await run(.setVolume(level: min(1, max(0, level)))) }

    /// Stop clears the receiver queue (spec F6).
    func stop() async {
        appQueue?.clear()
        await run(.stop)
    }

    // MARK: Internals

    private func run(_ action: CommandAction) async {
        guard let connection else {
            lastError = String(localized: "Not connected to \(receiver.name).")
            return
        }
        do {
            apply(try await connection.send(action))
            lastError = nil
        } catch {
            lastError = Self.describe(error)
        }
    }

    private func loadCurrentAppItem() async throws {
        guard let connection, let item = appQueue?.current else { return }
        sawPlaybackOfCurrent = false
        apply(try await connection.send(.load(items: [item], startIndex: 0, startPositionMs: nil, autoplay: true)))
    }

    private func stopRenderer() async {
        guard let connection else { return }
        if let s = try? await connection.send(.stop) { apply(s) }
    }

    private func follow(_ connection: any Connection) {
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            let stream = await connection.statusUpdates()
            for await status in stream {
                guard let self else { return }
                self.phase = .active
                self.apply(status)
                await self.advanceAppQueueIfEnded(status)
            }
            // The stream only finishes when the connection closes or gives up.
            if let self, !Task.isCancelled, self.phase == .active { self.phase = .reconnecting }
        }
    }

    private func advanceAppQueueIfEnded(_ raw: Status) async {
        guard appQueue != nil else { return }
        switch raw.state {
        case .playing, .paused, .buffering:
            sawPlaybackOfCurrent = true
        case .ended:
            guard sawPlaybackOfCurrent else { return }
            sawPlaybackOfCurrent = false
            if appQueue?.itemDidEnd() != nil {
                try? await loadCurrentAppItem()
            } else {
                publishAppQueue()
            }
        default:
            break
        }
    }

    private func apply(_ raw: Status) {
        status = appQueue?.apply(to: raw) ?? raw
        statusReceivedAt = Date()
        onStatus?(self)
    }

    private func publishAppQueue() {
        if let s = status { apply(s) }
    }

    static func describe(_ error: any Error) -> String {
        switch error {
        case let e as CrpClientError:
            switch e {
            case .notPaired: return String(localized: "Pair with this TV first.")
            case .timedOut: return String(localized: "The TV didn't answer in time.")
            case .unreachable: return String(localized: "Castle can't reach the TV. Check that it's on and on the same Wi-Fi.")
            case .invalidResponse: return String(localized: "The TV sent an answer Castle doesn't understand.")
            case .server:
                switch e.code {
                case .conflict: return e.receiverMessage ?? String(localized: "The TV can't do that right now.")
                case .unsupportedMedia: return e.receiverMessage ?? String(localized: "This TV can't play that item.")
                case .unauthorized: return String(localized: "The TV no longer recognises this phone. Pair again.")
                case .rateLimited: return String(localized: "The TV is busy. Try again in a moment.")
                default: return e.receiverMessage ?? String(localized: "The TV refused the request.")
                }
            }
        case let e as AdapterError:
            switch e {
            case let .unavailable(why): return why
            case .notPaired: return String(localized: "Pair with this TV first.")
            case .unsupported: return String(localized: "This TV can't do that.")
            case let .receiver(why): return why
            }
        case let e as AppQueue.QueueError:
            switch e {
            case .emptyQueue: return String(localized: "The queue is empty.")
            case .duplicateId: return String(localized: "That item is already in the queue.")
            case .unknownId: return String(localized: "That item isn't in the queue.")
            }
        default:
            return error.localizedDescription
        }
    }
}
