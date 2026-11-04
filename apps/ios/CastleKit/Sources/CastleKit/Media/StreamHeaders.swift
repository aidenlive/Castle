import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A cookie as the in-app browser's store holds it, reduced to what matching needs. A value type,
/// so it crosses from WebKit's main-actor world into CastleKit without carrying `HTTPCookie` along.
public struct BrowserCookie: Sendable, Hashable {
    public var name: String
    public var value: String
    /// `example.org` (host-only) or `.example.org` (domain cookie).
    public var domain: String
    public var path: String
    public var isSecure: Bool
    public var expires: Date?

    public init(name: String, value: String, domain: String, path: String = "/", isSecure: Bool = false, expires: Date? = nil) {
        self.name = name; self.value = value; self.domain = domain; self.path = path; self.isSecure = isSecure; self.expires = expires
    }

    /// RFC 6265 §5.4: domain-match, path-match, secure only over https, not expired.
    public func matches(_ url: URL, now: Date = Date()) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if let expires, expires < now { return false }
        if isSecure && url.scheme?.lowercased() != "https" { return false }
        let d = domain.lowercased()
        let bare = d.hasPrefix(".") ? String(d.dropFirst()) : d
        guard host == bare || host.hasSuffix("." + bare) else { return false }
        let requestPath = url.path.isEmpty ? "/" : url.path
        let p = path.isEmpty ? "/" : path
        if requestPath == p { return true }
        guard requestPath.hasPrefix(p) else { return false }
        return p.hasSuffix("/") || requestPath.dropFirst(p.count).first == "/"
    }
}

/// The request headers a TV needs to fetch a stream the way the page did (ADR 0011, CRP `MediaItem.headers`).
/// Only `Referer`, `User-Agent`, `Origin` and `Cookie`, each at most 4096 characters (crp-v1.md).
public enum StreamHeaders {
    public static let maxValueLength = 4096

    /// Headers for fetching `stream` as seen from `page`.
    /// - Referer: the page address without its fragment.
    /// - Origin: only when the stream is on another origin (the browser sends it on cross-origin fetches).
    /// - User-Agent: the in-app browser's.
    /// - Cookie: the browser cookies that would go with a request to the stream's address.
    public static func make(stream: URL, page: URL?, userAgent: String?, cookies: [BrowserCookie], now: Date = Date()) -> [String: String] {
        var headers: [String: String] = [:]
        if let page, let scheme = page.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            headers["Referer"] = StreamSniffer.canonical(page).absoluteString
            if let pageOrigin = origin(of: page), pageOrigin != origin(of: stream) {
                headers["Origin"] = pageOrigin
            }
        }
        if let userAgent, !userAgent.isEmpty { headers["User-Agent"] = userAgent }
        if let cookie = cookieHeader(cookies, for: stream, now: now) { headers["Cookie"] = cookie }
        return allowlisted(headers)
    }

    /// `name=value; name2=value2` for the cookies matching `url`, longest path first (RFC 6265 §5.4),
    /// trimmed to whole cookies within the CRP length limit.
    public static func cookieHeader(_ cookies: [BrowserCookie], for url: URL, now: Date = Date()) -> String? {
        let matching = cookies.filter { $0.matches(url, now: now) }.enumerated()
            .sorted { a, b in a.element.path.count != b.element.path.count ? a.element.path.count > b.element.path.count : a.offset < b.offset }
            .map(\.element)
        var parts: [String] = []
        var length = 0
        for c in matching {
            let pair = "\(c.name)=\(c.value)"
            let added = pair.count + (parts.isEmpty ? 0 : 2)
            guard length + added <= maxValueLength else { continue }
            parts.append(pair)
            length += added
        }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    /// Keeps the four allowed names (any case in, canonical case out), drops empty and over-long values
    /// and values with line breaks.
    public static func allowlisted(_ headers: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for (name, value) in headers {
            guard let canonical = MediaItem.allowedHeaderNames.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { continue }
            let v = value.trimmingCharacters(in: .whitespaces)
            guard !v.isEmpty, v.count <= maxValueLength, !v.unicodeScalars.contains(where: { $0 == "\r" || $0 == "\n" }) else { continue }
            out[canonical] = v
        }
        return out
    }

    /// `https://host[:port]`, as browsers send it.
    public static func origin(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return nil }
        let defaultPort = scheme == "https" ? 443 : scheme == "http" ? 80 : nil
        if let port = url.port, port != defaultPort { return "\(scheme)://\(host):\(port)" }
        return "\(scheme)://\(host)"
    }
}

/// Whether a stream plays without the page's headers, found by asking its server.
public enum HeaderNeed: Sendable, Hashable {
    /// Plays with no headers: send none (any receiver can play it).
    case notNeeded
    /// Plays with the cookies alone.
    case cookiesOnly
    /// Needs Referer/Origin/User-Agent too (a hotlink-protected CDN).
    case all
    /// Could not tell (network error, or it fails even with the headers).
    case unknown
}

public enum HeaderNeedProbe {
    /// Asks for the first bytes without headers, then with cookies only, then with everything.
    /// Two kilobytes per try; manifests and files both answer a ranged GET.
    public static func probe(_ url: URL, headers: [String: String], transport: any HTTPTransport = URLSessionTransport.shared) async -> HeaderNeed {
        let all = StreamHeaders.allowlisted(headers)
        guard !all.isEmpty else { return .notNeeded }
        let bare = await fetch(url, headers: [:], transport: transport)
        if bare == true { return .notNeeded }
        if bare == nil { return .unknown }
        if let cookie = all["Cookie"], all.count > 1, await fetch(url, headers: ["Cookie": cookie], transport: transport) == true {
            return .cookiesOnly
        }
        if await fetch(url, headers: all, transport: transport) == true {
            return all.keys.contains("Cookie") && all.count == 1 ? .cookiesOnly : .all
        }
        return .unknown
    }

