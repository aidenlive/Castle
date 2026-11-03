#if canImport(Network)
import Foundation
@preconcurrency import Network
import Testing
@testable import CastleKit

/// A raw HTTP client over NWConnection, so the test sees exactly the bytes the server writes.
private final class RawClient: @unchecked Sendable {
    private let queue = DispatchQueue(label: "raw-client")
    private var buffer = Data()

    func request(port: UInt16, _ text: String) async throws -> (head: String, body: Data) {
        let connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        let data: Data = try await withCheckedThrowingContinuation { (c: CheckedContinuation<Data, any Error>) in
            let once = ResumeOnce(c)
            connection.stateUpdateHandler = { state in
                if case let .failed(e) = state { once.resume(.failure(e)) }
            }
            connection.start(queue: queue)
            connection.send(content: Data(text.utf8), completion: .contentProcessed { e in
                if let e { once.resume(.failure(e)) }
            })
            self.receive(connection, once)
        }
        connection.cancel()
        guard let end = HTTPRequestHead.headEnd(in: data) else { return (String(decoding: data, as: UTF8.self), Data()) }
        return (String(decoding: data.prefix(end), as: UTF8.self), data.dropFirst(end))
    }

    private func receive(_ connection: NWConnection, _ once: ResumeOnce<Data>) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { content, _, isComplete, error in
            if let content { self.buffer.append(content) }
            if isComplete || error != nil {
                once.resume(.success(self.buffer))
            } else {
                self.receive(connection, once)
            }
        }
    }
}

private func header(_ head: String, _ name: String) -> String? {
    for line in head.components(separatedBy: "\r\n") {
        let parts = line.split(separator: ":", maxSplits: 1)
        if parts.count == 2, parts[0].lowercased() == name.lowercased() { return parts[1].trimmingCharacters(in: .whitespaces) }
    }
    return nil
}

@Suite("Media server over loopback", .serialized)
struct MediaServerTests {
    static func makeFile() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("castle-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("clip.mp4")
        try Data((0..<1000).map { UInt8($0 % 251) }).write(to: url)
        return url
    }

    @Test("GET, HEAD, Range 206 and 416, CORS, unknown tokens")
    func serve() async throws {
        let server = MediaServer(port: 48631, scope: .loopback)
        let port = try await server.start()
        defer { server.stop() }
        let file = try Self.makeFile()
        let url = try server.publish(fileURL: file, host: "127.0.0.1")
        #expect(url.absoluteString.hasPrefix("http://127.0.0.1:\(port)/m/"))
        #expect(url.lastPathComponent == "clip.mp4")
        #expect(server.localFile(for: url) == file)
        let path = url.path

        let full = try await RawClient().request(port: port, "GET \(path) HTTP/1.1\r\nHost: x\r\n\r\n")
        #expect(full.head.hasPrefix("HTTP/1.1 200 OK"))
        #expect(header(full.head, "Content-Type") == "video/mp4")
        #expect(header(full.head, "Content-Length") == "1000")
        #expect(header(full.head, "Access-Control-Allow-Origin") == "*")
        #expect(header(full.head, "Accept-Ranges") == "bytes")
        #expect(full.body.count == 1000)

        let partial = try await RawClient().request(port: port, "GET \(path) HTTP/1.1\r\nHost: x\r\nRange: bytes=10-19\r\n\r\n")
        #expect(partial.head.hasPrefix("HTTP/1.1 206 Partial Content"))
        #expect(header(partial.head, "Content-Range") == "bytes 10-19/1000")
        #expect(header(partial.head, "Content-Length") == "10")
        #expect([UInt8](partial.body) == (10..<20).map { UInt8($0 % 251) })

        let tail = try await RawClient().request(port: port, "GET \(path) HTTP/1.1\r\nRange: bytes=-5\r\n\r\n")
        #expect(header(tail.head, "Content-Range") == "bytes 995-999/1000")
        #expect(tail.body.count == 5)

        let bad = try await RawClient().request(port: port, "GET \(path) HTTP/1.1\r\nRange: bytes=5000-\r\n\r\n")
        #expect(bad.head.hasPrefix("HTTP/1.1 416"))
        #expect(header(bad.head, "Content-Range") == "bytes */1000")

        let head = try await RawClient().request(port: port, "HEAD \(path) HTTP/1.1\r\n\r\n")
        #expect(head.head.hasPrefix("HTTP/1.1 200"))
        #expect(header(head.head, "Content-Length") == "1000")
        #expect(head.body.isEmpty)

        let options = try await RawClient().request(port: port, "OPTIONS \(path) HTTP/1.1\r\n\r\n")
        #expect(options.head.hasPrefix("HTTP/1.1 204"))

        let post = try await RawClient().request(port: port, "POST \(path) HTTP/1.1\r\nContent-Length: 0\r\n\r\n")
        #expect(post.head.hasPrefix("HTTP/1.1 405"))

        let unknown = try await RawClient().request(port: port, "GET /m/00000000000000000000000000000000/clip.mp4 HTTP/1.1\r\n\r\n")
        #expect(unknown.head.hasPrefix("HTTP/1.1 404"))

        let listing = try await RawClient().request(port: port, "GET / HTTP/1.1\r\n\r\n")
        #expect(listing.head.hasPrefix("HTTP/1.1 404"))

        server.revokeAll()
        let revoked = try await RawClient().request(port: port, "GET \(path) HTTP/1.1\r\n\r\n")
        #expect(revoked.head.hasPrefix("HTTP/1.1 404"))
    }

    @Test("a busy port moves to the next one")
    func nextPort() async throws {
        let a = MediaServer(port: 48641, scope: .loopback)
        let b = MediaServer(port: 48641, scope: .loopback)
        let pa = try await a.start()
        let pb = try await b.start()
        defer { a.stop(); b.stop() }
        #expect(pa == 48641)
        #expect(pb != pa)
    }
}
#endif
