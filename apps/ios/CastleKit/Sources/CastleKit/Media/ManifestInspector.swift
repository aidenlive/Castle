import Foundation

/// A DRM system named in a manifest or by the page's EME use.
public enum DrmSystem: String, Sendable, Hashable, CaseIterable {
    case fairPlay, widevine, playReady, clearKey, other
}

/// What the text of an HLS playlist or DASH MPD says about a stream.
public struct ManifestReport: Sendable, Hashable {
    public enum Kind: Sendable, Hashable { case hlsMaster, hlsMedia, dash, unknown }

    public var kind: Kind
    /// DRM systems signalled. Non-empty means Castle never casts it (ADR 0011).
    public var drm: Set<DrmSystem>
    /// HLS master: the variant playlist URLs, best first (highest bandwidth). Empty otherwise.
    public var variants: [URL]
    /// HLS master: alternate audio/subtitle and I-frame playlists. Like variants, never offered on their own.
    public var renditions: [URL]
    /// The tallest rendition named (HLS `RESOLUTION`, DASH `height`).
    public var maxHeight: Int?
    /// HLS media playlist without `#EXT-X-ENDLIST`, or DASH `type="dynamic"`.
    public var isLive: Bool?

    public var isProtected: Bool { !drm.isEmpty }

    public init(kind: Kind, drm: Set<DrmSystem> = [], variants: [URL] = [], renditions: [URL] = [], maxHeight: Int? = nil, isLive: Bool? = nil) {
        self.kind = kind; self.drm = drm; self.variants = variants; self.renditions = renditions
        self.maxHeight = maxHeight; self.isLive = isLive
    }
}

/// Reads manifest text. Pure functions; fetching is the caller's job.
public enum ManifestInspector {
    /// The largest manifest Castle reads. Masters and MPDs are small; long live media playlists are cut.
    public static let maxBytes = 256 * 1024

    public static func inspect(_ text: String, url: URL) -> ManifestReport {
        let head = text.drop { $0.isWhitespace || $0 == "\u{FEFF}" }
        if head.hasPrefix("#EXTM3U") { return inspectHLS(text, url: url) }
        if head.hasPrefix("<") && !xmlOpenTags("MPD", in: text).isEmpty { return inspectDASH(text) }
        return ManifestReport(kind: .unknown)
    }

    // MARK: HLS

