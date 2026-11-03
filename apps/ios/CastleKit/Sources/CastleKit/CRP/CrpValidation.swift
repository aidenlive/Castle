import Foundation

/// A schema constraint a decoded (or about-to-be-sent) CRP message breaks. `path` follows the
/// error-body `field` style (`items[0].container`).
public struct CrpValidationError: Error, Sendable, Hashable, CustomStringConvertible {
    public let path: String
    public let reason: String

    public init(_ path: String, _ reason: String) {
        self.path = path; self.reason = reason
    }

    public var description: String { "\(path): \(reason)" }
}

/// A CRP message that can check the schema constraints Codable cannot express.
public protocol CrpMessage: Codable, Sendable {
    func validate() throws
}

/// Decoding and encoding of CRP messages with schema validation on both sides.
public enum CrpCodec {
    public static func decode<T: CrpMessage>(_ type: T.Type, from data: Data) throws -> T {
        let value = try JSONDecoder().decode(T.self, from: data)
        try value.validate()
        return value
    }

    /// Encodes compactly as UTF-8 with sorted keys and unescaped `/`, so the bytes are deterministic.
    /// The returned bytes are exactly what is sent and signed.
    public static func encode<T: CrpMessage>(_ value: T) throws -> Data {
        try value.validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
}

// MARK: - Primitive checks

enum Check {
    static let idCharacters: Set<Character> = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._:-")
    static let crockford: Set<Character> = Set("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    static let base64url: Set<Character> = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")

    /// JSON Schema lengths count code points.
    static func length(_ s: String) -> Int { s.unicodeScalars.count }

    static func id(_ value: String, _ path: String) throws {
        let n = length(value)
        guard n >= 1, n <= 64 else { throw CrpValidationError(path, "must be 1 to 64 characters") }
        guard value.allSatisfy({ idCharacters.contains($0) }) else {
            throw CrpValidationError(path, "may only contain letters, digits and . _ : -")
        }
    }

    static func optionalId(_ value: String?, _ path: String) throws {
        if let value { try id(value, path) }
    }

    static func url(_ value: String, _ path: String) throws {
        guard length(value) <= 2048 else { throw CrpValidationError(path, "is longer than 2048 characters") }
        guard value.hasPrefix("http://") || value.hasPrefix("https://") else {
            throw CrpValidationError(path, "must be an http or https URL")
        }
    }

    static func string(_ value: String, _ path: String, min: Int = 0, max: Int) throws {
        let n = length(value)
        guard n >= min, n <= max else { throw CrpValidationError(path, "must be \(min) to \(max) characters") }
    }

    static func millis(_ value: Int, _ path: String) throws {
        guard value >= 0 else { throw CrpValidationError(path, "must not be negative") }
    }

    static func optionalMillis(_ value: Int?, _ path: String) throws {
        if let value { try millis(value, path) }
    }

    static func unique<T: Hashable>(_ values: [T], _ path: String) throws {
        guard Set(values).count == values.count else { throw CrpValidationError(path, "must not repeat values") }
    }

    static func digits(_ value: String, count: Int) -> Bool {
        value.count == count && value.allSatisfy { $0.isASCII && $0.isNumber }
    }

    static func isCrockfordCode(_ value: String) -> Bool {
        value.count == 10 && value.allSatisfy { crockford.contains($0) }
    }

    static func isUnpaddedBase64url32(_ value: String) -> Bool {
        value.count == 43 && value.allSatisfy { base64url.contains($0) }
    }

    /// `^\d+\.\d+\.\d+` (a prefix match: `1.4.0-beta` is valid).
    static func hasSemverPrefix(_ value: String) -> Bool {
        var parts = 0
        var digitsInPart = 0
        for ch in value {
            if ch.isASCII && ch.isNumber {
                digitsInPart += 1
            } else if ch == "." && digitsInPart > 0 && parts < 2 {
                parts += 1; digitsInPart = 0
            } else {
                break
            }
            if parts == 2 && digitsInPart > 0 { return true }
        }
        return false
    }
}

// MARK: - Conformances

extension TextTrack: CrpMessage {
    public func validate() throws { try validate(at: "textTrack") }

    func validate(at path: String) throws {
        try Check.id(id, "\(path).id")
        try Check.url(url, "\(path).url")
        try Check.string(language, "\(path).language", min: 2, max: 35)
        if let label { try Check.string(label, "\(path).label", max: 100) }
    }
}

extension MediaItem: CrpMessage {
    public func validate() throws { try validate(at: "item") }

