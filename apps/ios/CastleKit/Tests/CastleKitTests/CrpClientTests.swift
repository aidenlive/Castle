import Foundation
import Testing
@testable import CastleKit

/// A scripted HTTP transport that records requests.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (Int, String, [String: String])
    private let lock = NSLock()
    private var _requests: [URLRequest] = []
    private let handler: Handler

    init(_ handler: @escaping Handler) { self.handler = handler }

    var requests: [URLRequest] { lock.withLock { _requests } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { _requests.append(request) }
        let (status, body, headers) = try handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
        return (Data(body.utf8), response)
    }
}

enum Sample {
    static let info = #"{"protocol":"crp","versions":[1],"receiver":{"id":"rk-1","name":"Living Room","platform":"roku","appVersion":"0.1.0"},"capabilities":{"kinds":["video"],"formats":["hls","progressive"],"containers":["mp4"],"queue":true,"seek":true,"volume":false},"pairing":{"required":true,"methods":["pin","code"]},"serverTime":1793750400000}"#
    static let status = #"{"seq":3,"state":"playing","positionMs":1000,"queue":[],"repeat":"off","updatedAt":1}"#
    static let secret = "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8"
}

@Suite("CRP client")
struct CrpClientTests {
    let creds = CrpCredentials(senderId: "ios-1", base64urlSecret: Sample.secret)!

    @Test("info sets the clock offset used for signing")
    func infoClock() async throws {
        let t = FakeTransport { _ in (200, Sample.info, [:]) }
        let client = CrpClient(host: "192.168.1.40", transport: t, now: { 1_793_750_390_000 })
        let info = try await client.info()
        #expect(info.receiver.name == "Living Room")
        #expect(await client.clockOffset.offsetMs == 10_000)
        #expect(t.requests.first?.url?.absoluteString == "http://192.168.1.40:47630/crp/v1/info")
    }

    @Test("signed requests carry a signature the receiver can verify")
    func signedStatus() async throws {
        let t = FakeTransport { _ in (200, Sample.status, [:]) }
        let client = CrpClient(host: "10.0.0.5", credentials: creds, transport: t, now: { 1_793_750_400_000 })
        let s = try await client.status(since: 41, waitMs: 20_000)
        #expect(s.seq == 3)
        let r = try #require(t.requests.first)
        #expect(r.url?.absoluteString == "http://10.0.0.5:47630/crp/v1/status?since=41&waitMs=20000")
        // Same inputs as the first signing vector.
        #expect(r.value(forHTTPHeaderField: "X-CRP-Timestamp") == "1793750400000")
        #expect(r.value(forHTTPHeaderField: "X-CRP-Signature") == "d1621e9d40e361ef60d30d7c3fa6e4e10e44160ee2a18d2f3f384aad82a04631")
        #expect(r.value(forHTTPHeaderField: "X-CRP-Sender") == "ios-1")
        #expect(r.timeoutInterval > 20)
    }

