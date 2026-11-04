@preconcurrency import AVFoundation
import AVKit
import SwiftUI
import CastleKit

/// AirPlay through AVFoundation (ADR 0004). The OS owns discovery and the connection: the user picks a
/// route in `AVRoutePickerView`, and an `AVPlayer` with external playback plays on it.
struct AirPlayAdapter: ReceiverAdapter {
    let endpointProtocol: EndpointProtocol = .airplay
    let mediaServer: MediaServer

    /// AVPlayer formats. AirPlay from an app plays video and audio; photos would need Screen Mirroring,
    /// so `image` is not offered and each photo is refused with its reason.
    static let capabilities = Capabilities(
        kinds: [.video, .audio], formats: [.hls, .progressive],
        containers: [.mp4, .mov, .mp3, .aac, .wav, .flac],
        videoCodecs: ["h264", "hevc"], audioCodecs: ["aac", "mp3", "alac", "ac3", "eac3", "flac"],
        textTrackFormats: [], queue: false, seek: true, volume: false, requestHeaders: false)

    static let receiverId = "airplay:system"

    /// The synthetic receiver for the system route.
    static func receiver(routeName: String?) -> Receiver {
        Receiver(id: receiverId, name: routeName ?? String(localized: "AirPlay"), kind: .appletv,
                 endpoints: [Endpoint(.airplay, host: "", capabilities: capabilities)])
    }

    func capabilities(for endpoint: Endpoint) async throws -> Capabilities { Self.capabilities }

    func connect(to endpoint: Endpoint) async throws -> any Connection {
        await AirPlayConnection(mediaServer: mediaServer)
    }
}

/// Watches the audio route so the UI knows whether an AirPlay device is selected.
@MainActor @Observable
final class AirPlayRouteMonitor {
    private(set) var isAirPlayActive = false
    private(set) var routeName: String?
    private(set) var routesAvailable = false

    @ObservationIgnored private let detector = AVRouteDetector()
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var detectorObservation: NSKeyValueObservation?

    init() {
        detector.isRouteDetectionEnabled = true
        detectorObservation = detector.observe(\.multipleRoutesDetected, options: [.initial, .new]) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
        let token = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { @Sendable [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        observers.append(token)
        refresh()
    }

    func refresh() {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let airplay = outputs.first { $0.portType == .airPlay }
        isAirPlayActive = airplay != nil
        routeName = airplay?.portName
        routesAvailable = detector.multipleRoutesDetected
    }
}

/// The system route picker, wrapped for SwiftUI.
struct AirPlayRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = true
        view.tintColor = UIColor(CastleColors.light.onSurface2)
        view.activeTintColor = UIColor(CastleColors.light.primary)
        view.backgroundColor = .clear
        view.accessibilityLabel = String(localized: "Choose an AirPlay device")
        return view
    }

    func updateUIView(_ view: AVRoutePickerView, context: Context) {
        let dark = context.environment.colorScheme == .dark
        view.tintColor = UIColor(dark ? CastleColors.dark.onSurface2 : CastleColors.light.onSurface2)
        view.activeTintColor = UIColor(dark ? CastleColors.dark.primary : CastleColors.light.primary)
    }
}

/// One AVPlayer playing on the selected AirPlay route. Single item: CastSession keeps the queue.
@MainActor
final class AirPlayConnection: Connection {
    private let player = AVPlayer()
    private let mediaServer: MediaServer
    private var current: MediaItem?
    private var continuation: AsyncStream<Status>.Continuation?
    private var seq = 0
    private var lastState: PlaybackState = .idle
    private var itemError: PlaybackError?
    private var ended = false
    private var observations: [NSKeyValueObservation] = []
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?

    init(mediaServer: MediaServer) {
        self.mediaServer = mediaServer
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        player.automaticallyWaitsToMinimizeStalling = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)

