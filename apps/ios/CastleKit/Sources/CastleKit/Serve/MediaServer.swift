import Foundation
#if canImport(Network)
@preconcurrency import Network
#endif

/// A file the media server will serve under `/m/<token>/<name>`.
public struct PublishedFile: Sendable, Hashable {
    public var token: String
    public var name: String
    public var fileURL: URL
    public var contentType: String

    public var path: String { "/m/\(token)/\(name)" }
}

/// Token bookkeeping, separate from sockets so it is testable anywhere.
public struct MediaTokenTable: Sendable {
    private var byToken: [String: PublishedFile] = [:]

    public init() {}

    /// 128 random bits as 32 lowercase hex characters.
    public static func newToken() -> String {
        var g = SystemRandomNumberGenerator()
        let a = g.next() as UInt64, b = g.next() as UInt64
        return Hex.encode(withUnsafeBytes(of: a.bigEndian, Array.init) + withUnsafeBytes(of: b.bigEndian, Array.init))
    }

    /// Letters, digits, `.`, `_`, `-`; everything else becomes `-`. Keeps the extension, at most 100 characters.
    public static func sanitize(_ name: String) -> String {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")
        var out = String(name.map { allowed.contains($0) ? $0 : "-" })
        while out.hasPrefix(".") { out.removeFirst() }
        if out.count > 100 {
            let ext = (out as NSString).pathExtension
            let keep = 100 - (ext.isEmpty ? 0 : ext.count + 1)
            out = String(out.prefix(keep)) + (ext.isEmpty ? "" : "." + ext)
        }
        return out.isEmpty ? "media" : out
    }

    public mutating func publish(fileURL: URL, name: String? = nil, contentType: String? = nil) -> PublishedFile {
        let clean = Self.sanitize(name ?? fileURL.lastPathComponent)
        let file = PublishedFile(token: Self.newToken(), name: clean, fileURL: fileURL,
                                 contentType: contentType ?? MediaTypes.contentType(forFileName: clean))
        byToken[file.token] = file
        return file
    }

    /// The file for a request path, only if both token and name match.
    public func lookup(path: String) -> PublishedFile? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count == 3, parts[0] == "m", let file = byToken[String(parts[1])], file.name == parts[2] else { return nil }
        return file
    }

    public func file(token: String) -> PublishedFile? { byToken[token] }

    public mutating func revoke(token: String) { byToken[token] = nil }
    public mutating func revokeAll() { byToken = [:] }
    public var isEmpty: Bool { byToken.isEmpty }
}

#if canImport(Network)
/// The phone's HTTP/1.1 media server (ADR 0010): GET and HEAD, single `Range` (206/416), correct
/// Content-Type, `Access-Control-Allow-Origin: *`, per-session 128-bit path tokens, no listing.
/// Each response closes its connection.
///
/// Thread safety: all mutable state is touched only on `queue`.
public final class MediaServer: @unchecked Sendable {
    public enum InterfaceScope: Sendable {
        /// Production: Wi-Fi only.
        case wifi
        /// Tests: loopback only.
        case loopback
    }

    public enum ServerError: Error, Sendable, Hashable {
        case noFreePort
        case notRunning
        /// The required interface (Wi-Fi) is not available.
        case interfaceUnavailable
    }

    public static let defaultPort: UInt16 = 47631
    static let chunkSize = 256 * 1024
    static let maxHeadBytes = 16 * 1024

    private let queue = DispatchQueue(label: "com.aidenlive.castle.media-server")
    private let scope: InterfaceScope
    private let preferredPort: UInt16
    private var listener: NWListener?
    private var tokens = MediaTokenTable()
    private var boundPort: UInt16?
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    public init(port: UInt16 = MediaServer.defaultPort, scope: InterfaceScope = .wifi) {
        self.preferredPort = port; self.scope = scope
    }

    /// The bound port, once started.
    public var port: UInt16? { queue.sync { boundPort } }

    /// Starts on the preferred port or the next free one of the following nine.
    @discardableResult
    public func start() async throws -> UInt16 {
        if let p = port { return p }
        for candidate in preferredPort..<(preferredPort &+ 10) {
            do {
                return try await listen(on: candidate)
            } catch ServerError.interfaceUnavailable {
                throw ServerError.interfaceUnavailable
            } catch {
                continue
            }
        }
        throw ServerError.noFreePort
    }

