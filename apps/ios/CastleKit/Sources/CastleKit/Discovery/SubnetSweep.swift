import Foundation
#if canImport(Darwin)
import Darwin
#endif

/// An IPv4 address as a 32-bit integer.
public struct LanIPv4: Sendable, Hashable, Comparable, CustomStringConvertible {
    public var raw: UInt32

    public init(raw: UInt32) { self.raw = raw }

    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var value: UInt32 = 0
        for p in parts {
            guard !p.isEmpty, p.count <= 3, p.allSatisfy({ $0.isASCII && $0.isNumber }), let octet = UInt32(p), octet <= 255 else { return nil }
            value = value << 8 | octet
        }
        raw = value
    }

    public var description: String {
        "\(raw >> 24 & 0xff).\(raw >> 16 & 0xff).\(raw >> 8 & 0xff).\(raw & 0xff)"
    }

    /// RFC 1918 private ranges plus 169.254/16 link-local.
    public var isPrivate: Bool {
        let a = raw >> 24, b = raw >> 16 & 0xff
        return a == 10 || (a == 172 && (16...31).contains(b)) || (a == 192 && b == 168) || (a == 169 && b == 254)
    }

    public static func < (l: Self, r: Self) -> Bool { l.raw < r.raw }
}

/// The CRP/ECP sweep of the sender's /24 (crp-v1.md #2, ADR 0007): 32 probes at a time, 600 ms each.
public struct SubnetSweep: Sendable {
    public var concurrency: Int
    public var timeout: Duration

    public init(concurrency: Int = 32, timeout: Duration = .milliseconds(600)) {
        self.concurrency = max(1, concurrency); self.timeout = timeout
    }

    /// Hosts .1–.254 of the /24 containing `address`, minus the sender itself and `excluding`.
    /// A wider netmask still sweeps only the /24, which bounds a scan to 254 hosts.
    public static func targets(around address: String, excluding: Set<String> = []) -> [String] {
        guard let own = LanIPv4(address) else { return [] }
        let base = own.raw & 0xffff_ff00
        return (1...254).compactMap { host -> String? in
            let candidate = LanIPv4(raw: base | UInt32(host))
            guard candidate != own else { return nil }
            let s = candidate.description
            return excluding.contains(s) ? nil : s
        }
    }

    /// Probes every host with bounded concurrency, yielding hits as they arrive. A probe that runs past
    /// `timeout` counts as a miss and is cancelled. The stream finishes when every host has been tried.
    public func run<Hit: Sendable>(hosts: [String], probe: @escaping @Sendable (String) async -> Hit?) -> AsyncStream<Hit> {
        let concurrency = self.concurrency
        let timeout = self.timeout
        return AsyncStream { continuation in
            let task = Task {
                await withTaskGroup(of: Hit?.self) { group in
                    var iterator = hosts.makeIterator()
                    func addNext() -> Bool {
                        guard let host = iterator.next() else { return false }
                        group.addTask { await withTimeout(timeout) { await probe(host) } }
                        return true
                    }
                    var started = 0
                    while started < concurrency, addNext() { started += 1 }
                    while let result = await group.next() {
                        if let hit = result { continuation.yield(hit) }
                        if Task.isCancelled { group.cancelAll(); break }
                        _ = addNext()
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Collects every hit.
    public func collect<Hit: Sendable>(hosts: [String], probe: @escaping @Sendable (String) async -> Hit?) async -> [Hit] {
        var hits: [Hit] = []
        for await hit in run(hosts: hosts, probe: probe) { hits.append(hit) }
        return hits
    }
}

/// The phone's own LAN address, for the sweep and for media-server URLs.
public enum LocalNetwork {
    public struct InterfaceAddress: Sendable, Hashable {
        public var interface: String
        public var address: String
        public var netmask: String
    }

    #if canImport(Darwin)
    /// IPv4 addresses on interfaces that are up, not loopback, in private ranges. Wi-Fi (`en0`) first.
    public static func ipv4Addresses() -> [InterfaceAddress] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        var result: [InterfaceAddress] = []
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let ifa = ptr.pointee
            let flags = Int32(truncatingIfNeeded: ifa.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0 else { continue }
            guard let sa = ifa.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let address = numericHost(sa)
            let mask = ifa.ifa_netmask.map(numericHost) ?? "255.255.255.0"
            guard let v4 = LanIPv4(address), v4.isPrivate else { continue }
            result.append(InterfaceAddress(interface: String(cString: ifa.ifa_name), address: address, netmask: mask))
        }
        return result.sorted { lhs, rhs in
            (lhs.interface == "en0" ? 0 : 1, lhs.interface) < (rhs.interface == "en0" ? 0 : 1, rhs.interface)
        }
    }

    /// The Wi-Fi address: `en0` on iPhone and iPad.
    public static func wifiIPv4() -> String? {
        ipv4Addresses().first { $0.interface == "en0" }?.address ?? ipv4Addresses().first { $0.interface.hasPrefix("en") }?.address
    }

    private static func numericHost(_ sa: UnsafeMutablePointer<sockaddr>) -> String {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let rc = getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
        guard rc == 0 else { return "" }
        return host.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }
    #endif
}
