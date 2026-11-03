import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What a sender needs to sign requests to one receiver.
public struct CrpCredentials: Sendable, Hashable {
    public var senderId: String
    public var secret: Data

    public init(senderId: String, secret: Data) {
        self.senderId = senderId; self.secret = secret
    }

    /// From a `PairConfirmResponse.secret` (base64url, no padding).
    public init?(senderId: String, base64urlSecret: String) {
        guard let data = Base64URL.decode(base64urlSecret), data.count == 32 else { return nil }
        self.init(senderId: senderId, secret: data)
    }
}

/// A CRP failure, typed from the receiver's error body where there is one.
public enum CrpClientError: Error, Sendable, Hashable {
    /// The request needs signing and the client has no credentials.
    case notPaired
    /// The receiver could not be reached (connection refused, no route, cancelled…).
    case unreachable(String)
    case timedOut
    /// The receiver answered with something that is not a valid CRP message.
    case invalidResponse(String)
    /// A non-2xx answer. `code` is nil when the body is missing or names a code this build does not know;
    /// then `rawCode` holds it and the caller decides by `httpStatus` (crp-v1.md, Versioning).
    case server(httpStatus: Int, code: CrpErrorCode?, rawCode: String?, message: String, field: String?)

    public var code: CrpErrorCode? {
        if case let .server(_, code, _, _, _) = self { return code }
        return nil
    }

    public var httpStatus: Int? {
        if case let .server(status, _, _, _, _) = self { return status }
        return nil
    }

    /// The receiver's own sentence, when it sent one.
    public var receiverMessage: String? {
        if case let .server(_, _, _, message, _) = self, !message.isEmpty { return message }
        return nil
    }
}

