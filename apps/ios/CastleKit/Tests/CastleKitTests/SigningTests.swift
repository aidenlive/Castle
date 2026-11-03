import Foundation
import Testing
@testable import CastleKit

@Suite("CRP signing")
struct SigningTests {
    static let signing = Fixtures.signing()

    @Test("the fixture secret decodes to the documented bytes")
    func secret() throws {
        let data = try #require(Base64URL.decode(Self.signing.secret))
        #expect(data.count == 32)
        #expect(Hex.encode(data) == Self.signing.secretHex)
        #expect(Base64URL.encode(data) == Self.signing.secret)
    }

    @Test("vectors are present")
    func present() { #expect(Self.signing.vectors.count >= 4) }

    @Test("every signing vector is reproduced", arguments: Fixtures.signing().vectors)
    func vector(_ v: Fixtures.SigningVector) throws {
        let secret = try #require(Base64URL.decode(Self.signing.secret))
        let body = Data(v.body.utf8)
        #expect(CrpSigning.sha256Hex(body) == v.bodySha256)
        let canonical = CrpSigning.canonicalString(method: v.method, path: v.path, timestamp: v.timestamp, body: body)
        #expect(canonical == v.canonical)
        #expect(CrpSigning.hmacHex(secret: secret, message: canonical) == v.signature)
        let headers = CrpSigning.headers(senderId: "ios-1", secret: secret, method: v.method, path: v.path, body: body,
                                         timestampMs: try #require(Int64(v.timestamp)))
        #expect(headers[CrpSigning.signatureHeader] == v.signature)
        #expect(headers[CrpSigning.timestampHeader] == v.timestamp)
        #expect(headers[CrpSigning.senderHeader] == "ios-1")
    }

    @Test("the clock offset uses the round-trip midpoint")
    func clock() {
        let c = ClockOffset(serverTimeMs: 10_000, requestSentMs: 1_000, responseReceivedMs: 1_200)
        #expect(c.offsetMs == 8_900)
        #expect(c.receiverTime(localMs: 2_000) == 10_900)
    }

    @Test("base64url handles padding and rejects junk")
    func base64url() {
        #expect(Base64URL.decode("AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8=")?.count == 32)
        #expect(Base64URL.decode("A") == nil)
        #expect(Base64URL.encode(Data([0xfb, 0xff])) == "-_8")
    }
}