    func validate(at path: String) throws {
        try Check.id(id, "\(path).id")
        try Check.url(url, "\(path).url")
        if format == .progressive && container == nil {
            throw CrpValidationError("\(path).container", "is required for progressive media")
        }
        if let mimeType { try Check.string(mimeType, "\(path).mimeType", max: 127) }
        try Check.string(title, "\(path).title", min: 1, max: 200)
        if let subtitle { try Check.string(subtitle, "\(path).subtitle", max: 200) }
        if let artworkUrl { try Check.url(artworkUrl, "\(path).artworkUrl") }
        try Check.optionalMillis(durationMs, "\(path).durationMs")
        if let imageDurationMs, !(1000...600_000).contains(imageDurationMs) {
            throw CrpValidationError("\(path).imageDurationMs", "must be 1000 to 600000")
        }
        if let headers {
            for (name, value) in headers {
                guard MediaItem.allowedHeaderNames.contains(name) else {
                    throw CrpValidationError("\(path).headers.\(name)", "is not an allowed request header")
                }
                try Check.string(value, "\(path).headers.\(name)", max: 4096)
            }
        }
        if let textTracks {
            guard textTracks.count <= 32 else { throw CrpValidationError("\(path).textTracks", "has more than 32 tracks") }
            for (i, track) in textTracks.enumerated() { try track.validate(at: "\(path).textTracks[\(i)]") }
        }
    }
}

extension Capabilities: CrpMessage {
    public func validate() throws { try validate(at: "capabilities") }

    func validate(at path: String) throws {
        try Check.unique(kinds, "\(path).kinds")
        try Check.unique(formats, "\(path).formats")
        try Check.unique(containers, "\(path).containers")
        if let videoCodecs { try Check.unique(videoCodecs, "\(path).videoCodecs") }
        if let audioCodecs { try Check.unique(audioCodecs, "\(path).audioCodecs") }
        if let textTrackFormats { try Check.unique(textTrackFormats, "\(path).textTrackFormats") }
        if let maxVideoHeight, maxVideoHeight < 0 { throw CrpValidationError("\(path).maxVideoHeight", "must not be negative") }
    }
}

extension CrpInfo: CrpMessage {
    public func validate() throws {
        guard protocolName == "crp" else { throw CrpValidationError("protocol", "must be \"crp\"") }
        guard !versions.isEmpty else { throw CrpValidationError("versions", "must not be empty") }
        guard versions.allSatisfy({ $0 >= 1 }) else { throw CrpValidationError("versions", "must be positive") }
        guard versions.contains(1) else { throw CrpValidationError("versions", "must include 1") }
        try Check.id(receiver.id, "receiver.id")
        try Check.string(receiver.name, "receiver.name", min: 1, max: 100)
        if let model = receiver.model { try Check.string(model, "receiver.model", max: 100) }
        guard Check.hasSemverPrefix(receiver.appVersion) else {
            throw CrpValidationError("receiver.appVersion", "must start with major.minor.patch")
        }
        try capabilities.validate(at: "capabilities")
        try Check.unique(pairing.methods, "pairing.methods")
        try Check.millis(serverTime, "serverTime")
        if let bootId { try Check.string(bootId, "bootId", min: 1, max: 64) }
    }

    /// True when this receiver speaks CRP v1.
    public var supportsV1: Bool { versions.contains(1) }
}

extension SenderIdentity: CrpMessage {
    public func validate() throws {
        try Check.id(senderId, "senderId")
        try Check.string(senderName, "senderName", min: 1, max: 100)
    }
}

extension PairStartResponse: CrpMessage {
    public func validate() throws {
        try Check.id(pairingId, "pairingId")
        guard expiresInMs >= 1 else { throw CrpValidationError("expiresInMs", "must be at least 1") }
        guard pinLength == 4 else { throw CrpValidationError("pinLength", "must be 4") }
    }
}

extension PairConfirmRequest: CrpMessage {
    public func validate() throws {
        try SenderIdentity(senderId: senderId, senderName: senderName, platform: platform).validate()
        // oneOf: {pairingId, pin, no code} | {code, no pin}
        let pinBranch: Bool = {
            guard let pairingId, let pin, code == nil else { return false }
            return (try? Check.id(pairingId, "pairingId")) != nil && Check.digits(pin, count: 4)
        }()
        let codeBranch: Bool = {
            guard let code, pin == nil else { return false }
            return Check.isCrockfordCode(code)
        }()
        guard pinBranch != codeBranch else {
            if pin != nil && code != nil { throw CrpValidationError("pin", "send either a PIN or a code, not both") }
            if let pin, !Check.digits(pin, count: 4) { throw CrpValidationError("pin", "must be 4 digits") }
            if let code, !Check.isCrockfordCode(code) { throw CrpValidationError("code", "must be 10 Crockford base32 characters") }
            throw CrpValidationError("pairingId", "needs pairingId and pin, or code")
        }
    }
}

extension PairConfirmResponse: CrpMessage {
    public func validate() throws {
        try Check.id(receiverId, "receiverId")
        try Check.id(senderId, "senderId")
        guard Check.isUnpaddedBase64url32(secret) else {
            throw CrpValidationError("secret", "must be 43 base64url characters without padding")
        }
    }
}

extension PlaybackError: CrpMessage {
    public func validate() throws { try validate(at: "error") }

