import Foundation
import Testing
@testable import CastleKit

@Suite("CRP fixtures")
struct CrpCodecTests {
    /// Decodes and validates a fixture message as the named $defs type.
    static func decode(_ type: String, _ data: Data) throws {
        switch type {
        case "Info": _ = try CrpCodec.decode(CrpInfo.self, from: data)
        case "PairStartRequest": _ = try CrpCodec.decode(PairStartRequest.self, from: data)
        case "PairStartResponse": _ = try CrpCodec.decode(PairStartResponse.self, from: data)
        case "PairConfirmRequest": _ = try CrpCodec.decode(PairConfirmRequest.self, from: data)
        case "PairConfirmResponse": _ = try CrpCodec.decode(PairConfirmResponse.self, from: data)
        case "MediaItem": _ = try CrpCodec.decode(MediaItem.self, from: data)
        case "Status": _ = try CrpCodec.decode(Status.self, from: data)
        case "Command": _ = try CrpCodec.decode(Command.self, from: data)
        case "CommandResult": _ = try CrpCodec.decode(CommandResult.self, from: data)
        case "ErrorBody": _ = try CrpCodec.decode(CrpErrorBody.self, from: data)
        default: Issue.record("No Swift type for fixture type \(type)")
        }
    }

    @Test("fixtures are present")
    func fixturesPresent() {
        let cases = Fixtures.messageCases()
        #expect(cases.count >= 40)
        let types = Set(cases.filter(\.valid).map(\.type))
        for t in ["Info", "PairStartRequest", "PairStartResponse", "PairConfirmRequest", "PairConfirmResponse",
                  "MediaItem", "Status", "Command", "CommandResult", "ErrorBody"] {
            #expect(types.contains(t), "no valid fixture for \(t)")
        }
    }

    @Test("every fixture is accepted or rejected as the schema says", arguments: Fixtures.messageCases())
    func fixture(_ c: Fixtures.MessageCase) {
        if c.valid {
            #expect(throws: Never.self) { try Self.decode(c.type, c.message) }
        } else {
            #expect(throws: (any Error).self) { try Self.decode(c.type, c.message) }
        }
    }

    @Test("valid fixtures survive an encode/decode round trip", arguments: Fixtures.messageCases().filter(\.valid))
    func roundTrip(_ c: Fixtures.MessageCase) throws {
        func trip<T: CrpMessage & Equatable>(_ type: T.Type) throws {
            let value = try CrpCodec.decode(type, from: c.message)
            let again = try CrpCodec.decode(type, from: try CrpCodec.encode(value))
            #expect(value == again)
        }
        switch c.type {
        case "Info": try trip(CrpInfo.self)
        case "PairStartRequest": try trip(PairStartRequest.self)
        case "PairStartResponse": try trip(PairStartResponse.self)
        case "PairConfirmRequest": try trip(PairConfirmRequest.self)
        case "PairConfirmResponse": try trip(PairConfirmResponse.self)
        case "MediaItem": try trip(MediaItem.self)
        case "Status": try trip(Status.self)
        case "Command": try trip(Command.self)
        case "CommandResult": try trip(CommandResult.self)
        case "ErrorBody": try trip(CrpErrorBody.self)
        default: Issue.record("unknown type \(c.type)")
        }
    }

    @Test("unknown fields are ignored")
    func unknownFields() throws {
        let json = #"{"seq":1,"state":"paused","positionMs":5,"queue":[],"repeat":"off","updatedAt":1,"later":{"x":1}}"#
        let s = try CrpCodec.decode(Status.self, from: Data(json.utf8))
        #expect(s.state == .paused)
    }

    @Test("setTextTrack null is encoded explicitly")
    func nullTrack() throws {
        let data = try CrpCodec.encode(Command(id: "c11", .setTextTrack(trackId: nil)))
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""trackId":null"#))
    }

    @Test("encoding refuses an invalid item before it is sent")
    func encodeValidates() {
        let item = MediaItem(id: "a1", url: "file:///x.mp4", kind: .video, format: .progressive, container: .mp4, title: "x")
        #expect(throws: CrpValidationError.self) { try CrpCodec.encode(Command(id: "c", .load(items: [item]))) }
    }

    @Test("URLs are not slash-escaped")
    func noSlashEscape() throws {
        let item = MediaItem(id: "a1", url: "http://h/m/t/clip.mp4", kind: .video, format: .progressive, container: .mp4, title: "x")
        let text = String(decoding: try CrpCodec.encode(item), as: UTF8.self)
        #expect(text.contains("http://h/m/t/clip.mp4"))
    }
}
