import Foundation

/// The protocol an endpoint speaks. Declaration order is the preference order (ADR 0007):
/// CRP › Google Cast › AirPlay › DLNA › ECP-launch.
public enum EndpointProtocol: String, Codable, Sendable, CaseIterable, Comparable {
    case crp, cast, airplay, dlna, ecp

    public var preference: Int { Self.allCases.firstIndex(of: self)! }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.preference < rhs.preference }
}

public enum ReceiverKind: String, Codable, Sendable, CaseIterable {
    case roku, chromecast, appletv, tv, other

    /// How specific the kind is, for merging: a CRP "roku" beats a DLNA "tv".
    var specificity: Int {
        switch self {
        case .roku, .chromecast, .appletv: 2
        case .tv: 1
        case .other: 0
        }
    }
}

public enum PairingState: String, Codable, Sendable {
    case none, required, paired
}

/// How to reach a receiver with one protocol.
public struct Endpoint: Sendable, Hashable {
    public var endpointProtocol: EndpointProtocol
    /// Host name or IP literal; empty for system-owned routes (AirPlay).
    public var host: String
    public var port: Int?
    public var capabilities: Capabilities?
    public var pairing: PairingState
    /// Protocol-specific details: `receiverId` (CRP), `location` (DLNA description URL), `castId`, `serial` (Roku).
    public var details: [String: String]

    public init(_ endpointProtocol: EndpointProtocol, host: String, port: Int? = nil, capabilities: Capabilities? = nil,
                pairing: PairingState = .none, details: [String: String] = [:]) {
        self.endpointProtocol = endpointProtocol; self.host = host; self.port = port
        self.capabilities = capabilities; self.pairing = pairing; self.details = details
    }

    public var address: String {
        guard let port else { return host }
        return host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
    }
}

/// One physical device, however many protocols reach it.
public struct Receiver: Sendable, Hashable, Identifiable {
    /// Stable identity: `crp:<receiverId>`, `cast:<deviceId>`, `upnp:<UDN>`, `roku:<serial>`, `airplay:system`.
    public var id: String
    public var name: String
    public var model: String?
    public var kind: ReceiverKind
    public var endpoints: [Endpoint]
    public var lastSeen: Date

    public init(id: String, name: String, model: String? = nil, kind: ReceiverKind, endpoints: [Endpoint], lastSeen: Date = Date()) {
        self.id = id; self.name = name; self.model = model; self.kind = kind; self.endpoints = endpoints; self.lastSeen = lastSeen
    }

    /// By preference: crp › cast › airplay › dlna › ecp-launch.
    public var bestEndpoint: Endpoint? {
        endpoints.min { $0.endpointProtocol < $1.endpointProtocol }
    }

    public func endpoint(_ p: EndpointProtocol) -> Endpoint? {
        endpoints.first { $0.endpointProtocol == p }
    }

    /// "Ready" on the home screen: paired, or no pairing needed, and a protocol that can play media.
    public var isReady: Bool {
        guard let best = bestEndpoint else { return false }
        return best.endpointProtocol != .ecp && best.pairing != .required
    }
}
