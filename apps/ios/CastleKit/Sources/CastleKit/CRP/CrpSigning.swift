import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// CRP v1 request signing (crp-v1.md #4).
///
/// Canonical string: METHOD, path-with-query exactly as sent, X-CRP-Timestamp, and the lowercase hex
/// SHA-256 of the raw body bytes, joined with LF and no trailing newline. The signature is the lowercase
/// hex HMAC-SHA256 of the canonical string, keyed with the decoded 32-byte secret.
public enum CrpSigning {
    public static let senderHeader = "X-CRP-Sender"
    public static let timestampHeader = "X-CRP-Timestamp"
    public static let signatureHeader = "X-CRP-Signature"

    public static func canonicalString(method: String, path: String, timestamp: String, body: Data) -> String {
        [method.uppercased(), path, timestamp, sha256Hex(body)].joined(separator: "\n")
    }

    public static func sha256Hex(_ data: Data) -> String {
        #if canImport(CryptoKit)
        return Hex.encode(SHA256.hash(data: data))
        #else
        preconditionFailure("CRP signing needs CryptoKit, which this platform does not provide.")
        #endif
    }

    public static func hmacHex(secret: Data, message: String) -> String {
        #if canImport(CryptoKit)
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: secret))
        return Hex.encode(mac)
        #else
        preconditionFailure("CRP signing needs CryptoKit, which this platform does not provide.")
        #endif
    }

    public static func signature(secret: Data, method: String, path: String, timestamp: String, body: Data) -> String {
        hmacHex(secret: secret, message: canonicalString(method: method, path: path, timestamp: timestamp, body: body))
    }

    /// The three signing headers for one request.
    public static func headers(senderId: String, secret: Data, method: String, path: String, body: Data, timestampMs: Int64) -> [String: String] {
        let timestamp = String(timestampMs)
        return [
            senderHeader: senderId,
            timestampHeader: timestamp,
            signatureHeader: signature(secret: secret, method: method, path: path, timestamp: timestamp, body: body),
        ]
    }
}

/// The difference between the receiver's clock and ours, from `info.serverTime`.
public struct ClockOffset: Sendable, Hashable {
    /// Add to local time to get receiver time.
    public var offsetMs: Int64

    public init(offsetMs: Int64 = 0) { self.offsetMs = offsetMs }

    /// Estimates the offset from one `info` exchange, assuming the receiver read its clock halfway
    /// through the round trip.
    public init(serverTimeMs: Int64, requestSentMs: Int64, responseReceivedMs: Int64) {
        let midpoint = requestSentMs + (responseReceivedMs - requestSentMs) / 2
        self.offsetMs = serverTimeMs - midpoint
    }

    public func receiverTime(localMs: Int64) -> Int64 { localMs + offsetMs }

    public static func nowMs() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }
}

public enum Hex {
    private static let digits = Array("0123456789abcdef".utf8)

    public static func encode<S: Sequence>(_ bytes: S) -> String where S.Element == UInt8 {
        var out: [UInt8] = []
        out.reserveCapacity(64)
        for b in bytes {
            out.append(digits[Int(b >> 4)])
            out.append(digits[Int(b & 0x0f)])
        }
        return String(decoding: out, as: UTF8.self)
    }

    public static func decode(_ string: String) -> Data? {
        let chars = Array(string.utf8)
        guard chars.count % 2 == 0 else { return nil }
        var data = Data(capacity: chars.count / 2)
        var i = 0
        while i < chars.count {
            guard let hi = nibble(chars[i]), let lo = nibble(chars[i + 1]) else { return nil }
            data.append(hi << 4 | lo)
            i += 2
        }
        return data
    }

    private static func nibble(_ c: UInt8) -> UInt8? {
        switch c {
        case 48...57: c - 48
        case 97...102: c - 87
        case 65...70: c - 55
        default: nil
        }
    }
}

public enum Base64URL {
    public static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// Decodes base64url with or without padding.
    public static func decode(_ string: String) -> Data? {
        var s = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let remainder = s.count % 4
        if remainder == 1 { return nil }
        if remainder > 0 { s += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: s)
    }
}
