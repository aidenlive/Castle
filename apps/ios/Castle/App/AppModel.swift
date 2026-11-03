import Foundation
import Observation
@preconcurrency import Network
import UIKit
import CastleKit

/// App state: receivers, the active session, sheets, permission and network states.
@MainActor @Observable
final class AppModel {
    enum DiscoveryPhase: Equatable { case searching, settled }
    enum NetworkState: Equatable { case wifi, noWifi, unknown }

    /// Something the user picked a receiver for: media sources, or items waiting from the share sheet.
    struct SourcesRequest: Identifiable {
        let id = UUID()
        let receiver: Receiver
    }

    struct Notice: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let message: String
    }

    // Observed state
    private(set) var receivers: [Receiver] = []
    private(set) var phase: DiscoveryPhase = .searching
    private(set) var network: NetworkState = .unknown
    private(set) var localNetworkDenied = false
    private(set) var paired: [PairedReceiver] = []
    private(set) var session: CastSession?
    /// Share-sheet items waiting for a receiver.
    private(set) var pendingShare: [ShareInbox.Entry] = []
    var pairing: PairingFlow?
    var sourcesRequest: SourcesRequest?
    var showNowPlaying = false
    var showAddByAddress = false
    var notice: Notice?
    var isShowingNotice: Bool {
        get { notice != nil }
        set { if !newValue { notice = nil } }
    }
    let airPlay = AirPlayRouteMonitor()

    // Services
    @ObservationIgnored let registry = ReceiverRegistry()
    @ObservationIgnored let pairingStore = KeychainPairingStore()
    @ObservationIgnored let mediaServer = MediaServer()
    @ObservationIgnored let sender: SenderIdentity
    @ObservationIgnored private(set) var discovery: DiscoveryService!
    @ObservationIgnored private let nowPlaying = NowPlayingCenter()
    @ObservationIgnored private let pathMonitor = NWPathMonitor(requiredInterfaceType: .wifi)
    @ObservationIgnored private var registryTask: Task<Void, Never>?
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var started = false

    init() {
        sender = SenderProfile.current()
        discovery = DiscoveryService(registry: registry, pairingStore: pairingStore)
        discovery.onSignal = { [weak self] signal in self?.handle(signal) }
    }

    var ready: [Receiver] { receivers.filter(\.isReady) }
    var nearby: [Receiver] { receivers.filter { !$0.isReady } }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        CastRuntime.configure()
        let registry = registry
        registryTask = Task { [weak self] in
            for await snapshot in await registry.updates() {
                self?.receivers = snapshot
            }
        }
        pathMonitor.pathUpdateHandler = { @Sendable [weak self] path in
            let wifi = path.status == .satisfied
            Task { @MainActor in self?.network = wifi ? .wifi : .noWifi }
        }
        pathMonitor.start(queue: .main)
        Task { await reloadPaired() }
        refresh()
        ingestShareInbox()
    }

    /// Re-runs discovery; after 8 s with nothing found the empty state shows (spec F1).
    func refresh() {
        phase = .searching
        discovery.start()
        settleTask?.cancel()
        settleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.phase = .settled
        }
    }

    func refreshAndWait() async {
        refresh()
        try? await Task.sleep(for: .seconds(2))
    }

    func sceneDidBecomeActive() {
        endBackgroundTask()
        ingestShareInbox()
        airPlay.refresh()
        if started { discovery.scan() }
    }

    /// Keeps the media server alive briefly when backgrounded with local files on a non-AirPlay
    /// receiver. iOS gives about 30 s; after that the TV may stop (the Now Playing screen says so).
    func sceneDidEnterBackground() {
        guard let session, session.playsLocalFiles, session.endpoint.endpointProtocol != .airplay else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Castle media server") { [weak self] in
            MainActor.assumeIsolated { self?.endBackgroundTask() }
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func handle(_ signal: DiscoveryService.Signal) {
        switch signal {
        case .localNetworkDenied: localNetworkDenied = true
        case .localNetworkAllowed: localNetworkDenied = false
        case .scanFinished: break
        }
    }

    func reloadPaired() async {
        paired = await pairingStore.all()
    }

    // MARK: Choosing a receiver

    func select(_ receiver: Receiver) {
        guard let best = receiver.bestEndpoint else { return }
        switch best.endpointProtocol {
        case .crp where best.pairing == .required, .ecp:
            startPairing(receiver)
        case .cast where !CastAdapter.isAvailable:
            notice = Notice(
                title: String(localized: "Google Cast unavailable in this build"),
                message: String(localized: "This copy of Castle was built without the Google Cast SDK, so it can see \(receiver.name) but can't cast to it."))
        default:
            chooseMedia(for: receiver)
        }
    }

    func selectAirPlay() {
        chooseMedia(for: AirPlayAdapter.receiver(routeName: airPlay.routeName))
    }

    private func startPairing(_ receiver: Receiver) {
        let flow = PairingFlow(receiver: receiver, sender: sender, store: pairingStore, registry: registry)
        flow.onPaired = { [weak self] r in
            guard let self else { return }
            Task {
                await self.reloadPaired()
                try? await Task.sleep(for: .milliseconds(600))
                self.pairing = nil
                // Let the pairing sheet finish dismissing before presenting the next one.
                try? await Task.sleep(for: .milliseconds(450))
                self.chooseMedia(for: r)
            }
        }
        pairing = flow
        Task { await flow.begin() }
    }

    private func chooseMedia(for receiver: Receiver) {
        if !pendingShare.isEmpty {
            Task { await castPendingShare(to: receiver) }
        } else {
            sourcesRequest = SourcesRequest(receiver: receiver)
        }
    }

    /// `castle://pair?…` from the TV's QR code.
    func handle(url: URL) {
        guard let link = try? PairingLink.parse(url) else {
            notice = Notice(title: String(localized: "That link isn't a Castle pairing code"),
                            message: String(localized: "Scan the QR code on the Castle screen of your TV."))
            return
        }
        Task {
            do {
                let receiver = try await QRPairing.pair(link, sender: sender, store: pairingStore, registry: registry)
                await reloadPaired()
                chooseMedia(for: receiver)
            } catch {
                notice = Notice(title: String(localized: "Couldn't pair with \(link.name ?? link.host)"), message: Self.pairingErrorText(error))
            }
        }
    }

    static func pairingErrorText(_ error: any Error) -> String {
        if let e = error as? CrpClientError {
            switch e.code {
            case .pinMismatch: return String(localized: "That code doesn't match the one on the TV. Scan the new one.")
            case .pairingExpired: return String(localized: "That code has expired. Scan the new one on the TV.")
            default: break
            }
        }
        return CastSession.describe(error)
    }

    /// "Add by address".
    func add(host: String, port: Int?) async -> [Receiver] {
        await DiscoveryService.probeManual(host: host, port: port, registry: registry, store: pairingStore)
    }

    // MARK: Sessions

    /// The media server's base host, starting the server if needed.
    func mediaHost() async throws -> String {
        guard let host = LocalNetwork.wifiIPv4() else { throw MediaPrepareError.noWifi }
        _ = try await mediaServer.start()
        return host
    }

    func cast(_ prepared: [PreparedMedia], to receiver: Receiver) async {
        guard let endpoint = receiver.bestEndpoint else { return }
        let caps = await capabilities(for: receiver) ?? Dlna.fallbackCapabilities
        let (playable, refused) = CompatibilityCheck.partition(prepared.map { ($0.item, $0.hints) }, against: caps)

        let session: CastSession
        if let current = self.session, current.receiver.id == receiver.id, current.phase == .active {
            session = current
        } else {
            // The files just prepared are already published: keep the media server's tokens.
            await endSession(stopReceiver: false, releaseMedia: false)
            session = CastSession(receiver: receiver, endpoint: endpoint, adapter: adapter(for: endpoint.endpointProtocol), senderId: sender.senderId)
            session.onStatus = { [weak self] s in self?.nowPlaying.update(s) }
            self.session = session
            nowPlaying.attach(session)
        }
        showNowPlaying = !playable.isEmpty
        await session.start(items: playable, refused: refused)
    }

    /// Ends the session. Stop on the Now Playing screen also clears the receiver's queue (spec F6).
    func endSession(stopReceiver: Bool, releaseMedia: Bool = true) async {
        guard let session else { return }
        if stopReceiver { await session.stop() }
        await session.end()
        nowPlaying.detach()
        self.session = nil
        showNowPlaying = false
        if releaseMedia {
            // Every URL issued for this session stops working (ADR 0010).
            mediaServer.revokeAll()
            LocalMediaStore.removeAll()
        }
    }

    /// What the receiver can play: from discovery, or asked of the adapter (DLNA GetProtocolInfo).
    func capabilities(for receiver: Receiver) async -> Capabilities? {
        guard let endpoint = receiver.bestEndpoint else { return nil }
        if let caps = endpoint.capabilities { return caps }
        return try? await adapter(for: endpoint.endpointProtocol).capabilities(for: endpoint)
    }

    func adapter(for p: EndpointProtocol) -> any ReceiverAdapter {
        switch p {
        case .crp, .ecp: return CrpAdapter(pairingStore: pairingStore)
        case .cast: return CastAdapter()
        case .airplay: return AirPlayAdapter(mediaServer: mediaServer)
        case .dlna: return DlnaAdapter()
        }
    }

    // MARK: Pairing management

    func forget(_ record: PairedReceiver) async {
        if let creds = record.credentials {
            // Best effort: tell the TV, then forget locally either way.
            let client = CrpClient(host: record.host, port: record.port, credentials: creds)
            _ = try? await client.info(timeout: 2)
            try? await client.unpair()
        }
        try? await pairingStore.remove(id: record.receiverId)
        if let r = await registry.receiver(forKey: "crp:\(record.receiverId)") {
            await registry.update(receiverId: r.id, .crp) { $0.pairing = .required }
        }
        await reloadPaired()
    }

    // MARK: Share sheet hand-off

    func ingestShareInbox() {
        let entries = ShareInbox.read()
        guard !entries.isEmpty else { return }
        ShareInbox.clearManifest()
        pendingShare += entries
    }

    func discardPendingShare() {
        ShareInbox.removeFiles(for: pendingShare)
        pendingShare = []
    }

    private func castPendingShare(to receiver: Receiver) async {
        let entries = pendingShare
        pendingShare = []
        var prepared: [PreparedMedia] = []
        var failures: [String] = []
        do {
            let host = try await mediaHost()
            for entry in entries {
                switch entry.kind {
                case .file:
                    guard let src = ShareInbox.fileURL(for: entry), let local = try? LocalMediaStore.copyIn(src) else {
                        failures.append(entry.title); continue
                    }
                    if let p = try? await MediaPreparer.prepare(file: local, server: mediaServer, host: host) { prepared.append(p) } else { failures.append(entry.title) }
                case .url:
                    guard let url = entry.url else { continue }
                    if let resolved = try? await UrlResolver().resolve(url) {
                        prepared.append(PreparedMedia(item: resolved.mediaItem(id: MediaPreparer.newItemId()), hints: nil))
                    } else {
                        failures.append(entry.title)
                    }
                }
            }
        } catch {
            notice = Notice(title: String(localized: "Connect to Wi-Fi"), message: String(localized: "Castle serves files from this phone over Wi-Fi."))
            pendingShare = entries
            return
        }
        ShareInbox.removeFiles(for: entries)
        if !failures.isEmpty {
            notice = Notice(title: String(localized: "Some shared items can't be cast"),
                            message: String(localized: "Castle couldn't find playable media in: \(failures.joined(separator: ", ")). For web pages, play the video in the site's own app and use its cast button."))
        }
        if !prepared.isEmpty { await cast(prepared, to: receiver) }
    }
}
