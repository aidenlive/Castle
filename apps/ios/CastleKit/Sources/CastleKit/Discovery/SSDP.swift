import Foundation

/// SSDP message building and parsing. Used for multicast discovery (with the iOS multicast entitlement)
/// and for unicast M-SEARCH to a known host, which needs no entitlement (crp-v1.md #2).
public enum SSDP {
    public static let multicastAddress = "239.255.255.250"
    public static let port: UInt16 = 1900

    public enum SearchTarget {
        public static let crp = "urn:castle-cast:service:receiver:1"
        public static let rokuEcp = "roku:ecp"
        public static let mediaRenderer = "urn:schemas-upnp-org:device:MediaRenderer:1"
        public static let all = "ssdp:all"
    }

    /// An M-SEARCH request. Multicast searches carry `MX` (seconds a device may wait before answering);
    /// unicast searches omit it and set `HOST` to the target (UPnP Device Architecture 1.1 §1.3.2).
    public static func mSearch(searchTarget: String, mx: Int = 2, unicastHost: String? = nil, userAgent: String = "iOS UPnP/1.1 Castle/0.1.0") -> Data {
        var lines = ["M-SEARCH * HTTP/1.1"]
        if let unicastHost {
            lines.append("HOST: \(unicastHost):\(port)")
        } else {
            lines.append("HOST: \(multicastAddress):\(port)")
        }
        lines.append("MAN: \"ssdp:discover\"")
        if unicastHost == nil { lines.append("MX: \(max(1, min(mx, 5)))") }
        lines.append("ST: \(searchTarget)")
        lines.append("USER-AGENT: \(userAgent)")
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    public static func parse(_ data: Data) -> SsdpMessage? {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return nil }
        return parse(text)
    }

    public static func parse(_ text: String) -> SsdpMessage? {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first?.trimmingCharacters(in: .whitespaces), !first.isEmpty else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if line.isEmpty { break }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).uppercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if headers[name] == nil { headers[name] = value }
        }
        let upper = first.uppercased()
        let kind: SsdpMessage.Kind
        if upper.hasPrefix("HTTP/1.") {
            let parts = first.split(separator: " ")
            guard parts.count >= 2, parts[1] == "200" else { return nil }
            kind = .response
        } else if upper.hasPrefix("NOTIFY ") {
            switch headers["NTS"]?.lowercased() {
            case "ssdp:alive": kind = .alive
            case "ssdp:byebye": kind = .byebye
            case "ssdp:update": kind = .alive
            default: return nil
            }
        } else if upper.hasPrefix("M-SEARCH ") {
            kind = .search
        } else {
            return nil
        }
        return SsdpMessage(kind: kind, headers: headers)
    }
}

public struct SsdpMessage: Sendable, Hashable {
    public enum Kind: Sendable, Hashable { case response, alive, byebye, search }

    public var kind: Kind
    /// Header names upper-cased.
    public var headers: [String: String]

    public init(kind: Kind, headers: [String: String]) {
        self.kind = kind; self.headers = headers
    }

    /// `ST` in a response, `NT` in a NOTIFY.
    public var target: String? { kind == .response || kind == .search ? headers["ST"] : headers["NT"] }
    public var usn: String? { headers["USN"] }
    public var location: URL? { headers["LOCATION"].flatMap(URL.init(string:)) }
    public var server: String? { headers["SERVER"] }
    /// CRP receivers put their display name here.
    public var crpName: String? { headers["X-CRP-NAME"] }

    public var maxAge: Int? {
        guard let cc = headers["CACHE-CONTROL"]?.lowercased() else { return nil }
        for part in cc.split(separator: ",") {
            let kv = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2, kv[0] == "max-age" { return Int(kv[1]) }
        }
        return nil
    }

    /// The UUID part of `USN: uuid:<x>::<type>` (the UPnP UDN without the `uuid:` prefix).
    public var uuid: String? {
        guard let usn, usn.lowercased().hasPrefix("uuid:") else { return nil }
        let rest = usn.dropFirst(5)
        if let sep = rest.range(of: "::") { return String(rest[..<sep.lowerBound]) }
        return String(rest)
    }

    /// For `USN: uuid:roku:ecp:<serial>`.
    public var rokuSerial: String? {
        guard let usn else { return nil }
        let prefix = "uuid:roku:ecp:"
        guard usn.lowercased().hasPrefix(prefix) else { return nil }
        let serial = usn.dropFirst(prefix.count).split(separator: ":").first.map(String.init) ?? ""
        return serial.isEmpty ? nil : serial
    }

    public var isCrp: Bool { target == SSDP.SearchTarget.crp }
    public var isRokuEcp: Bool { target?.lowercased() == SSDP.SearchTarget.rokuEcp }
    public var isMediaRenderer: Bool { target?.hasPrefix("urn:schemas-upnp-org:device:MediaRenderer:") ?? false }
}