    @Test("commands sign the exact body bytes sent")
    func commandBody() async throws {
        let t = FakeTransport { req in
            let body = try JSONSerialization.jsonObject(with: req.httpBody ?? Data()) as? [String: Any]
            return (200, #"{"id":"\#(body?["id"] as? String ?? "")","ok":true,"status":\#(Sample.status)}"#, [:])
        }
        let client = CrpClient(host: "10.0.0.5", credentials: creds, transport: t, now: { 1_793_750_400_123 })
        _ = try await client.send(Command(id: "cmd-1", .play))
        let r = try #require(t.requests.first)
        #expect(String(decoding: r.httpBody ?? Data(), as: UTF8.self) == #"{"id":"cmd-1","type":"play"}"#)
        #expect(r.value(forHTTPHeaderField: "X-CRP-Signature") == "ed210a7f25b3f155d7272c82a2e0a5da91e1dfa252571203d4fb5bd542fb6e79")
    }

    @Test("error bodies become typed errors")
    func typedErrors() async {
        let t = FakeTransport { _ in (403, #"{"error":{"code":"pin_mismatch","message":"That PIN doesn't match the one on the TV."}}"#, [:]) }
        let client = CrpClient(host: "10.0.0.5", transport: t)
        let sender = SenderIdentity(senderId: "ios-1", senderName: "iPhone", platform: .ios)
        do {
            _ = try await client.pairConfirm(.pin("0427", pairingId: "p-01", sender: sender))
            Issue.record("expected an error")
        } catch let e as CrpClientError {
            #expect(e.code == .pinMismatch)
            #expect(e.httpStatus == 403)
            #expect(e.receiverMessage == "That PIN doesn't match the one on the TV.")
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test("an unknown error code falls back to the HTTP status")
    func unknownCode() async {
        let t = FakeTransport { _ in (409, #"{"error":{"code":"brand_new","message":"Later."}}"#, [:]) }
        let client = CrpClient(host: "10.0.0.5", credentials: creds, transport: t)
        await #expect(throws: CrpClientError.server(httpStatus: 409, code: nil, rawCode: "brand_new", message: "Later.", field: nil)) {
            _ = try await client.send(.next)
        }
    }

    @Test("a 401 before any clock sync resyncs from info and retries once")
    func clockRetry() async throws {
        let t = FakeTransport { req in
            if req.url?.path == "/crp/v1/info" { return (200, Sample.info, [:]) }
            let ts = Int64(req.value(forHTTPHeaderField: "X-CRP-Timestamp") ?? "") ?? 0
            // The receiver is 10 s ahead; only a corrected timestamp passes.
            return ts >= 1_793_750_400_000
                ? (200, Sample.status, [:])
                : (401, #"{"error":{"code":"unauthorized","message":"Request time is outside the allowed window."}}"#, [:])
        }
        let client = CrpClient(host: "10.0.0.5", credentials: creds, transport: t, now: { 1_793_750_390_000 })
        let s = try await client.status()
        #expect(s.state == .playing)
        #expect(t.requests.map { $0.url?.path ?? "" } == ["/crp/v1/status", "/crp/v1/info", "/crp/v1/status"])
    }

    @Test("pair confirm stores the new credentials")
    func pairConfirmStores() async throws {
        let t = FakeTransport { req in
            if req.url?.path == "/crp/v1/pair/confirm" {
                return (200, #"{"receiverId":"rk-1","senderId":"ios-1","secret":"\#(Sample.secret)"}"#, [:])
            }
            return (200, Sample.status, [:])
        }
        let client = CrpClient(host: "10.0.0.5", transport: t)
        let sender = SenderIdentity(senderId: "ios-1", senderName: "iPhone", platform: .ios)
        _ = try await client.pairConfirm(.code("7K3M9QX2TA", sender: sender))
        _ = try await client.status()
        #expect(t.requests.last?.value(forHTTPHeaderField: "X-CRP-Sender") == "ios-1")
    }
}

@Suite("CRP bootId and unsigned receivers")
struct CrpBootTests {
    static func status(seq: Int, boot: String) -> String {
        #"{"seq":\#(seq),"state":"playing","positionMs":0,"queue":[],"repeat":"off","updatedAt":1,"bootId":"\#(boot)"}"#
    }

    final class Script: @unchecked Sendable {
        private let lock = NSLock()
        private var calls = 0
        func next() -> Int { lock.withLock { calls += 1; return calls } }
    }

    @Test("after a failure the cursor resets, so a restarted receiver's new bootId and seq are adopted at once")
    func restart() async throws {
        let script = Script()
        let t = FakeTransport { req in
            switch script.next() {
            case 1: return (200, Self.status(seq: 42, boot: "b-1"), [:])
            case 2: throw URLError(.networkConnectionLost)       // the receiver restarts mid long-poll
            case 3: return (200, Self.status(seq: 0, boot: "b-2"), [:])
            default: return (200, Self.status(seq: 1, boot: "b-2"), [:])
            }
        }
        let client = CrpClient(host: "10.0.0.5", credentials: CrpCredentials(senderId: "ios-1", base64urlSecret: Sample.secret)!, transport: t)
        let connection = CrpConnection(client: client, capabilities: Capabilities(kinds: [], formats: [], containers: [], queue: true, seek: true, volume: false), bootId: "b-1")
        var seen: [Status] = []
        for await s in await connection.statusUpdates() {
            seen.append(s)
            if seen.count == 3 { break }
        }
        await connection.close()
        #expect(seen.map(\.bootId) == ["b-1", "b-2", "b-2"])
        #expect(await connection.bootId == "b-2")
        let queries = t.requests.prefix(4).map { $0.url?.query ?? "" }
        #expect(queries[0] == "waitMs=0")                  // first read is immediate
        #expect(queries[1] == "since=42&waitMs=20000")     // then long-poll from seq 42
        #expect(queries[2] == "waitMs=0")                  // after the failure: immediate read, no stale cursor
        #expect(queries[3] == "since=0&waitMs=20000")      // new run: cursor from the new seq
    }

    @Test("a receiver that does not require pairing gets unsigned requests")
    func unsigned() async throws {
        let info = Sample.info.replacingOccurrences(of: #""required":true"#, with: #""required":false"#)
        let t = FakeTransport { req in req.url?.path == "/crp/v1/info" ? (200, info, [:]) : (200, Sample.status, [:]) }
        let client = CrpClient(host: "10.0.0.5", transport: t)
        let s = try await client.status()
        #expect(s.seq == 3)
        let last = try #require(t.requests.last)
        #expect(last.url?.path == "/crp/v1/status")
        #expect(last.value(forHTTPHeaderField: "X-CRP-Signature") == nil)
        #expect(t.requests.map { $0.url?.path ?? "" } == ["/crp/v1/info", "/crp/v1/status"])
    }

    @Test("a receiver that requires pairing is still refused locally without credentials")
    func stillRefused() async {
        let t = FakeTransport { req in req.url?.path == "/crp/v1/info" ? (200, Sample.info, [:]) : (200, Sample.status, [:]) }
        let client = CrpClient(host: "10.0.0.5", transport: t)
        await #expect(throws: CrpClientError.notPaired) { _ = try await client.status() }
        #expect(t.requests.map { $0.url?.path ?? "" } == ["/crp/v1/info"])
    }

    @Test("bootId is optional, and must be 1 to 64 characters when present")
    func bootIdValidation() throws {
        let without = #"{"seq":0,"state":"idle","positionMs":0,"queue":[],"repeat":"off","updatedAt":1}"#
        #expect(try CrpCodec.decode(Status.self, from: Data(without.utf8)).bootId == nil)
        let long = String(repeating: "a", count: 65)
        #expect(throws: CrpValidationError.self) { try CrpCodec.decode(Status.self, from: Data(Self.status(seq: 0, boot: long).utf8)) }
        let info = Sample.info.replacingOccurrences(of: #""serverTime""#, with: #""bootId":"b-9","serverTime""#)
        #expect(try CrpCodec.decode(CrpInfo.self, from: Data(info.utf8)).bootId == "b-9")
    }
}

@Suite("Pairing links")
struct PairingLinkTests {
    @Test("parses a receiver's QR link, RFC 3986 encoded")
    func parse() throws {
        let url = try #require(URL(string: "castle://pair?r=rk-YJ00AB123456&h=192.168.1.40&p=47630&c=7K3M9QX2TA&n=Living%20Room%2B1"))
        let link = try PairingLink.parse(url)
        #expect(link.receiverId == "rk-YJ00AB123456")
        #expect(link.host == "192.168.1.40")
        #expect(link.port == 47630)
        #expect(link.code == "7K3M9QX2TA")
        #expect(link.name == "Living Room+1")
    }

    @Test("a literal plus stays a plus")
    func plus() throws {
        let link = try PairingLink.parse(URL(string: "castle://pair?r=a&h=10.0.0.2&p=1&c=0123456789&n=A+B")!)
        #expect(link.name == "A+B")
    }

    @Test("rejects bad codes and missing fields")
    func rejects() {
        #expect(throws: PairingLink.ParseError.invalid("c")) {
            try PairingLink.parse(URL(string: "castle://pair?r=a&h=10.0.0.2&p=47630&c=7K3M9QX2TU")!)
        }
        #expect(throws: PairingLink.ParseError.missing("h")) {
            try PairingLink.parse(URL(string: "castle://pair?r=a&p=47630&c=7K3M9QX2TA")!)
        }
        #expect(throws: PairingLink.ParseError.notAPairingLink) {
            try PairingLink.parse(URL(string: "https://castle.example/pair")!)
        }
    }

    @Test("round-trips through its own URL")
    func roundTrip() throws {
        let link = PairingLink(receiverId: "rk-1", host: "10.0.0.2", port: 47630, code: "7K3M9QX2TA", name: "Den & Co+")
        #expect(try PairingLink.parse(try #require(link.url)) == link)
    }
}
