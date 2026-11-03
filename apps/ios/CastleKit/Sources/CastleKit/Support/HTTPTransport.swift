import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The one seam between Castle's protocol code and the network, so clients can be tested with a fake.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    public let session: URLSession

    public init(session: URLSession) {
        self.session = session
    }

    /// One shared session for LAN traffic, so short-lived clients do not each leak a URLSession.
    /// The idle timeout is long enough for a 20 s status long-poll; each request also sets its own.
    public static let shared = URLSessionTransport(session: makeLocalSession(requestTimeout: 40))

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    /// An ephemeral session for LAN traffic: no cache, no cookies, no waiting for connectivity.
    public static func makeLocalSession(requestTimeout: TimeInterval = 10) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = requestTimeout
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }
}

/// Runs `operation`, returning nil if it has not finished within `timeout` (the operation is cancelled).
public func withTimeout<T: Sendable>(_ timeout: Duration, _ operation: @escaping @Sendable () async -> T?) async -> T? {
    await withTaskGroup(of: T?.self) { group in
        group.addTask { await operation() }
        group.addTask {
            try? await Task.sleep(for: timeout)
            return nil
        }
        let first = await group.next() ?? nil
        group.cancelAll()
        return first
    }
}

extension URL {
    /// `http://host:port` with IPv6 literals bracketed.
    static func httpBase(host: String, port: Int) -> URL? {
        let h = host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        return URL(string: "http://\(h):\(port)")
    }
}