    func validate(at path: String) throws {
        try Check.string(message, "\(path).message", max: 500)
        try Check.optionalId(itemId, "\(path).itemId")
    }
}

extension Status: CrpMessage {
    public func validate() throws { try validate(at: "status") }

    func validate(at path: String) throws {
        guard seq >= 0 else { throw CrpValidationError("\(path).seq", "must not be negative") }
        try Check.millis(positionMs, "\(path).positionMs")
        try Check.optionalMillis(durationMs, "\(path).durationMs")
        try Check.optionalMillis(bufferedMs, "\(path).bufferedMs")
        if let index, index < 0 { throw CrpValidationError("\(path).index", "must not be negative") }
        try Check.optionalId(itemId, "\(path).itemId")
        guard queue.count <= 200 else { throw CrpValidationError("\(path).queue", "has more than 200 items") }
        for (i, item) in queue.enumerated() { try item.validate(at: "\(path).queue[\(i)]") }
        try Check.optionalId(textTrackId, "\(path).textTrackId")
        try Check.optionalId(audioTrackId, "\(path).audioTrackId")
        if let volume, !(0...1).contains(volume) { throw CrpValidationError("\(path).volume", "must be 0 to 1") }
        try Check.optionalId(controller, "\(path).controller")
        if let error { try error.validate(at: "\(path).error") }
        if state == .error && error == nil { throw CrpValidationError("\(path).error", "is required when state is error") }
        try Check.millis(updatedAt, "\(path).updatedAt")
        if let bootId { try Check.string(bootId, "\(path).bootId", min: 1, max: 64) }
    }
}

extension Command: CrpMessage {
    public func validate() throws {
        try Check.id(id, "id")
        switch action {
        case let .load(items, startIndex, startPositionMs, _):
            try Self.validateItems(items)
            if let startIndex, startIndex < 0 { throw CrpValidationError("startIndex", "must not be negative") }
            try Check.optionalMillis(startPositionMs, "startPositionMs")
        case .play, .pause, .stop, .next, .previous:
            break
        case let .seek(target):
            if case let .absolute(positionMs) = target { try Check.millis(positionMs, "positionMs") }
        case let .jump(itemId):
            try Check.id(itemId, "itemId")
        case let .queueAdd(items, _):
            try Self.validateItems(items)
        case let .queueRemove(itemIds):
            guard !itemIds.isEmpty else { throw CrpValidationError("itemIds", "must not be empty") }
            for (i, itemId) in itemIds.enumerated() { try Check.id(itemId, "itemIds[\(i)]") }
        case let .queueMove(itemId, toIndex):
            try Check.id(itemId, "itemId")
            guard toIndex >= 0 else { throw CrpValidationError("toIndex", "must not be negative") }
        case .setRepeat:
            break
        case let .setTextTrack(trackId):
            try Check.optionalId(trackId, "trackId")
        case let .setAudioTrack(trackId):
            try Check.id(trackId, "trackId")
        case let .setVolume(level):
            guard (0...1).contains(level) else { throw CrpValidationError("level", "must be 0 to 1") }
        }
    }

    static func validateItems(_ items: [MediaItem]) throws {
        guard (1...200).contains(items.count) else { throw CrpValidationError("items", "must hold 1 to 200 items") }
        for (i, item) in items.enumerated() { try item.validate(at: "items[\(i)]") }
    }
}

extension CommandResult: CrpMessage {
    public func validate() throws {
        try Check.id(id, "id")
        guard ok else { throw CrpValidationError("ok", "must be true") }
        try status.validate(at: "status")
    }
}

extension CrpErrorBody: CrpMessage {
    public func validate() throws {
        try Check.string(error.message, "error.message", max: 500)
        if let field = error.field { try Check.string(field, "error.field", max: 200) }
    }
}
