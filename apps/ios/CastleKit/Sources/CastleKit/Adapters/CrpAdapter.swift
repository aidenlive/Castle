import Foundation

/// CRP: the Castle channel on Roku and any other CRP receiver.
public struct CrpAdapter: ReceiverAdapter {
    public let endpointProtocol: EndpointProtocol = .crp
    private let pairingStore: any PairingStore
    private let transport: any HTTPTransport

    public init(pairingStore: any PairingStore, transport: any HTTPTransport = URLSessionTransport.shared) {
        self.pairingStore = pairingStore; self.transport = transport
    }

    public func capabilities(for endpoint: Endpoint) async throws -> Capabilities {
        if let caps = endpoint.capabilities { return caps }
        return try await client(for: endpoint, credentials: nil).info().capabilities
    }

    public func connect(to endpoint: Endpoint) async throws -> any Connection {
        let receiverId = endpoint.details["receiverId"] ?? ""
        let paired = await pairingStore.receiver(id: receiverId)
        let client = client(for: endpoint, credentials: paired?.credentials)
        let info = try await client.info()
        if info.pairing.required && paired == nil { throw AdapterError.notPaired }
        // The secret's owner may have changed address since pairing; keep the record current.
        if var record = paired, record.host != endpoint.host || record.port != (endpoint.port ?? CrpClient.defaultPort) {
            record.host = endpoint.host
            record.port = endpoint.port ?? CrpClient.defaultPort
            try? await pairingStore.save(record)
        }
        return CrpConnection(client: client, capabilities: info.capabilities, bootId: info.bootId)
    }

    private func client(for endpoint: Endpoint, credentials: CrpCredentials?) -> CrpClient {
        CrpClient(host: endpoint.host, port: endpoint.port ?? CrpClient.defaultPort, credentials: credentials, transport: transport)
    }
}

/// Follows a CRP receiver with one long-poll at a time (crp-v1.md #5: receivers hold at most four).
public actor CrpConnection: Connection {
    public let client: CrpClient
    private let caps: Capabilities
    private var pollTask: Task<Void, Never>?
    private var lastSeq: Int?
    private var lastBootId: String?

    public init(client: CrpClient, capabilities: Capabilities, bootId: String? = nil) {
        self.client = client; self.caps = capabilities; self.lastBootId = bootId
    }

    public var capabilities: Capabilities { caps }

    public func statusUpdates() -> AsyncStream<Status> {
        pollTask?.cancel()
        let (stream, continuation) = AsyncStream.makeStream(of: Status.self, bufferingPolicy: .bufferingNewest(4))
        let client = self.client
        let task = Task { [weak self] in
            // Each stream starts with an immediate read: a cursor kept from earlier may belong to a
            // previous receiver run (different bootId) and would hold the first long-poll for waitMs.
            var since: Int? = nil
            var failures = 0
            while !Task.isCancelled {
                do {
                    let status = try await client.status(since: since, waitMs: since == nil ? 0 : CrpClient.longPollWaitMs)
                    failures = 0
                    // Always continue from the seq just seen. A new bootId means the receiver restarted and
                    // its seq began again at 0; noteStatus logs that, and the cursor is already reset here.
                    since = status.seq
                    await self?.noteStatus(status)
                    continuation.yield(status)
                } catch is CancellationError {
                    break
                } catch let error as CrpClientError {
                    if Task.isCancelled { break }
                    failures += 1
                    // After any failure the receiver may have restarted: the next request is an immediate
                    // read (no since), so a new bootId and seq are adopted at once instead of after waitMs.
                    since = nil
                    // rate_limited means another long-poll of ours is still open (e.g. after a reconnect):
                    // back off rather than adding to the pile. Other failures back off too, up to 5 s.
                    let delayMs = error.code == .rateLimited ? 3000 : min(5000, 500 * (1 << min(failures, 4)))
                    try? await Task.sleep(for: .milliseconds(delayMs))
                } catch {
                    if Task.isCancelled { break }
                    failures += 1
                    since = nil
                    try? await Task.sleep(for: .seconds(2))
                }
            }
            continuation.finish()
        }
        pollTask = task
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    private func noteStatus(_ status: Status) {
        if let boot = status.bootId { lastBootId = boot }
        lastSeq = status.seq
    }

    /// The receiver run this connection last saw (nil if the receiver does not send one).
    public var bootId: String? { lastBootId }

    public func send(_ command: Command) async throws -> Status {
        do {
            return try await client.send(command).status
        } catch CrpClientError.timedOut {
            // Retrying with the same id is deduplicated by the receiver (60 s window).
            return try await client.send(command).status
        }
    }

    public func close() {
        pollTask?.cancel()
        pollTask = nil
    }
}
