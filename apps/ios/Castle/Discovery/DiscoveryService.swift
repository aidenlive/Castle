import Foundation
@preconcurrency import Network
import CastleKit

/// Runs every discovery method iOS allows, in parallel, and feeds the registry (ADR 0007):
/// Bonjour (`_castle._tcp`, `_googlecast._tcp`), the last known addresses of paired receivers,
/// unicast SSDP and the CRP/ECP sweep of the /24, and, only in `CASTLE_MULTICAST` builds, SSDP multicast.
/// AirPlay is the system picker's job and does not appear here.
@MainActor
final class DiscoveryService {
    enum Signal: Sendable {
        /// Bonjour reported the Local Network permission as denied.
        case localNetworkDenied
        case localNetworkAllowed
        case scanFinished
    }

    private let registry: ReceiverRegistry
    private let pairingStore: any PairingStore
    private let launcher: RokuEcpLauncher
    private var browsers: [NWBrowser] = []
    private var scanTask: Task<Void, Never>?
    var onSignal: ((Signal) -> Void)?

    init(registry: ReceiverRegistry, pairingStore: any PairingStore) {
        self.registry = registry
        self.pairingStore = pairingStore
        self.launcher = RokuEcpLauncher(channelId: BuildConfig.rokuChannelId,
                                        transport: URLSessionTransport(session: URLSessionTransport.makeLocalSession(requestTimeout: 3)))
    }

    func start() {
        if browsers.isEmpty {
            browse(type: "_castle._tcp", handler: Self.handleCastleService)
            browse(type: "_googlecast._tcp", handler: Self.handleCastService)
        }
        scan()
    }

    func stop() {
        for b in browsers { b.cancel() }
        browsers = []
        scanTask?.cancel()
        scanTask = nil
    }

    /// One active scan at a time; a refresh restarts it.
    func scan() {
        scanTask?.cancel()
        let registry = registry
        let store = pairingStore
        let launcher = launcher
        scanTask = Task { [weak self] in
            await Self.runScan(registry: registry, store: store, launcher: launcher)
            if !Task.isCancelled { self?.onSignal?(.scanFinished) }
        }
    }

    // MARK: Scan (off the main actor)

    private nonisolated static let probeTransport = URLSessionTransport(session: URLSessionTransport.makeLocalSession(requestTimeout: 0.6))
    private nonisolated static let fetchTransport = URLSessionTransport(session: URLSessionTransport.makeLocalSession(requestTimeout: 4))

    private nonisolated static func runScan(registry: ReceiverRegistry, store: any PairingStore, launcher: RokuEcpLauncher) async {
        let paired = await store.all()
        let pairedIds = Set(paired.map(\.receiverId))
        let own = LocalNetwork.wifiIPv4()

        await withTaskGroup(of: Void.self) { group in
            // 1. Paired receivers at their last address: the fast path to "Ready" in under 2 s.
            for p in paired {
                group.addTask {
                    if let s = await probeCrp(host: p.host, port: p.port, pairedIds: pairedIds, timeout: 1.5) { await registry.record(s) }
                }
            }
            guard let own else { return }
            let hosts = SubnetSweep.targets(around: own)

            // 2. Unicast SSDP to every host: finds CRP receivers and DLNA renderers without the multicast entitlement.
            group.addTask {
                guard let packets = try? await SsdpSocket.searchUnicast(
                    hosts: hosts, searchTargets: [SSDP.SearchTarget.crp, SSDP.SearchTarget.mediaRenderer], listen: 2) else { return }
                await handle(packets: packets, registry: registry, pairedIds: pairedIds)
            }

            // 3. The CRP (47630) and Roku ECP (8060) sweep, 32 at a time, 600 ms each.
            group.addTask {
                let sweep = SubnetSweep()
                for await sightings in sweep.run(hosts: hosts, probe: { host in
                    let found = await probeHost(host, pairedIds: pairedIds, launcher: launcher)
                    return found.isEmpty ? nil : found
                }) {
                    for s in sightings { await registry.record(s) }
                }
            }

            #if CASTLE_MULTICAST
            // 4. SSDP multicast, only with com.apple.developer.networking.multicast.
            group.addTask {
                guard let packets = try? await SsdpSocket.searchMulticast(
                    searchTargets: [SSDP.SearchTarget.crp, SSDP.SearchTarget.rokuEcp, SSDP.SearchTarget.mediaRenderer], listen: 3) else { return }
                await handle(packets: packets, registry: registry, pairedIds: pairedIds)
            }
            #endif
        }
    }

    /// Everything one host answers on: CRP and ECP.
    nonisolated static func probeHost(_ host: String, pairedIds: Set<String>, launcher: RokuEcpLauncher) async -> [Sighting] {
        async let crp = probeCrp(host: host, port: CrpClient.defaultPort, pairedIds: pairedIds, timeout: 0.6)
        async let ecp = probeEcp(host: host, launcher: launcher)
        return [await crp, await ecp].compactMap { $0 }
    }