    private func listen(on port: UInt16) async throws -> UInt16 {
        let params = NWParameters.tcp
        switch scope {
        case .wifi: params.requiredInterfaceType = .wifi
        case .loopback: params.requiredInterfaceType = .loopback
        }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { throw ServerError.noFreePort }
        let listener = try NWListener(using: params, on: nwPort)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt16, any Error>) in
            let once = ResumeOnce(continuation)
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.boundPort = port
                    self?.listener = listener
                    once.resume(.success(port))
                case let .failed(error):
                    listener.cancel()
                    once.resume(.failure(error))
                case let .waiting(error):
                    // Either the port is taken (try the next) or the interface is missing (no Wi-Fi),
                    // in which case the listener would wait forever.
                    listener.cancel()
                    if case let .posix(code) = error, code == .EADDRINUSE {
                        once.resume(.failure(error))
                    } else {
                        once.resume(.failure(ServerError.interfaceUnavailable))
                    }
                case .cancelled:
                    once.resume(.failure(ServerError.notRunning))
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection)
            }
            listener.start(queue: queue)
        }
    }

    public func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            boundPort = nil
            for c in connections.values { c.cancel() }
            connections = [:]
            tokens.revokeAll()
        }
    }

    /// Makes a file fetchable and returns its URL on `host` (the phone's Wi-Fi address).
    public func publish(fileURL: URL, name: String? = nil, contentType: String? = nil, host: String) throws -> URL {
        try queue.sync {
            guard let p = boundPort else { throw ServerError.notRunning }
            let file = tokens.publish(fileURL: fileURL, name: name, contentType: contentType)
            let h = host.contains(":") ? "[\(host)]" : host
            guard let url = URL(string: "http://\(h):\(p)\(file.path)") else { throw ServerError.notRunning }
            return url
        }
    }

    /// The local file behind a URL this server issued (the AirPlay adapter plays it directly).
    public func localFile(for url: URL) -> URL? {
        queue.sync { tokens.lookup(path: url.path)?.fileURL }
    }

    /// Ends the session: every issued URL stops working.
    public func revokeAll() {
        queue.sync { tokens.revokeAll() }
    }

    public var hasPublishedFiles: Bool { queue.sync { !tokens.isEmpty } }

    // MARK: Connections (on `queue`)

    private func accept(_ connection: NWConnection) {
        connections[ObjectIdentifier(connection)] = connection
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            switch state {
            case .failed, .cancelled:
                self.connections[ObjectIdentifier(connection)] = nil
            default:
                break
            }
        }
        connection.start(queue: queue)
        receiveHead(connection, buffer: Data())
    }

    private func receiveHead(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] content, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let content { buffer.append(content) }
            if let end = HTTPRequestHead.headEnd(in: buffer) {
                self.respond(connection, head: HTTPRequestHead.parse(buffer.prefix(end)))
            } else if buffer.count > Self.maxHeadBytes {
                self.sendSimple(connection, status: 431)
            } else if error != nil || isComplete {
                connection.cancel()
            } else {
                self.receiveHead(connection, buffer: buffer)
            }
        }
    }

    private func corsHeaders() -> [(String, String)] {
        [
            ("Access-Control-Allow-Origin", "*"),
            ("Access-Control-Allow-Methods", "GET, HEAD, OPTIONS"),
            ("Access-Control-Allow-Headers", "Range, Content-Type"),
            ("Access-Control-Expose-Headers", "Content-Length, Content-Range, Accept-Ranges"),
        ]
    }

    private func respond(_ connection: NWConnection, head: HTTPRequestHead?) {
        guard let head else { return sendSimple(connection, status: 400) }
        let method = head.method.uppercased()
        if method == "OPTIONS" {
            return sendHead(connection, HTTPResponseHead(status: 204, headers: corsHeaders() + [("Content-Length", "0"), ("Connection", "close")]), then: nil)
        }
        guard method == "GET" || method == "HEAD" else {
            return sendSimple(connection, status: 405, extra: [("Allow", "GET, HEAD, OPTIONS")])
        }
        guard let file = tokens.lookup(path: head.path) else { return sendSimple(connection, status: 404) }

        let size: Int64
        do {
            let values = try file.fileURL.resourceValues(forKeys: [.fileSizeKey])
            size = Int64(values.fileSize ?? 0)
        } catch {
            return sendSimple(connection, status: 404)
        }

        var headers: [(String, String)] = [("Content-Type", file.contentType), ("Accept-Ranges", "bytes")] + corsHeaders()
        headers.append(("Cache-Control", "no-store"))
        headers.append(("Connection", "close"))
        let range = ByteRange.resolve(head.headers["range"], size: size)
        let status: Int
        let start: Int64
        let length: Int64
        switch range {
        case .full:
            status = 200; start = 0; length = size
        case let .partial(s, e):
            status = 206; start = s; length = e - s + 1
            headers.append(("Content-Range", "bytes \(s)-\(e)/\(size)"))
        case .unsatisfiable:
            return sendSimple(connection, status: 416, extra: [("Content-Range", "bytes */\(size)")])
        }
        headers.append(("Content-Length", String(length)))
        let response = HTTPResponseHead(status: status, headers: headers)
        if method == "HEAD" || length == 0 {
            return sendHead(connection, response, then: nil)
        }
        guard let handle = FileReader(url: file.fileURL) else { return sendSimple(connection, status: 404) }
        guard handle.seek(to: UInt64(start)) else {
            handle.close()
            return sendSimple(connection, status: 500)
        }
        sendHead(connection, response) { [weak self] in
            self?.sendBody(connection, handle: handle, remaining: length)
        }
    }

    private func sendHead(_ connection: NWConnection, _ head: HTTPResponseHead, then next: (@Sendable () -> Void)?) {
        let isFinal = next == nil
        connection.send(content: head.data, contentContext: isFinal ? .finalMessage : .defaultMessage, isComplete: isFinal,
                        completion: .contentProcessed { error in
            if let next, error == nil { next() } else { connection.cancel() }
        })
    }

    private func sendBody(_ connection: NWConnection, handle: FileReader, remaining: Int64) {
        let n = Int(min(Int64(Self.chunkSize), remaining))
        guard let chunk = handle.read(n) else {
            handle.close()
            connection.cancel()
            return
        }
        let left = remaining - Int64(chunk.count)
        let done = chunk.isEmpty || left <= 0
        connection.send(content: chunk, contentContext: done ? .finalMessage : .defaultMessage, isComplete: done,
                        completion: .contentProcessed { [weak self] error in
            if done || error != nil {
                handle.close()
                connection.cancel()
            } else {
                self?.sendBody(connection, handle: handle, remaining: left)
            }
        })
    }

    private func sendSimple(_ connection: NWConnection, status: Int, extra: [(String, String)] = []) {
        let body = Data("\(status) \(HTTPResponseHead.reason(status))\n".utf8)
        let head = HTTPResponseHead(status: status, headers: [
            ("Content-Type", "text/plain; charset=utf-8"), ("Content-Length", String(body.count)), ("Connection", "close"),
        ] + corsHeaders() + extra)
        connection.send(content: head.data + body, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }
}

/// A file handle used only on the server queue, one response at a time.
final class FileReader: @unchecked Sendable {
    private let handle: FileHandle

    init?(url: URL) {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        handle = h
    }

    func seek(to offset: UInt64) -> Bool { (try? handle.seek(toOffset: offset)) != nil }

    /// nil on a read error; empty at end of file.
    func read(_ count: Int) -> Data? {
        do { return try handle.read(upToCount: count) ?? Data() } catch { return nil }
    }

    func close() { try? handle.close() }
}

/// Resumes a continuation at most once (listener state can report several terminal states).
final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private var continuation: CheckedContinuation<T, any Error>?
    private let lock = NSLock()

    init(_ continuation: CheckedContinuation<T, any Error>) { self.continuation = continuation }

    func resume(_ result: Result<T, any Error>) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(with: result)
    }
}
#endif