/// The CRP v1 client (crp-v1.md). One per receiver address.
///
/// An actor so the clock offset and credentials are race-free; calls interleave across suspension
/// points, so a status long-poll never blocks a command.
public actor CrpClient {
    public static let defaultPort = 47630
    public static let basePath = "/crp/v1"
    /// A long-poll wait well under the 25 s maximum.
    public static let longPollWaitMs = 20_000

    public nonisolated let host: String
    public nonisolated let port: Int
    private let transport: any HTTPTransport
    private var credentials: CrpCredentials?
    private(set) var clock = ClockOffset()
    private var hasClock = false
    /// From the last `info`: nil until known. When false the receiver accepts unsigned requests (crp-v1.md #4).
    private var pairingRequired: Bool?
    /// From the last `info`.
    public private(set) var bootId: String?
    private let now: @Sendable () -> Int64

    public init(
        host: String,
        port: Int = CrpClient.defaultPort,
        credentials: CrpCredentials? = nil,
        transport: any HTTPTransport = URLSessionTransport.shared,
        now: @escaping @Sendable () -> Int64 = { ClockOffset.nowMs() }
    ) {
        self.host = host; self.port = port; self.credentials = credentials
        self.transport = transport; self.now = now
    }

    public func setCredentials(_ credentials: CrpCredentials?) { self.credentials = credentials }

    public var clockOffset: ClockOffset { clock }

    // MARK: Unsigned

    /// `GET /crp/v1/info`. Also updates the clock offset used for signing.
    public func info(timeout: TimeInterval = 5) async throws -> CrpInfo {
        let sent = now()
        let data = try await perform(method: "GET", path: "\(Self.basePath)/info", body: nil, signed: false, timeout: timeout)
        let received = now()
        let info = try decode(CrpInfo.self, data)
        clock = ClockOffset(serverTimeMs: Int64(info.serverTime), requestSentMs: sent, responseReceivedMs: received)
        hasClock = true
        pairingRequired = info.pairing.required
        bootId = info.bootId
        return info
    }

    public func pairStart(_ sender: SenderIdentity) async throws -> PairStartResponse {
        let body = try encode(sender)
        let data = try await perform(method: "POST", path: "\(Self.basePath)/pair/start", body: body, signed: false)
        return try decode(PairStartResponse.self, data)
    }

    /// Confirms a PIN or QR code. On success the client keeps the new credentials.
    public func pairConfirm(_ request: PairConfirmRequest) async throws -> PairConfirmResponse {
        let body = try encode(request)
        let data = try await perform(method: "POST", path: "\(Self.basePath)/pair/confirm", body: body, signed: false)
        let response = try decode(PairConfirmResponse.self, data)
        guard let creds = CrpCredentials(senderId: response.senderId, base64urlSecret: response.secret) else {
            throw CrpClientError.invalidResponse("secret is not 32 bytes")
        }
        credentials = creds
        return response
    }

    // MARK: Signed

    /// `DELETE /crp/v1/pair`: the receiver forgets this sender.
    public func unpair() async throws {
        _ = try await perform(method: "DELETE", path: "\(Self.basePath)/pair", body: nil, signed: true)
    }

    /// `GET /crp/v1/status`. With `since`, the receiver holds the request until something changes or
    /// `waitMs` passes, then answers with the current status either way.
    public func status(since: Int? = nil, waitMs: Int? = nil) async throws -> Status {
        var query: [String] = []
        if let since { query.append("since=\(since)") }
        if let waitMs { query.append("waitMs=\(min(max(waitMs, 0), 25_000))") }
        let path = "\(Self.basePath)/status" + (query.isEmpty ? "" : "?" + query.joined(separator: "&"))
        let timeout = TimeInterval(waitMs ?? 0) / 1000 + 10
        let data = try await perform(method: "GET", path: path, body: nil, signed: true, timeout: timeout)
        return try decode(Status.self, data)
    }

    /// `POST /crp/v1/commands`. Retrying the same `Command` (same id) is safe: the receiver
    /// returns the cached result for a duplicate id within 60 s.
    public func send(_ command: Command) async throws -> CommandResult {
        let body = try encode(command)
        let data = try await perform(method: "POST", path: "\(Self.basePath)/commands", body: body, signed: true)
        let result = try decode(CommandResult.self, data)
        guard result.id == command.id else { throw CrpClientError.invalidResponse("result is for command \(result.id)") }
        return result
    }

    public func send(_ action: CommandAction) async throws -> CommandResult {
        try await send(Command(action))
    }

    // MARK: Plumbing

    private func perform(method: String, path: String, body: Data?, signed: Bool, timeout: TimeInterval = 8) async throws -> Data {
        // Without credentials, learn from info whether this receiver accepts unsigned requests.
        if signed && credentials == nil && pairingRequired == nil {
            _ = try await info()
        }
        do {
            return try await performOnce(method: method, path: path, body: body, signed: signed, timeout: timeout)
        } catch let error as CrpClientError where signed && error.code == .unauthorized && !hasClock {
            // A stale clock is the one 401 cause the client can fix: sync from info and retry once.
            // The retry has a new timestamp, so it is not a replay.
            _ = try await info()
            return try await performOnce(method: method, path: path, body: body, signed: signed, timeout: timeout)
        }
    }

    private func performOnce(method: String, path: String, body: Data?, signed: Bool, timeout: TimeInterval) async throws -> Data {
        guard let base = URL.httpBase(host: host, port: port), let url = URL(string: path, relativeTo: base)?.absoluteURL else {
            throw CrpClientError.unreachable("bad address \(host):\(port)")
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        if signed {
            if let credentials {
                let headers = CrpSigning.headers(
                    senderId: credentials.senderId, secret: credentials.secret, method: method, path: path,
                    body: body ?? Data(), timestampMs: clock.receiverTime(localMs: now()))
                for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            } else if pairingRequired == false {
                // Pairing not required: the receiver accepts unsigned requests (crp-v1.md #4).
            } else {
                throw CrpClientError.notPaired
            }
        }

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as URLError {
            if error.code == .timedOut { throw CrpClientError.timedOut }
            throw CrpClientError.unreachable(error.localizedDescription)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw CrpClientError.unreachable(String(describing: error))
        }

        guard (200..<300).contains(response.statusCode) else {
            throw Self.error(status: response.statusCode, body: data)
        }
        return data
    }

    /// Maps a non-2xx answer to a typed error. Unknown codes fall back to the HTTP status (crp-v1.md, Versioning).
    static func error(status: Int, body: Data) -> CrpClientError {
        if let parsed = try? CrpCodec.decode(CrpErrorBody.self, from: body) {
            return .server(httpStatus: status, code: parsed.error.code, rawCode: parsed.error.code.rawValue,
                           message: parsed.error.message, field: parsed.error.field)
        }
        struct Loose: Decodable {
            struct Detail: Decodable { let code: String?; let message: String?; let field: String? }
            let error: Detail?
        }
        let loose = try? JSONDecoder().decode(Loose.self, from: body)
        return .server(httpStatus: status, code: nil, rawCode: loose?.error?.code,
                       message: loose?.error?.message ?? "", field: loose?.error?.field)
    }

    private func decode<T: CrpMessage>(_ type: T.Type, _ data: Data) throws -> T {
        do {
            return try CrpCodec.decode(type, from: data)
        } catch {
            throw CrpClientError.invalidResponse(String(describing: error))
        }
    }

    private func encode<T: CrpMessage>(_ value: T) throws -> Data {
        try CrpCodec.encode(value)
    }
}
