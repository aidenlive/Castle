import Foundation

/// A `castle://pair?r=<receiverId>&h=<host>&p=<port>&c=<code>&n=<name>` link from a receiver's QR code
/// (crp-v1.md #3.2). Values are RFC 3986 percent-encoded; `+` is a literal plus, never a space.
public struct PairingLink: Sendable, Hashable {
    public var receiverId: String
    public var host: String
    public var port: Int
    public var code: String
    public var name: String?

    public init(receiverId: String, host: String, port: Int, code: String, name: String? = nil) {
        self.receiverId = receiverId; self.host = host; self.port = port; self.code = code; self.name = name
    }

    public enum ParseError: Error, Sendable, Hashable {
        case notAPairingLink
        case missing(String)
        case invalid(String)
    }

    public static func parse(_ url: URL) throws -> PairingLink {
        guard url.scheme?.lowercased() == "castle", url.host?.lowercased() == "pair" else { throw ParseError.notAPairingLink }
        // URLComponents.queryItems percent-decodes and leaves "+" alone, which is the RFC 3986 reading.
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw ParseError.notAPairingLink }
        var values: [String: String] = [:]
        for item in components.queryItems ?? [] where values[item.name] == nil {
            values[item.name] = item.value ?? ""
        }
        func required(_ key: String) throws -> String {
            guard let v = values[key], !v.isEmpty else { throw ParseError.missing(key) }
            return v
        }
        let receiverId = try required("r")
        let host = try required("h")
        let portString = try required("p")
        let code = try required("c").uppercased()

        guard (try? Check.id(receiverId, "r")) != nil else { throw ParseError.invalid("r") }
        guard let port = Int(portString), (1...65535).contains(port) else { throw ParseError.invalid("p") }
        guard Check.isCrockfordCode(code) else { throw ParseError.invalid("c") }
        guard isPlausibleHost(host) else { throw ParseError.invalid("h") }
        let name = values["n"].flatMap { $0.isEmpty ? nil : $0 }
        return PairingLink(receiverId: receiverId, host: host, port: port, code: code, name: name)
    }

    /// The link a receiver would show; used in tests and for "copy pairing link".
    public var url: URL? {
        var c = URLComponents()
        c.scheme = "castle"
        c.host = "pair"
        var items = [
            URLQueryItem(name: "r", value: receiverId), URLQueryItem(name: "h", value: host),
            URLQueryItem(name: "p", value: String(port)), URLQueryItem(name: "c", value: code),
        ]
        if let name { items.append(URLQueryItem(name: "n", value: name)) }
        c.queryItems = items
        // URLComponents leaves "+" and some sub-delims unescaped; encode them so other parsers agree.
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url
    }

    /// A host the sender may connect to: IPv4 literal, bracket-free IPv6 literal, or a DNS name.
    static func isPlausibleHost(_ host: String) -> Bool {
        guard host.count <= 253 else { return false }
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-:%")
        return host.allSatisfy { allowed.contains($0) }
    }
}
