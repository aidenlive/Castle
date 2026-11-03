#if canImport(Darwin)
import Darwin
import Foundation

/// A datagram received during an SSDP search, with its sender's IPv4 address.
public struct SsdpPacket: Sendable, Hashable {
    public var data: Data
    public var host: String

    public init(data: Data, host: String) {
        self.data = data; self.host = host
    }

    public var message: SsdpMessage? { SSDP.parse(data) }
}

/// SSDP over a BSD UDP socket.
///
/// Unicast (an M-SEARCH sent straight to `<host>:1900`) needs only the Local Network permission.
/// Multicast (to 239.255.255.250) needs `com.apple.developer.networking.multicast` on iOS; the app only
/// calls `searchMulticast` when built with `CASTLE_MULTICAST` (ADR 0007). BSD sockets are used rather
/// than `NWConnectionGroup` because M-SEARCH replies arrive unicast at the sending socket's port, which
/// one socket handles directly.
public enum SsdpSocket {
    public enum Failure: Error, Sendable, Hashable {
        case socket(Int32)
        case send(Int32)
    }

    /// Sends each `(message, host)` pair from one socket, then collects replies for `listen` seconds.
    public static func search(sends: [(Data, String)], listen: TimeInterval, multicastTTL: UInt8? = nil) async throws -> [SsdpPacket] {
        let work = sends.map { SendItem(data: $0.0, host: $0.1) }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(with: Result { try run(work, listen: listen, multicastTTL: multicastTTL) })
            }
        }
    }

    /// Unicast M-SEARCH for each search target to each host.
    public static func searchUnicast(hosts: [String], searchTargets: [String], listen: TimeInterval = 1.5) async throws -> [SsdpPacket] {
        var sends: [(Data, String)] = []
        for host in hosts {
            for st in searchTargets { sends.append((SSDP.mSearch(searchTarget: st, unicastHost: host), host)) }
        }
        return try await search(sends: sends, listen: listen)
    }

    /// Multicast M-SEARCH. Requires the multicast entitlement on iOS.
    public static func searchMulticast(searchTargets: [String], listen: TimeInterval = 3) async throws -> [SsdpPacket] {
        let sends = searchTargets.map { (SSDP.mSearch(searchTarget: $0), SSDP.multicastAddress) }
        return try await search(sends: sends, listen: listen, multicastTTL: 2)
    }

    private struct SendItem: Sendable { let data: Data; let host: String }

    private static func run(_ sends: [SendItem], listen: TimeInterval, multicastTTL: UInt8?) throws -> [SsdpPacket] {
        let fd = socket(AF_INET, SOCK_DGRAM, Int32(IPPROTO_UDP))
        guard fd >= 0 else { throw Failure.socket(errno) }
        defer { close(fd) }

        var yes: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        if var ttl = multicastTTL {
            _ = setsockopt(fd, Int32(IPPROTO_IP), IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))
        }
        var timeout = timeval(tv_sec: 0, tv_usec: 200_000)
        _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var sentAny = false
        var lastError: Int32 = 0
        for (i, item) in sends.enumerated() {
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = SSDP.port.bigEndian
            guard inet_pton(AF_INET, item.host, &addr.sin_addr) == 1 else { continue }
            let result = item.data.withUnsafeBytes { buf in
                withUnsafePointer(to: &addr) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, buf.baseAddress, buf.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            if result >= 0 { sentAny = true } else { lastError = errno }
            // Pace large unicast batches so the Wi-Fi driver does not drop them.
            if i % 32 == 31 { usleep(5_000) }
        }
        guard sentAny || sends.isEmpty else { throw Failure.send(lastError) }

        var packets: [SsdpPacket] = []
        let deadline = Date().addingTimeInterval(listen)
        var buffer = [UInt8](repeating: 0, count: 8192)
        while Date() < deadline {
            var from = sockaddr_in()
            var fromLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = buffer.withUnsafeMutableBytes { buf in
                withUnsafeMutablePointer(to: &from) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        recvfrom(fd, buf.baseAddress, buf.count, 0, $0, &fromLen)
                    }
                }
            }
            if n > 0 {
                packets.append(SsdpPacket(data: Data(buffer[0..<n]), host: ipv4String(from.sin_addr)))
            }
            // n < 0 with EAGAIN is the receive timeout tick; loop until the deadline.
        }
        return packets
    }

    static func ipv4String(_ addr: in_addr) -> String {
        var a = addr
        var out = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        let ok = out.withUnsafeMutableBufferPointer { buf in
            inet_ntop(AF_INET, &a, buf.baseAddress, socklen_t(INET_ADDRSTRLEN)) != nil
        }
        guard ok else { return "" }
        return out.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }
}
#endif