    static func inspectHLS(_ text: String, url: URL) -> ManifestReport {
        var drm: Set<DrmSystem> = []
        var variants: [(url: URL, bandwidth: Int)] = []
        var renditions: [URL] = []
        var maxHeight: Int?
        var pendingStreamInf: [String: String]?
        var hasSegments = false
        var hasEndList = false

        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-KEY:") || line.hasPrefix("#EXT-X-SESSION-KEY:") {
                let attrs = hlsAttributes(String(line[line.index(after: line.firstIndex(of: ":")!)...]))
                if let system = hlsKeyDRM(attrs) { drm.insert(system) }
            } else if line.hasPrefix("#EXT-X-STREAM-INF:") {
                let attrs = hlsAttributes(String(line.dropFirst("#EXT-X-STREAM-INF:".count)))
                pendingStreamInf = attrs
                if let h = attrs["RESOLUTION"].flatMap(height(fromResolution:)) { maxHeight = max(maxHeight ?? 0, h) }
            } else if line.hasPrefix("#EXT-X-MEDIA:") || line.hasPrefix("#EXT-X-I-FRAME-STREAM-INF:") {
                let attrs = hlsAttributes(String(line[line.index(after: line.firstIndex(of: ":")!)...]))
                if let uri = attrs["URI"], let u = URL(string: uri, relativeTo: url)?.absoluteURL { renditions.append(u) }
            } else if line.hasPrefix("#EXTINF") {
                hasSegments = true
            } else if line.hasPrefix("#EXT-X-ENDLIST") {
                hasEndList = true
            } else if !line.hasPrefix("#") {
                if let attrs = pendingStreamInf, let v = URL(string: line, relativeTo: url)?.absoluteURL {
                    variants.append((v, Int(attrs["BANDWIDTH"] ?? attrs["AVERAGE-BANDWIDTH"] ?? "") ?? 0))
                }
                pendingStreamInf = nil
            }
        }
        if !variants.isEmpty {
            let ordered = variants.enumerated().sorted { a, b in
                a.element.bandwidth != b.element.bandwidth ? a.element.bandwidth > b.element.bandwidth : a.offset < b.offset
            }.map(\.element.url)
            return ManifestReport(kind: .hlsMaster, drm: drm, variants: ordered, renditions: renditions, maxHeight: maxHeight)
        }
        return ManifestReport(kind: hasSegments ? .hlsMedia : .unknown, drm: drm, maxHeight: nil,
                              isLive: hasSegments ? !hasEndList : nil)
    }

    /// `METHOD=AES-128` with a plain key URI is not DRM: the player fetches the key by URL.
    /// `SAMPLE-AES` / `SAMPLE-AES-CTR`, a DRM key format, or an `skd://` URI is.
    static func hlsKeyDRM(_ attrs: [String: String]) -> DrmSystem? {
        let method = (attrs["METHOD"] ?? "").uppercased()
        guard method != "NONE", !method.isEmpty else { return nil }
        let format = (attrs["KEYFORMAT"] ?? "identity").lowercased()
        let uri = (attrs["URI"] ?? "").lowercased()
        if uri.hasPrefix("skd://") || format == "com.apple.streamingkeydelivery" { return .fairPlay }
        if format != "identity", let system = drmSystem(forIdentifier: format) { return system }
        if method.hasPrefix("SAMPLE-AES") { return .other }
        if format != "identity" { return .other }
        return nil
    }

    /// `KEY=VALUE,KEY="quoted, value"` → map. Keys upper-cased.
    static func hlsAttributes(_ s: String) -> [String: String] {
        var result: [String: String] = [:]
        var key = ""
        var value = ""
        var inKey = true
        var quoted = false
        func flush() {
            let k = key.trimmingCharacters(in: .whitespaces).uppercased()
            if !k.isEmpty { result[k] = value }
            key = ""; value = ""; inKey = true
        }
        for ch in s {
            if inKey {
                if ch == "=" { inKey = false } else if ch == "," { flush() } else { key.append(ch) }
            } else if ch == "\"" {
                quoted.toggle()
            } else if ch == "," && !quoted {
                flush()
            } else {
                value.append(ch)
            }
        }
        flush()
        return result
    }

    static func height(fromResolution s: String) -> Int? {
        let parts = s.lowercased().split(separator: "x")
        guard parts.count == 2 else { return nil }
        return Int(parts[1].trimmingCharacters(in: .whitespaces))
    }

    // MARK: DASH

    static func inspectDASH(_ text: String) -> ManifestReport {
        var drm: Set<DrmSystem> = []
        // Any ContentProtection means encrypted media; the scheme only says which system.
        for attrs in xmlOpenTags("ContentProtection", in: text) {
            drm.insert(drmSystem(forIdentifier: attrs["schemeiduri"] ?? "") ?? .other)
        }
        var maxHeight: Int?
        for attrs in xmlOpenTags("Representation", in: text) {
            if let h = attrs["height"].flatMap({ Int($0) }) { maxHeight = max(maxHeight ?? 0, h) }
        }
        let live = xmlOpenTags("MPD", in: text).first.map { $0["type"]?.lowercased() == "dynamic" }
        return ManifestReport(kind: .dash, drm: drm, maxHeight: maxHeight, isLive: live)
    }

    /// Attributes of every opening (or self-closing) tag whose local name is `name`, with or without
    /// a namespace prefix (`<ContentProtection`, `<cenc:ContentProtection`). Attribute names lower-cased.
    static func xmlOpenTags(_ name: String, in text: String) -> [[String: String]] {
        var result: [[String: String]] = []
        var rest = text[...]
        while let lt = rest.firstIndex(of: "<") {
            let afterLt = rest.index(after: lt)
            guard let end = rest[afterLt...].firstIndex(of: ">") else { break }
            let inner = rest[afterLt..<end]
            let tagName = inner.prefix { !$0.isWhitespace && $0 != "/" && $0 != ">" }
            let local = tagName.split(separator: ":").last.map(String.init) ?? ""
            if !tagName.isEmpty, local.caseInsensitiveCompare(name) == .orderedSame {
                result.append(UrlResolver.attributes(String(inner.dropFirst(tagName.count))))
            }
            rest = rest[rest.index(after: end)...]
        }
        return result
    }

    /// Key-system names and DASH/HLS system ids.
    public static func drmSystem(forIdentifier raw: String) -> DrmSystem? {
        let s = raw.lowercased()
        if s.contains("edef8ba9-79d6-4ace-a3c8-27dcd51d21ed") || s.contains("widevine") { return .widevine }
        if s.contains("9a04f079-9840-4286-ab92-e65be0885f95") || s.contains("playready") { return .playReady }
        if s.contains("94ce86fb-07ff-4f43-adb8-93d2fa968ca2") || s.contains("fairplay") || s.contains("com.apple.fps")
            || s.contains("streamingkeydelivery") { return .fairPlay }
        if s.contains("e2719d58-a985-b3c9-781a-b030af78d30e") || s.contains("1077efec-c0b2-4d02-ace3-3c1e52e2fb4b")
            || s.contains("clearkey") { return .clearKey }
        if s.contains("urn:mpeg:dash:mp4protection") || s.contains("urn:uuid:") || s.contains("com.") { return .other }
        return nil
    }
}
