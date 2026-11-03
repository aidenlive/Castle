import Foundation
import CastleKit

/// Google Cast capabilities of the Default Media Receiver (ADR 0009), from Google's
/// "Supported Media for Google Cast" page. HEVC and 4K depend on the device model.
enum CastCapabilities {
    static func defaultMediaReceiver(model: String?) -> Capabilities {
        let m = (model ?? "").lowercased()
        let uhd = m.contains("ultra") || m.contains("google tv") || m.contains("4k")
        return Capabilities(
            kinds: [.video, .audio, .image],
            formats: [.hls, .dash, .progressive],
            containers: [.mp4, .webm, .mp3, .aac, .flac, .wav, .jpeg, .png, .gif],
            videoCodecs: uhd ? ["h264", "vp8", "vp9", "hevc"] : ["h264", "vp8", "vp9"],
            audioCodecs: ["aac", "mp3", "flac", "opus", "vorbis"],
            textTrackFormats: [.webvtt, .ttml],
            maxVideoHeight: uhd ? 2160 : 1080,
            queue: true, seek: true, volume: true, requestHeaders: false)
    }
}

#if canImport(GoogleCast)
@preconcurrency import GoogleCast

// The Google Cast iOS SDK is linked (CocoaPods or the manual xcframework; docs/guides/ios.md).
// NOTE: not compiled in CI, which builds without the SDK. Review against the SDK version you link.

enum CastRuntime {
    /// Call once at launch, before any discovery.
    @MainActor
    static func configure() {
        let criteria = GCKDiscoveryCriteria(applicationID: BuildConfig.castAppId)
        let options = GCKCastOptions(discoveryCriteria: criteria)
        options.physicalVolumeButtonsWillControlDeviceVolume = true
        options.startDiscoveryAfterFirstTapOnCastButton = false
        GCKCastContext.setSharedInstanceWith(options)
        GCKCastContext.sharedInstance().discoveryManager.startDiscovery()
    }
}

struct CastAdapter: ReceiverAdapter {
    static let isAvailable = true
    let endpointProtocol: EndpointProtocol = .cast

    func capabilities(for endpoint: Endpoint) async throws -> Capabilities {
        endpoint.capabilities ?? CastCapabilities.defaultMediaReceiver(model: nil)
    }

    func connect(to endpoint: Endpoint) async throws -> any Connection {
        guard let deviceId = endpoint.details["castId"] else { throw AdapterError.receiver("Missing Cast device id") }
        let caps = endpoint.capabilities ?? CastCapabilities.defaultMediaReceiver(model: nil)
        return try await CastConnection.start(deviceId: deviceId, capabilities: caps)
    }
}

@MainActor
final class CastConnection: NSObject, Connection, GCKSessionManagerListener, GCKRemoteMediaClientListener {
    private let caps: Capabilities
    private var session: GCKCastSession?
    private var startContinuation: CheckedContinuation<Void, any Error>?
    private var continuation: AsyncStream<Status>.Continuation?
    private var items: [MediaItem] = []
    private var seq = 0
    private var lastState: PlaybackState = .idle

    private init(capabilities: Capabilities) {
        self.caps = capabilities
        super.init()
    }

    static func start(deviceId: String, capabilities: Capabilities) async throws -> CastConnection {
        let c = CastConnection(capabilities: capabilities)
        try await c.startSession(deviceId: deviceId)
        return c
    }