    /// true: 2xx; false: 401/403/404/410/451 (refused); nil: anything else.
    static func fetch(_ url: URL, headers: [String: String], transport: any HTTPTransport) async -> Bool? {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.httpMethod = "GET"
        request.setValue("bytes=0-2047", forHTTPHeaderField: "Range")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        let result = try? await transport.send(request)
        guard let response = result?.1 else { return nil }
        switch response.statusCode {
        case 200..<300: return true
        case 401, 403, 404, 410, 451: return false
        default: return nil
        }
    }
}

/// How much of `MediaItem.headers` a receiver can pass on when it fetches the stream.
public enum HeaderSupport: Sendable, Hashable {
    /// Every allowed header (Castle channel: CRP `requestHeaders`).
    case all
    /// Cookies only (AirPlay: `AVURLAssetHTTPCookiesKey`).
    case cookies
    /// None (Google Cast Default Media Receiver, DLNA).
    case nothing

    public static func of(_ endpointProtocol: EndpointProtocol, capabilities: Capabilities?) -> HeaderSupport {
        switch endpointProtocol {
        case .crp, .ecp, .cast, .dlna: return capabilities?.requestHeaders == true ? .all : .nothing
        case .airplay: return .cookies
        }
    }
}

/// Fits a found stream's headers to a receiver (ADR 0011 consequences).
public enum HeaderPolicy {
    public struct Outcome: Sendable, Hashable {
        /// The item to check and send. Keeps headers only when the receiver sends them, or when it
        /// can't but the stream needs them (then `CompatibilityCheck` refuses it with `.requestHeaders`).
        public var item: MediaItem
        /// The `Cookie` value for a platform player that takes cookies out of band (AirPlay).
        public var cookieHandOff: String?
        /// What the probe found (`.notNeeded` when nothing was probed).
        public var need: HeaderNeed
    }

    public static func fit(_ item: MediaItem, need: HeaderNeed, support: HeaderSupport) -> Outcome {
        guard let headers = item.headers, !headers.isEmpty else { return Outcome(item: item, cookieHandOff: nil, need: need) }
        var stripped = item
        stripped.headers = nil
        switch (support, need) {
        case (.all, _):
            return Outcome(item: item, cookieHandOff: nil, need: need)
        case (_, .notNeeded):
            return Outcome(item: stripped, cookieHandOff: nil, need: need)
        case (.cookies, .cookiesOnly), (.cookies, .unknown):
            // Unknown: try with what the platform can carry rather than refuse a stream that may well play.
            return Outcome(item: stripped, cookieHandOff: headers["Cookie"], need: need)
        case (.nothing, .unknown):
            return Outcome(item: stripped, cookieHandOff: nil, need: need)
        case (.cookies, .all), (.nothing, .cookiesOnly), (.nothing, .all):
            return Outcome(item: item, cookieHandOff: nil, need: need)
        }
    }

    /// Probes (only when the receiver can't send every header) and fits. Call just before sending:
    /// signed stream URLs may expire (ADR 0011).
    public static func prepare(_ item: MediaItem, support: HeaderSupport,
                               transport: any HTTPTransport = URLSessionTransport.shared) async -> Outcome {
        guard support != .all, let headers = item.headers, !headers.isEmpty, let url = item.urlValue else {
            return Outcome(item: item, cookieHandOff: nil, need: .notNeeded)
        }
        let need = await HeaderNeedProbe.probe(url, headers: headers, transport: transport)
        return fit(item, need: need, support: support)
    }

    /// Why a stream that needs headers can't go to this kind of receiver, and what to do instead.
    /// English source text; the app localizes the same sentences.
    public static func explanation(need: HeaderNeed, endpointProtocol: EndpointProtocol) -> String? {
        switch (endpointProtocol, need) {
        case (.cast, .all), (.cast, .cookiesOnly):
            return "Google Cast can't send the sign-in and page details this video needs. Cast it to a Roku with the Castle channel instead."
        case (.airplay, .all):
            return "This video only plays when the TV says which page it came from, and AirPlay can't. Cast it to a Roku with the Castle channel instead."
        case (.dlna, .all), (.dlna, .cookiesOnly):
            return "This TV can't send the sign-in and page details this video needs. Cast it to a Roku with the Castle channel instead."
        default:
            return nil
        }
    }
}

/// Fetches a found manifest and reads it: DRM, master or rendition, height (ADR 0011: refuse DRM).
public enum ManifestFetcher {
    public static func inspect(_ url: URL, headers: [String: String] = [:], transport: any HTTPTransport = URLSessionTransport.shared) async -> ManifestReport? {
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "GET"
        for (name, value) in StreamHeaders.allowlisted(headers) { request.setValue(value, forHTTPHeaderField: name) }
        let result = try? await transport.send(request)
        guard let result, (200..<300).contains(result.1.statusCode) else { return nil }
        let (data, response) = result
        let text = String(decoding: data.prefix(ManifestInspector.maxBytes), as: UTF8.self)
        return ManifestInspector.inspect(text, url: response.url ?? url)
    }

    /// A master's DRM is often signalled only in its renditions: read the first one too.
    public static func inspectDeep(_ url: URL, headers: [String: String] = [:], transport: any HTTPTransport = URLSessionTransport.shared) async -> ManifestReport? {
        guard var report = await inspect(url, headers: headers, transport: transport) else { return nil }
        if report.kind == .hlsMaster, !report.isProtected, let first = report.variants.first,
           let child = await inspect(first, headers: headers, transport: transport) {
            report.drm.formUnion(child.drm)
            if report.isLive == nil { report.isLive = child.isLive }
        }
        return report
    }
}
