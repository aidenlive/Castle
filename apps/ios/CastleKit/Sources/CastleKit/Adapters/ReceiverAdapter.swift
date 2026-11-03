import Foundation

/// One per protocol (architecture: Adapters). Pairing happens before `connect`.
public protocol ReceiverAdapter: Sendable {
    var endpointProtocol: EndpointProtocol { get }
    func capabilities(for endpoint: Endpoint) async throws -> Capabilities
    func connect(to endpoint: Endpoint) async throws -> any Connection
}

/// A live link to one receiver. Status and commands use the CRP shapes for every protocol.
public protocol Connection: AnyObject, Sendable {
    var capabilities: Capabilities { get async }
    /// Status as it changes. One consumer per call; finishing the iteration stops the underlying polling.
    func statusUpdates() async -> AsyncStream<Status>
    /// Applies a command and returns the receiver's status after it.
    func send(_ command: Command) async throws -> Status
    func close() async
}

extension Connection {
    public func send(_ action: CommandAction) async throws -> Status {
        try await send(Command(action))
    }
}

/// Failures every adapter can report, in words the UI can show.
public enum AdapterError: Error, Sendable, Hashable {
    /// This build cannot speak the protocol (e.g. no Google Cast SDK linked).
    case unavailable(String)
    case notPaired
    /// The receiver cannot do this command (capabilities said so).
    case unsupported(CommandType)
    case receiver(String)
}