    private func startSession(deviceId: String) async throws {
        let context = GCKCastContext.sharedInstance()
        let manager = context.sessionManager
        manager.add(self)
        if let current = manager.currentCastSession, current.device.deviceID == deviceId {
            attach(current)
            return
        }
        let discovery = context.discoveryManager
        var device: GCKDevice?
        for i in 0..<discovery.deviceCount where discovery.device(at: i).deviceID == deviceId {
            device = discovery.device(at: i)
        }
        guard let device else { throw AdapterError.receiver(String(localized: "Google Cast hasn't found this device yet. Try again in a moment.")) }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, any Error>) in
            startContinuation = c
            if !manager.startSession(with: device) {
                startContinuation = nil
                c.resume(throwing: AdapterError.receiver(String(localized: "Couldn't start a Google Cast session.")))
            }
        }
    }

    private func attach(_ session: GCKCastSession) {
        self.session = session
        session.remoteMediaClient?.add(self)
    }

    private var client: GCKRemoteMediaClient? { session?.remoteMediaClient }

    var capabilities: Capabilities { caps }

    func statusUpdates() async -> AsyncStream<Status> {
        continuation?.finish()
        let (stream, c) = AsyncStream.makeStream(of: Status.self, bufferingPolicy: .bufferingNewest(4))
        continuation = c
        c.yield(makeStatus())
        return stream
    }

    func send(_ command: Command) async throws -> Status {
        guard let client else { throw AdapterError.receiver(String(localized: "The Google Cast session ended.")) }
        switch command.action {
        case let .load(newItems, startIndex, startPositionMs, autoplay):
            items = newItems
            let queue = GCKMediaQueueDataBuilder(queueType: .generic)
            queue.items = newItems.map(Self.queueItem)
            queue.startIndex = UInt(max(0, startIndex ?? 0))
            if let start = startPositionMs { queue.startTime = TimeInterval(start) / 1000 }
            let request = GCKMediaLoadRequestDataBuilder()
            request.queueData = queue.build()
            request.autoplay = NSNumber(value: autoplay ?? true)
            client.loadMedia(with: request.build())
        case .play: client.play()
        case .pause: client.pause()
        case .stop:
            client.stop()
            items = []
        case let .seek(target):
            let options = GCKMediaSeekOptions()
            switch target {
            case let .absolute(ms): options.interval = TimeInterval(ms) / 1000
            case let .relative(ms): options.interval = TimeInterval(ms) / 1000; options.relative = true
            }
            client.seek(with: options)
        case .next: client.queueNextItem()
        case .previous: client.queuePreviousItem()
        case let .jump(itemId):
            guard let castId = castItemId(for: itemId) else { throw AdapterError.receiver(String(localized: "That item isn't in the queue.")) }
            client.queueJumpToItem(withID: castId)
        case let .queueAdd(newItems, _):
            items += newItems
            client.queueInsert(newItems.map(Self.queueItem), beforeItemWithID: kGCKMediaQueueInvalidItemID)
        case let .queueRemove(ids):
            let castIds = ids.compactMap(castItemId(for:)).map { NSNumber(value: $0) }
            client.queueRemoveItems(withIDs: castIds)
            items.removeAll { ids.contains($0.id) }
        case let .setRepeat(mode):
            client.queueSetRepeatMode(mode == .one ? .single : mode == .all ? .all : .off)
        case let .setTextTrack(trackId):
            let ids = trackId.flatMap { id in items.flatMap { $0.textTracks ?? [] }.firstIndex { $0.id == id } }.map { [NSNumber(value: $0 + 1)] } ?? []
            client.setActiveTrackIDs(ids)
        case let .setVolume(level):
            client.setStreamVolume(Float(level))
        default:
            throw AdapterError.unsupported(command.action.type)
        }
        return makeStatus()
    }

    func close() async {
        client?.remove(self)
        GCKCastContext.sharedInstance().sessionManager.remove(self)
        continuation?.finish()
        continuation = nil
    }

    // MARK: Listeners (the SDK calls these on the main thread)

    nonisolated func sessionManager(_ sessionManager: GCKSessionManager, didStart session: GCKCastSession) {
        MainActor.assumeIsolated {
            attach(session)
            startContinuation?.resume()
            startContinuation = nil
        }
    }

    nonisolated func sessionManager(_ sessionManager: GCKSessionManager, didFailToStart session: GCKCastSession, withError error: any Error) {
        let message = error.localizedDescription
        MainActor.assumeIsolated {
            startContinuation?.resume(throwing: AdapterError.receiver(message))
            startContinuation = nil
        }
    }

    nonisolated func sessionManager(_ sessionManager: GCKSessionManager, didEnd session: GCKCastSession, withError error: (any Error)?) {
        MainActor.assumeIsolated {
            self.session = nil
            emit()
        }
    }

    nonisolated func remoteMediaClient(_ client: GCKRemoteMediaClient, didUpdate mediaStatus: GCKMediaStatus?) {
        MainActor.assumeIsolated { emit() }
    }

    // MARK: Translation

    private static func queueItem(_ item: MediaItem) -> GCKMediaQueueItem {
        let url = item.urlValue ?? URL(string: "about:blank")!
        let info = GCKMediaInformationBuilder(contentURL: url)
        info.contentID = item.url
        info.contentType = item.mimeType ?? Dlna.mimeType(for: item)
        info.streamType = item.isLive ? .live : .buffered
        let type: GCKMediaMetadataType = item.kind == .audio ? .musicTrack : item.kind == .image ? .photo : .movie
        let metadata = GCKMediaMetadata(metadataType: type)
        metadata.setString(item.title, forKey: kGCKMetadataKeyTitle)
        if let subtitle = item.subtitle { metadata.setString(subtitle, forKey: kGCKMetadataKeySubtitle) }
        if let art = item.artworkUrl.flatMap(URL.init(string:)) { metadata.addImage(GCKImage(url: art, width: 480, height: 270)) }
        info.metadata = metadata
        if let d = item.durationMs { info.streamDuration = TimeInterval(d) / 1000 }
        info.mediaTracks = (item.textTracks ?? []).enumerated().map { i, t in
            GCKMediaTrack(identifier: i + 1, contentIdentifier: t.url, contentType: t.format == .ttml ? "application/ttml+xml" : "text/vtt",
                          type: .text, textSubtype: .subtitles, name: t.label ?? t.language, languageCode: t.language, customData: nil)
        }
        let q = GCKMediaQueueItemBuilder()
        q.mediaInformation = info.build()
        q.autoplay = true
        if item.kind == .image { q.preloadTime = 2 }
        q.customData = ["castleId": item.id]
        return q.build()
    }

    private func castItemId(for itemId: String) -> UInt? {
        guard let status = client?.mediaStatus else { return nil }
        for i in 0..<status.queueItemCount {
            if let q = status.queueItem(at: i), (q.customData as? [String: Any])?["castleId"] as? String == itemId { return q.itemID }
        }
        return nil
    }

    private func makeStatus() -> Status {
        guard let client, let ms = client.mediaStatus else {
            return Status(seq: seq, state: .idle, positionMs: 0, queue: items, updatedAt: Int(Date().timeIntervalSince1970 * 1000))
        }
        let state: PlaybackState
        switch ms.playerState {
        case .playing: state = .playing
        case .paused: state = .paused
        case .buffering: state = .buffering
        case .loading: state = .loading
        case .idle: state = ms.idleReason == .finished ? .ended : ms.idleReason == .error ? .error : .idle
        default: state = .idle
        }
        if state != lastState { seq += 1; lastState = state }
        let current = ms.queueItem(withItemID: ms.currentItemID)
        let currentId = (current?.customData as? [String: Any])?["castleId"] as? String
        let duration = ms.mediaInformation?.streamDuration ?? .nan
        let position = client.approximateStreamPosition()
        return Status(
            seq: seq, state: state,
            positionMs: position.isFinite ? max(0, Int(position * 1000)) : 0,
            durationMs: duration.isFinite ? Int(duration * 1000) : nil,
            live: ms.mediaInformation?.streamType == .live,
            index: currentId.flatMap { id in items.firstIndex { $0.id == id } },
            itemId: currentId, queue: items,
            repeatMode: ms.queueRepeatMode == .single ? .one : ms.queueRepeatMode == .all ? .all : .off,
            volume: Double(ms.volume),
            error: state == .error ? PlaybackError(code: .unknown, message: String(localized: "The Chromecast couldn't play this item."), itemId: currentId) : nil,
            updatedAt: Int(Date().timeIntervalSince1970 * 1000))
    }

    private func emit() {
        continuation?.yield(makeStatus())
    }
}

#else

/// This build has no Google Cast SDK (it is distributed by CocoaPods or as an xcframework, not SPM).
/// Cast devices still appear (Bonjour finds them), and tapping one says so plainly.
enum CastRuntime {
    @MainActor static func configure() {}
}

struct CastAdapter: ReceiverAdapter {
    static let isAvailable = false
    let endpointProtocol: EndpointProtocol = .cast

    func capabilities(for endpoint: Endpoint) async throws -> Capabilities {
        endpoint.capabilities ?? CastCapabilities.defaultMediaReceiver(model: nil)
    }

    func connect(to endpoint: Endpoint) async throws -> any Connection {
        throw AdapterError.unavailable(String(localized: "Google Cast unavailable in this build"))
    }
}
#endif