    nonisolated static func probeCrp(host: String, port: Int, pairedIds: Set<String>, timeout: TimeInterval) async -> Sighting? {
        let client = CrpClient(host: host, port: port, transport: probeTransport)
        guard let info = try? await client.info(timeout: timeout), info.supportsV1 else { return nil }
        return crpSighting(info, host: host, port: port, paired: pairedIds.contains(info.receiver.id))
    }

    nonisolated static func probeEcp(host: String, launcher: RokuEcpLauncher) async -> Sighting? {
        let quick = RokuEcpLauncher(channelId: launcher.channelId, transport: probeTransport)
        guard let info = try? await quick.deviceInfo(host: host, timeout: 0.6) else { return nil }
        return ecpSighting(info, host: host)
    }

    nonisolated static func handle(packets: [SsdpPacket], registry: ReceiverRegistry, pairedIds: Set<String>) async {
        var seen: Set<String> = []
        let dlna = DlnaAdapter(transport: fetchTransport)
        for packet in packets {
            guard let m = packet.message, m.kind == .response || m.kind == .alive, let location = m.location,
                  seen.insert(location.absoluteString).inserted else { continue }
            let host = location.host ?? packet.host
            if m.isCrp {
                if let s = await probeCrp(host: host, port: location.port ?? CrpClient.defaultPort, pairedIds: pairedIds, timeout: 2) {
                    await registry.record(s)
                }
            } else if m.isMediaRenderer {
                if let device = try? await dlna.describe(location: location) {
                    await registry.record(dlnaSighting(device, host: host))
                }
            } else if m.isRokuEcp {
                let launcher = RokuEcpLauncher(transport: fetchTransport)
                if let info = try? await launcher.deviceInfo(host: host) { await registry.record(ecpSighting(info, host: host)) }
            }
        }
    }

    /// "Add by address": everything a single host answers on, CRP port first.
    nonisolated static func probeManual(host: String, port: Int?, registry: ReceiverRegistry, store: any PairingStore) async -> [Receiver] {
        let pairedIds = Set(await store.all().map(\.receiverId))
        var sightings: [Sighting] = []
        if let s = await probeCrp(host: host, port: port ?? CrpClient.defaultPort, pairedIds: pairedIds, timeout: 3) { sightings.append(s) }
        let launcher = RokuEcpLauncher(transport: fetchTransport)
        if let info = try? await launcher.deviceInfo(host: host) { sightings.append(ecpSighting(info, host: host)) }
        if let packets = try? await SsdpSocket.searchUnicast(hosts: [host], searchTargets: [SSDP.SearchTarget.mediaRenderer], listen: 1.5) {
            let dlna = DlnaAdapter(transport: fetchTransport)
            for p in packets {
                if let loc = p.message?.location, let d = try? await dlna.describe(location: loc) {
                    sightings.append(dlnaSighting(d, host: host))
                    break
                }
            }
        }
        var receivers: [Receiver] = []
        for s in sightings { receivers.append(await registry.record(s)) }
        var unique: [String: Receiver] = [:]
        for r in receivers { unique[r.id] = r }
        return Array(unique.values)
    }

    // MARK: Sightings

    nonisolated static func crpSighting(_ info: CrpInfo, host: String, port: Int, paired: Bool) -> Sighting {
        let kind: ReceiverKind = info.receiver.platform == .roku ? .roku : .other
        let pairing: PairingState = info.pairing.required ? (paired ? .paired : .required) : .none
        return Sighting(
            identity: "crp:\(info.receiver.id)", aliases: [Sighting.hostAlias(host)], name: info.receiver.name,
            model: info.receiver.model, kind: kind,
            endpoint: Endpoint(.crp, host: host, port: port, capabilities: info.capabilities, pairing: pairing,
                               details: ["receiverId": info.receiver.id]))
    }

    nonisolated static func ecpSighting(_ info: RokuDeviceInfo, host: String) -> Sighting {
        Sighting(
            identity: "roku:\(info.serialNumber)", aliases: [Sighting.hostAlias(host)], name: info.name,
            model: info.modelName ?? info.modelNumber, kind: .roku,
            endpoint: Endpoint(.ecp, host: host, port: RokuEcpLauncher.port,
                               details: ["serial": info.serialNumber, "ecpMode": info.ecpSettingMode ?? ""]))
    }

    nonisolated static func dlnaSighting(_ d: DlnaDevice, host: String) -> Sighting {
        Sighting(
            identity: "upnp:\(d.udn)", aliases: [Sighting.hostAlias(host)], name: d.friendlyName,
            model: d.modelName, kind: .tv,
            endpoint: Endpoint(.dlna, host: host, port: d.location.port, details: ["location": d.location.absoluteString]))
    }