        observations.append(player.observe(\.timeControlStatus, options: [.new]) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.emit() }
        })
        observations.append(player.observe(\.isExternalPlaybackActive, options: [.new]) { @Sendable [weak self] _, _ in
            Task { @MainActor in self?.emit() }
        })
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { @Sendable [weak self] _ in
            MainActor.assumeIsolated { self?.emit(positionOnly: true) }
        }
    }

    var capabilities: Capabilities { AirPlayAdapter.capabilities }

    /// True when the video is actually on the TV, not on this phone's screen.
    var isExternal: Bool { player.isExternalPlaybackActive }

    func statusUpdates() async -> AsyncStream<Status> {
        continuation?.finish()
        let (stream, c) = AsyncStream.makeStream(of: Status.self, bufferingPolicy: .bufferingNewest(4))
        continuation = c
        c.yield(makeStatus())
        return stream
    }

    func send(_ command: Command) async throws -> Status {
        switch command.action {
        case let .load(items, startIndex, startPositionMs, autoplay):
            let item = items[min(max(0, startIndex ?? 0), items.count - 1)]
            try load(item)
            if let start = startPositionMs, start > 0 {
                seek(toMs: start)
            }
            if autoplay ?? true { player.play() }
        case .play:
            guard current != nil else { throw AdapterError.receiver(String(localized: "Nothing is loaded.")) }
            if ended {
                ended = false
                seek(toMs: 0)
            }
            player.play()
        case .pause:
            player.pause()
        case .stop:
            player.pause()
            player.replaceCurrentItem(with: nil)
            current = nil
            ended = false
        case let .seek(target):
            guard let current, !current.isLive else { throw AdapterError.unsupported(.seek) }
            let now = Int(player.currentTime().seconds.isFinite ? player.currentTime().seconds * 1000 : 0)
            let ms: Int
            switch target {
            case let .absolute(p): ms = p
            case let .relative(d): ms = max(0, now + d)
            }
            ended = false
            seek(toMs: ms)
        default:
            throw AdapterError.unsupported(command.action.type)
        }
        emit()
        return makeStatus()
    }

    func close() async {
        player.pause()
        player.replaceCurrentItem(with: nil)
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        for token in [endObserver, failObserver].compactMap({ $0 }) { NotificationCenter.default.removeObserver(token) }
        observations.removeAll()
        continuation?.finish()
        continuation = nil
    }

    // MARK: -

    /// The completion-handler form keeps the non-Sendable player on the main actor (the async form
    /// would send it off the actor under Swift 6 region checking).
    private func seek(toMs ms: Int) {
        player.seek(to: CMTime(value: CMTimeValue(ms), timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { @Sendable [weak self] _ in
            Task { @MainActor in self?.emit() }
        }
    }

    private func load(_ item: MediaItem) throws {
        guard let remote = item.urlValue else { throw AdapterError.receiver(String(localized: "This item has no address.")) }
        // Files served by this phone play straight from disk; AVPlayer streams them to the route.
        let url = mediaServer.localFile(for: remote) ?? remote
        // Web streams found by Find video may need the page's cookies (ADR 0011). AVURLAsset takes them
        // through the documented AVURLAssetHTTPCookiesKey; Castle does not use the undocumented
        // header-dictionary option, so a stream that needs Referer/Origin is refused before it gets here.
        let cookies = AirPlayCookieHandOff.shared.cookies(forItem: item.id, url: remote)
        let asset = cookies.isEmpty ? AVURLAsset(url: url) : AVURLAsset(url: url, options: [AVURLAssetHTTPCookiesKey: cookies])
        let playerItem = AVPlayerItem(asset: asset)
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let failObserver { NotificationCenter.default.removeObserver(failObserver) }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: playerItem, queue: .main) { @Sendable [weak self] _ in
            MainActor.assumeIsolated {
                self?.ended = true
                self?.emit()
            }
        }
        failObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: playerItem, queue: .main) { @Sendable [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.itemError = PlaybackError(code: .network, message: String(localized: "The video stopped loading."), itemId: self.current?.id)
                self.emit()
            }
        }
        observations.append(playerItem.observe(\.status, options: [.new]) { @Sendable [weak self] item, _ in
            let failed = item.status == .failed
            let message = item.error?.localizedDescription
            Task { @MainActor in
                guard let self else { return }
                if failed {
                    self.itemError = PlaybackError(code: .unsupportedFormat, message: String((message ?? String(localized: "This item can't be played.")).prefix(500)), itemId: self.current?.id)
                }
                self.emit()
            }
        })
        current = item
        itemError = nil
        ended = false
        player.replaceCurrentItem(with: playerItem)
    }

    private func state() -> PlaybackState {
        guard current != nil else { return .idle }
        if itemError != nil { return .error }
        if ended { return .ended }
        switch player.timeControlStatus {
        case .playing: return .playing
        case .waitingToPlayAtSpecifiedRate: return .buffering
        case .paused: return player.currentItem?.status == .readyToPlay ? .paused : .loading
        @unknown default: return .paused
        }
    }

    private func makeStatus() -> Status {
        let st = state()
        let pos = player.currentTime().seconds
        let dur = player.currentItem?.duration.seconds ?? .nan
        let live = current?.isLive == true || (dur.isInfinite)
        return Status(
            seq: seq, state: st,
            positionMs: pos.isFinite ? max(0, Int(pos * 1000)) : 0,
            durationMs: dur.isFinite ? Int(dur * 1000) : current?.durationMs,
            live: live, index: current == nil ? nil : 0, itemId: current?.id,
            queue: current.map { [$0] } ?? [], error: st == .error ? itemError : nil,
            updatedAt: Int(Date().timeIntervalSince1970 * 1000))
    }

    private func emit(positionOnly: Bool = false) {
        let st = state()
        if st != lastState {
            seq += 1
            lastState = st
        } else if positionOnly && st != .playing {
            return
        }
        continuation?.yield(makeStatus())
    }
}
