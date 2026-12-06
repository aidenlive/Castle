import Foundation

/// "Same link" for recent links and favourites (ADR 0014), as defined by
/// `packages/contracts/fixtures/links/normalize.json`:
///
/// - only `http` and `https` links are kept;
/// - scheme and host lower-cased, default port, user info and `#fragment` removed;
/// - tracking parameters removed (`utm_*`, `fbclid`, `gclid`, `dclid`, `msclkid`, `mc_eid`, `igshid`, `si`),
///   every other parameter kept exactly as written (same text, same order, nothing re-encoded);
/// - a bare `/` path removed.
public enum LinkNormalizer {
    /// Parameter names removed when normalising (compared case-insensitively, after percent-decoding).
    static let trackingNames: Set<String> = ["fbclid", "gclid", "dclid", "msclkid", "mc_eid", "igshid", "si"]

    /// The normalised form of `input`, or nil when the link is not kept (not http/https, or not a URL).
    public static func normalize(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let components = components(trimmed) else { return nil }
        guard let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        guard var host = components.percentEncodedHost?.lowercased(), !host.isEmpty else { return nil }
        if host.contains(":"), !host.hasPrefix("[") { host = "[\(host)]" }

        var result = "\(scheme)://\(host)"
        if let port = components.port, port != (scheme == "https" ? 443 : 80) {
            result += ":\(port)"
        }
        let path = components.percentEncodedPath
        if path != "/" { result += path }
        // The raw query text: kept parameters keep their original spelling and order.
        if let query = components.percentEncodedQuery {
            let kept = query.split(separator: "&", omittingEmptySubsequences: true).filter { !isTracking(String($0)) }
            if !kept.isEmpty { result += "?" + kept.joined(separator: "&") }
        }
        return result
    }

    public static func normalize(_ url: URL) -> String? {
        normalize(url.absoluteString)
    }

    /// The host of a normalised link without a leading `www.`: the title of a link that has none.
    public static func displayHost(_ normalized: String) -> String {
        var host = hostname(normalized)
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }

    /// `URLComponents` refuses some text that browsers accept (a space in the path); `URL(string:)` encodes it.
    private static func components(_ text: String) -> URLComponents? {
        if let c = URLComponents(string: text) { return c }
        guard let url = URL(string: text) else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)
    }

    private static func isTracking(_ pair: String) -> Bool {
        let rawName = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? pair
        let spaced = rawName.replacingOccurrences(of: "+", with: " ")
        let name = (spaced.removingPercentEncoding ?? spaced).lowercased()
        return name.hasPrefix("utm_") || trackingNames.contains(name)
    }

    /// The host part of a normalised link (no port), brackets kept for IPv6.
    static func hostname(_ normalized: String) -> String {
        guard let start = normalized.range(of: "://") else { return normalized }
        var authority = normalized[start.upperBound...]
        if let end = authority.firstIndex(where: { $0 == "/" || $0 == "?" }) {
            authority = authority[..<end]
        }
        if authority.hasPrefix("[") {
            if let close = authority.firstIndex(of: "]") { return String(authority[...close]) }
            return String(authority)
        }
        if let colon = authority.lastIndex(of: ":") { return String(authority[..<colon]) }
        return String(authority)
    }
}