    nonisolated static func castSighting(id: String, name: String, model: String?, host: String, port: Int) -> Sighting {
        let m = (model ?? "").lowercased()
        let kind: ReceiverKind = m.contains("chromecast") ? .chromecast : .tv
        return Sighting(
            identity: "cast:\(id)", aliases: [Sighting.hostAlias(host)], name: name, model: model, kind: kind,
            endpoint: Endpoint(.cast, host: host, port: port, capabilities: CastCapabilities.defaultMediaReceiver(model: model),
                               details: ["castId": id]))
    }

    // MARK: Bonjour

    private typealias ServiceHandler = @Sendable (_ txt: [String: String], _ host: String, _ port: Int, _ registry: ReceiverRegistry, _ store: any PairingStore) async -> Void

    private func browse(type: String, handler: @escaping ServiceHandler) {
        let params = NWParameters()
        params.includePeerToPeer = false
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: type, domain: nil), using: params)
        let registry = registry
        let store = pairingStore
        browser.stateUpdateHandler = { @Sendable [weak self] state in
            let denied: Bool?
            switch state {
            case let .waiting(error), let .failed(error):
                if case let .dns(code) = error, Int(code) == -65570 { denied = true } else { denied = nil }  // kDNSServiceErr_PolicyDenied
            case .ready:
                denied = false
            default:
                denied = nil
            }
            guard let denied else { return }
            Task { @MainActor in self?.onSignal?(denied ? .localNetworkDenied : .localNetworkAllowed) }
        }
        browser.browseResultsChangedHandler = { @Sendable _, changes in
            for change in changes {
                switch change {
                case let .added(result), let .changed(_, result, _):
                    let txt = Self.txt(result)
                    let endpoint = result.endpoint
                    Task {
                        guard let resolved = await Self.resolve(endpoint) else { return }
                        await handler(txt, resolved.0, resolved.1, registry, store)
                    }
                case let .removed(result):
                    let txt = Self.txt(result)
                    Task {
                        if type == "_castle._tcp", let id = txt["id"] { await registry.remove(.crp, fromKey: "crp:\(id)") }
                        if type == "_googlecast._tcp", let id = txt["id"] { await registry.remove(.cast, fromKey: "cast:\(id)") }
                    }
                default:
                    break
                }
            }
        }
        browser.start(queue: .main)
        browsers.append(browser)
    }

    private static let handleCastleService: ServiceHandler = { txt, host, port, registry, store in
        let pairedIds = Set(await store.all().map(\.receiverId))
        if let s = await probeCrp(host: host, port: port, pairedIds: pairedIds, timeout: 3) { await registry.record(s) }
    }

    private static let handleCastService: ServiceHandler = { txt, host, port, registry, _ in
        guard let id = txt["id"], !id.isEmpty else { return }
        await registry.record(castSighting(id: id, name: txt["fn"] ?? "Google Cast", model: txt["md"], host: host, port: port))
    }

    private nonisolated static func txt(_ result: NWBrowser.Result) -> [String: String] {
        guard case let .bonjour(record) = result.metadata else { return [:] }
        return record.dictionary
    }

    /// Resolves a Bonjour service to an IPv4 host and port by opening (and closing) a TCP connection.
    nonisolated static func resolve(_ endpoint: NWEndpoint) async -> (String, Int)? {
        let params = NWParameters.tcp
        if let ip = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
        let connection = NWConnection(to: endpoint, using: params)
        let result: ResolvedAddress? = await withCheckedContinuation { (c: CheckedContinuation<ResolvedAddress?, Never>) in
            let once = OnceContinuation(c)
            connection.stateUpdateHandler = { @Sendable state in
                switch state {
                case .ready:
                    if case let .hostPort(host, port)? = connection.currentPath?.remoteEndpoint {
                        once.resume(ResolvedAddress(host: hostString(host), port: Int(port.rawValue)))
                    } else {
                        once.resume(nil)
                    }
                    connection.cancel()
                case .failed, .cancelled:
                    once.resume(nil)
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .utility))
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { @Sendable in
                once.resume(nil)
                connection.cancel()
            }
        }
        connection.stateUpdateHandler = nil
        guard let result, !result.host.isEmpty else { return nil }
        return (result.host, result.port)
    }

    private struct ResolvedAddress: Sendable { let host: String; let port: Int }

    nonisolated static func hostString(_ host: NWEndpoint.Host) -> String {
        let raw: String
        switch host {
        case let .ipv4(a): raw = "\(a)"
        case let .ipv6(a): raw = "\(a)"
        case let .name(n, _): raw = n
        @unknown default: raw = ""
        }
        return raw.split(separator: "%").first.map(String.init) ?? raw
    }
}
