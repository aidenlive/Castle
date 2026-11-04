import Foundation

/// A platform whose video plays only in its own DRM'd or token-locked player (ADR 0011).
/// Castle names it instead of trying: "<Site> plays only in its own app. Open it there and use its
/// AirPlay or Chromecast button."
public struct ProtectedSite: Sendable, Hashable {
    /// The name people know the service by, e.g. "YouTube".
    public var name: String
    /// The address to hand to `openURL`: the shared link itself, so the site's app opens on it when installed.
    public var openURL: URL

    public init(name: String, openURL: URL) {
        self.name = name
        self.openURL = openURL
    }

    /// English source text; the app localizes with the same sentence.
    public var message: String {
        "\(name) plays only in its own app. Open it there and use its AirPlay or Chromecast button."
    }
}

public enum ProtectedSites {
    /// Host suffix, optional path prefix, display name. A host matches itself and its subdomains
    /// (`m.youtube.com`, `www.netflix.com`); a path prefix narrows a shared host (`amazon.com/video`).
    static let table: [(host: String, path: String?, name: String)] = [
        ("youtube.com", nil, "YouTube"),
        ("youtu.be", nil, "YouTube"),
        ("youtube-nocookie.com", nil, "YouTube"),
        ("player.vimeo.com", nil, "Vimeo"),
        ("vimeo.com", nil, "Vimeo"),
        ("netflix.com", nil, "Netflix"),
        ("disneyplus.com", nil, "Disney+"),
        ("max.com", nil, "Max"),
        ("hbomax.com", nil, "Max"),
        ("hulu.com", nil, "Hulu"),
        ("primevideo.com", nil, "Prime Video"),
        ("amazon.com", "/video", "Prime Video"),
        ("amazon.com", "/gp/video", "Prime Video"),
        ("tv.apple.com", nil, "Apple TV"),
        ("peacocktv.com", nil, "Peacock"),
        ("paramountplus.com", nil, "Paramount+"),
    ]

    /// The protected platform a URL belongs to, or nil.
    public static func match(_ url: URL) -> ProtectedSite? {
        guard let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")), !host.isEmpty else { return nil }
        let path = url.path.lowercased()
        for entry in table where host == entry.host || host.hasSuffix("." + entry.host) {
            if let prefix = entry.path {
                guard path == prefix || path.hasPrefix(prefix + "/") else { continue }
            }
            return ProtectedSite(name: entry.name, openURL: url)
        }
        return nil
    }
}
