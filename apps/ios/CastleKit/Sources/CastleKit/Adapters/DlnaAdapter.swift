import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// UPnP AV / DLNA renderers. No native queue (CastSession keeps an AppQueue); status is polled.
public struct DlnaAdapter: ReceiverAdapter {
    public let endpointProtocol: EndpointProtocol = .dlna
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport = URLSessionTransport.shared) {
        self.transport = transport
    }

    /// Fetches and parses the description at an SSDP `LOCATION`.
    public func describe(location: URL) async throws -> DlnaDevice {
        var request = URLRequest(url: location, timeoutInterval: 4)
        request.httpMethod = "GET"
        let (data, response) = try await transport.send(request)
        guard response.statusCode == 200, let device = DlnaDevice.parse(data, location: location), device.isMediaRenderer else {
            throw AdapterError.receiver("Not a media renderer")
        }
        return device
    }

    public func capabilities(for endpoint: Endpoint) async throws -> Capabilities {
        if let caps = endpoint.capabilities { return caps }
        let device = try await device(for: endpoint)
        return await Self.capabilities(of: device, transport: transport)
    }

    static func capabilities(of device: DlnaDevice, transport: any HTTPTransport) async -> Capabilities {
        let quirks = DlnaQuirks.lookup(manufacturer: device.manufacturer, model: device.modelName)
        guard let cm = device.connectionManager,
              case let (data, response)? = try? await transport.send(Dlna.getProtocolInfo(cm).urlRequest),
              case let .success(out) = Dlna.parseResponse(data, httpStatus: response.statusCode),
              let sink = out["Sink"], !sink.isEmpty else {
            return Dlna.fallbackCapabilities
        }
        var caps = Dlna.capabilities(fromSink: sink, quirks: quirks)
        caps.volume = device.renderingControl != nil
        return caps.kinds.isEmpty ? Dlna.fallbackCapabilities : caps
    }

    public func connect(to endpoint: Endpoint) async throws -> any Connection {
        let device = try await device(for: endpoint)
        guard device.avTransport != nil else { throw AdapterError.receiver("This TV has no AVTransport service") }
        let caps: Capabilities
        if let known = endpoint.capabilities { caps = known } else { caps = await Self.capabilities(of: device, transport: transport) }
        return DlnaConnection(device: device, capabilities: caps, transport: transport)
    }

    private func device(for endpoint: Endpoint) async throws -> DlnaDevice {
        guard let loc = endpoint.details["location"], let url = URL(string: loc) else {
            throw AdapterError.receiver("Missing description URL")
        }
        return try await describe(location: url)
    }
}

/// One DLNA renderer. Holds the item it last set, since renderers report position but not our ids.
public actor DlnaConnection: Connection {
    public let device: DlnaDevice
    private let caps: Capabilities
    private let transport: any HTTPTransport
    private let quirks: DlnaQuirks
    private var current: MediaItem?
    private var seq = 0
    private var last: Status
    private var pollTask: Task<Void, Never>?

    public init(device: DlnaDevice, capabilities: Capabilities, transport: any HTTPTransport) {
        self.device = device; self.caps = capabilities; self.transport = transport
        self.quirks = DlnaQuirks.lookup(manufacturer: device.manufacturer, model: device.modelName)
        self.last = .idle(at: Int(ClockOffset.nowMs()))
    }

    public var capabilities: Capabilities { caps }

    public func statusUpdates() -> AsyncStream<Status> {
        pollTask?.cancel()
        let (stream, continuation) = AsyncStream.makeStream(of: Status.self, bufferingPolicy: .bufferingNewest(4))
        let task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                if let status = try? await self.poll() { continuation.yield(status) }
                try? await Task.sleep(for: .seconds(1))
            }
            continuation.finish()
        }
        pollTask = task
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    public func send(_ command: Command) async throws -> Status {
        guard let av = device.avTransport else { throw AdapterError.receiver("No AVTransport") }
        switch command.action {
        case let .load(items, startIndex, startPositionMs, autoplay):
            // Single-item renderer: CastSession sends the current queue item only.
            let item = items[min(max(0, startIndex ?? 0), items.count - 1)]
            try await call(Dlna.stop(av), tolerateFault: true)
            try await call(Dlna.setAVTransportURI(av, item: item, quirks: quirks))
            current = item
            if autoplay ?? true, quirks.playAfterSetURI { try await call(Dlna.play(av)) }
            if let start = startPositionMs, start > 0, quirks.supportsSeek { try await call(Dlna.seek(av, toMs: start), tolerateFault: true) }
        case .play:
            guard current != nil else { throw AdapterError.receiver("Nothing loaded") }
            try await call(Dlna.play(av))
        case .pause:
            try await call(Dlna.pause(av))
        case .stop:
            try await call(Dlna.stop(av))
            current = nil
        case let .seek(target):
            guard quirks.supportsSeek else { throw AdapterError.unsupported(.seek) }
            let position: Int
            switch target {
            case let .absolute(ms): position = ms
            case let .relative(delta): position = max(0, last.positionMs + delta)
            }
            let clamped = last.durationMs.map { min(position, $0) } ?? position
            try await call(Dlna.seek(av, toMs: clamped))
        case let .setVolume(level):
            guard let rc = device.renderingControl else { throw AdapterError.unsupported(.setVolume) }
            try await call(Dlna.setVolume(rc, percent: Int((level * 100).rounded())))
        default:
            throw AdapterError.unsupported(command.action.type)
        }
        return (try? await poll()) ?? last
    }

    public func close() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: -

    private func poll() async throws -> Status {
        guard let av = device.avTransport else { return last }
        let info = try await call(Dlna.getTransportInfo(av))
        let position = try? await call(Dlna.getPositionInfo(av))
        var s = Status(
            seq: seq,
            state: Dlna.state(transportState: info["CurrentTransportState"], hasMedia: current != nil),
            positionMs: Dlna.parseTime(position?["RelTime"]) ?? 0,
            durationMs: Dlna.parseTime(position?["TrackDuration"]) ?? current?.durationMs,
            live: current?.live,
            index: current == nil ? nil : 0,
            itemId: current?.id,
            queue: current.map { [$0] } ?? [],
            updatedAt: Int(ClockOffset.nowMs()))
        if info["CurrentTransportStatus"]?.uppercased() == "ERROR_OCCURRED", let item = current {
            s.state = .error
            s.error = PlaybackError(code: .unknown, message: "The TV couldn't play this item.", itemId: item.id)
        }
        // seq follows CRP: bump on any change other than position.
        if s.state != last.state || s.itemId != last.itemId || s.durationMs != last.durationMs || s.error != last.error {
            seq += 1
            s.seq = seq
        }
        last = s
        return s
    }

    @discardableResult
    private func call(_ request: Dlna.SoapRequest, tolerateFault: Bool = false) async throws -> [String: String] {
        let (data, response) = try await transport.send(request.urlRequest)
        switch Dlna.parseResponse(data, httpStatus: response.statusCode) {
        case let .success(out): return out
        case let .failure(fault):
            if tolerateFault { return [:] }
            throw AdapterError.receiver(fault.description)
        }
    }
}
