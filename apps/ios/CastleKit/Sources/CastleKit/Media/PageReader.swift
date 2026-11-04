import Foundation

/// One playable address found in a page without running its scripts (ADR 0011 step 2).
public struct PageFind: Sendable, Hashable, Identifiable {
    public enum Source: String, Sendable, Hashable {
        case mediaElement, jsonLd, openGraph, twitter, linkAlternate, inlineConfig
    }

    public var url: URL
    public var classification: MediaClassification
    /// Rendition height, from a `<source>` attribute or the file name; nil when unknown.
    public var height: Int?
    /// A `<source>` label such as "SD" or "English", for the chooser.
    public var label: String?
    public var source: Source
    /// Where the address first appears in the page (UTF-8 offset), for stable ordering.
    public var position: Int

    public var id: String { url.absoluteString }
}

/// What a page offers: its finds, best first, and the title and picture to show with them.
public struct PageReading: Sendable, Hashable {
    public var finds: [PageFind]
    public var title: String?
    public var image: URL?
}

/// Reads an HTML page for media, following `packages/contracts/fixtures/pages/README.md`, the contract
/// every Castle sender runs. A small scanner, not an HTML parser or a script engine.
public enum PageReader {
    /// Path extensions that make a find media (contract rule 3). `.ts` and `.m4s` are segments.
    public static let mediaExtensions: Set<String> = ["m3u8", "mpd", "mp4", "m4v", "mov", "mkv", "webm", "mp3", "m4a", "aac", "flac", "wav"]
    /// Keys of inline configs whose string values may be media (contract rule 2).
    static let configKeys = ["file", "src", "source", "url", "hls", "hlsUrl", "dash", "dashUrl", "manifest",
                             "manifestUrl", "contentUrl", "videoUrl", "streamUrl", "mp4"]
    static let standardHeights: Set<Int> = [144, 240, 360, 480, 540, 576, 720, 1080, 1440, 2160, 4320]

    public static func read(html: String, pageURL: URL, preferring capabilities: Capabilities? = nil) -> PageReading {
        var scan = Scan()
        scan.run(html)
        let base = scan.baseHref.flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: pageURL)?.absoluteURL } ?? pageURL

        var byURL: [String: PageFind] = [:]
        var order: [String] = []
        for raw in scan.raws {
            guard let find = makeFind(raw, base: base) else { continue }
            let key = find.url.absoluteString
            if var existing = byURL[key] {
                if existing.height == nil { existing.height = find.height }
                if existing.label == nil { existing.label = find.label }
                byURL[key] = existing
            } else {
                byURL[key] = find
                order.append(key)
            }
        }
        let finds = rank(order.compactMap { byURL[$0] }, preferring: capabilities)

        func absolute(_ s: String?) -> URL? {
            guard let s, let u = resolve(s, base: base) else { return nil }
            return u
        }
        let title = scan.ogTitle ?? scan.jsonLdTitle ?? UrlResolver.htmlTitle(html)
        let image = absolute(scan.ogImage) ?? absolute(scan.jsonLdImage) ?? absolute(scan.poster)
        return PageReading(finds: finds, title: title.flatMap { $0.isEmpty ? nil : $0 }, image: image)
    }

    // MARK: Ranking

    /// Contract rule 6: HLS, DASH, progressive MP4/M4V/MOV video, other progressive video, audio; taller
    /// first within a tier, unknown heights after known, then page order. With capabilities, finds the
    /// receiver supports move ahead (stable).
    public static func rank(_ finds: [PageFind], preferring capabilities: Capabilities? = nil) -> [PageFind] {
        let sorted = finds.enumerated().sorted { a, b in
            let (x, y) = (a.element, b.element)
            let (tx, ty) = (tier(x.classification), tier(y.classification))
            if tx != ty { return tx < ty }
            switch (x.height, y.height) {
            case let (hx?, hy?) where hx != hy: return hx > hy
            case (.some, nil): return true
            case (nil, .some): return false
            default: break
            }
            if x.position != y.position { return x.position < y.position }
            return a.offset < b.offset
        }.map(\.element)
        guard let capabilities else { return sorted }
        return sorted.filter { supports(capabilities, $0.classification) } + sorted.filter { !supports(capabilities, $0.classification) }
    }

    static func tier(_ c: MediaClassification) -> Int {
        switch c.format {
        case .hls: return 0
        case .dash: return 1
        case .progressive:
            if c.kind == .audio { return 4 }
            return c.container == .mp4 || c.container == .mov ? 2 : 3
        }
    }

    public static func supports(_ caps: Capabilities, _ c: MediaClassification) -> Bool {
        guard caps.kinds.contains(c.kind), caps.formats.contains(c.format) else { return false }
        if c.format == .progressive, let container = c.container { return caps.containers.contains(container) }
        return true
    }

    // MARK: Turning raw strings into finds

    struct Raw {
        var value: String
        var type: String?
        var audio: Bool
        var heightText: String?
        var label: String?
        var source: PageFind.Source
        var position: Int
    }

    static func makeFind(_ raw: Raw, base: URL) -> PageFind? {
        guard let url = resolve(raw.value, base: base) else { return nil }
        guard var c = classify(url: url, type: raw.type) else { return nil }
        if raw.audio && c.kind != .audio {
            c.kind = .audio
            if let container = c.container { c.mimeType = MediaTypes.mimeType(for: container, kind: .audio) }
        }
        let height = raw.heightText.flatMap(height(fromAttribute:)) ?? height(fromURL: url)
        return PageFind(url: url, classification: c, height: c.kind == .audio ? nil : height,
                        label: raw.label, source: raw.source, position: raw.position)
    }

    /// An http(s) address relative to `base`, with the fragment dropped. `blob:`, `data:` and others are not media.
    static func resolve(_ s: String, base: URL) -> URL? {
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("blob:") || lower.hasPrefix("data:") || lower.hasPrefix("javascript:") { return nil }
        guard let absolute = (URL(string: trimmed, relativeTo: base) ?? URL(string: trimmed.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? "", relativeTo: base))?.absoluteURL,
              let scheme = absolute.scheme?.lowercased(), scheme == "http" || scheme == "https", absolute.host != nil,
              var parts = URLComponents(url: absolute, resolvingAgainstBaseURL: false) else { return nil }
        parts.fragment = nil
        return parts.url
    }

    /// A recognised video/audio type wins; otherwise a media path extension (rule 3).
    static func classify(url: URL, type: String?) -> MediaClassification? {
        if let type, let c = MediaTypes.classify(contentType: type), c.kind != .image, c.container != .ts {
            return c
        }
        let ext = url.pathExtension.lowercased()
        guard mediaExtensions.contains(ext) else { return nil }
        return MediaTypes.classify(pathExtension: ext)
    }

    /// "720", "720p", "1080P" → height.
    static func height(fromAttribute s: String) -> Int? {
        let digits = s.trimmingCharacters(in: .whitespaces).prefix { $0.isNumber }
        guard let n = Int(digits), (100...4320).contains(n) else { return nil }
        return n
    }

    /// `clip_720.mp4`, `lake-loop-1080.mp4`, `lesson3_360p.mp4`: a standard height in the last path segment.
    static func height(fromURL url: URL) -> Int? {
        let name = Array(url.lastPathComponent)
        var found: Int?
        var i = 0
        while i < name.count {
            guard name[i].isASCII, name[i].isNumber else { i += 1; continue }
            var j = i
            while j < name.count, name[j].isASCII, name[j].isNumber { j += 1 }
            if let n = Int(String(name[i..<j])), standardHeights.contains(n) { found = n }
            i = j
        }
        return found
    }

    // MARK: Inline configs

    /// String values of config keys and `loadSource("…")` arguments, JS escapes decoded.
    /// Positions are offsets into `text` (UTF-16), added to `offset` by the caller.
    static func configValues(in text: String) -> [(value: String, at: Int)] {
        var out: [(String, Int)] = []
        let ns = text as NSString
        for match in configRegex.matches(in: text) {
            let literal = ns.substring(with: match.range(at: 3))
            out.append((decodeJSString(String(literal.dropFirst().dropLast())), match.range.location))
        }
        for match in loadSourceRegex.matches(in: text) {
            let literal = ns.substring(with: match.range(at: 1))
            out.append((decodeJSString(String(literal.dropFirst().dropLast())), match.range.location))
        }
        // JSON embedded in a JS string: `"{\"file\":\"https:\/\/…\"}"`. Scan the unescaped copy too.
        if text.contains("\\\"") {
            let unescaped = text.replacingOccurrences(of: "\\\"", with: "\"")
            for (v, at) in configValues(in: unescaped) where !out.contains(where: { $0.0 == v }) {
                out.append((v, at))
            }
        }
        return out
    }

    static let configRegex = SendableRegex(
        #"(?<![A-Za-z0-9_$.])(["']?)("# + configKeys.joined(separator: "|") + #")\1\s*:\s*("(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*')"#,
        options: [.caseInsensitive])
    static let loadSourceRegex = SendableRegex(#"loadSource\(\s*("(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*')\s*\)"#)

    /// `\/`, `\"`, `\'`, `\\`, `\uXXXX`, `\xXX`.
    static func decodeJSString(_ s: String) -> String {
        guard s.contains("\\") else { return s }
        var out = ""
        var chars = s.makeIterator()
        while let c = chars.next() {
            guard c == "\\", let e = chars.next() else { out.append(c); continue }
            switch e {
            case "u", "x":
                var hex = ""
                for _ in 0..<(e == "u" ? 4 : 2) { if let h = chars.next() { hex.append(h) } }
                if let v = UInt32(hex, radix: 16), let scalar = Unicode.Scalar(v) { out.unicodeScalars.append(scalar) } else { out += "\\\(e)\(hex)" }
            case "n": out.append("\n")
            case "t": out.append("\t")
            default: out.append(e)
            }
        }
        return out
    }

    // MARK: JSON-LD

    static let mediaObjectTypes: Set<String> = ["videoobject", "audioobject", "mediaobject"]

    /// Walks any nesting (`@graph`, `associatedMedia`, arrays) for media objects.
    static func jsonLd(_ value: Any, at position: Int, into scan: inout Scan) {
        if let array = value as? [Any] {
            for v in array { jsonLd(v, at: position, into: &scan) }
            return
        }
        guard let object = value as? [String: Any] else { return }
        let types = strings(object["@type"]).map(localTypeName)
        if let type = types.first(where: mediaObjectTypes.contains) {
            let audio = type == "audioobject"
            let format = object["encodingFormat"] as? String
            for key in ["contentUrl", "embedUrl"] {
                for s in strings(object[key]) {
                    scan.raws.append(Raw(value: s, type: format, audio: audio, heightText: heightText(object["height"]),
                                         label: nil, source: .jsonLd, position: position))
                }
            }
            if scan.jsonLdTitle == nil, let name = object["name"] as? String { scan.jsonLdTitle = UrlResolver.decodeEntities(name) }
            if scan.jsonLdImage == nil { scan.jsonLdImage = strings(object["thumbnailUrl"]).first }
        }
        // Sorted keys: dictionary order is not stable, page order of nested objects is unknowable anyway.
        for key in object.keys.sorted() where key != "@context" {
            if let v = object[key], v is [String: Any] || v is [Any] { jsonLd(v, at: position, into: &scan) }
        }
    }

    /// `VideoObject`, `schema:VideoObject`, `https://schema.org/VideoObject` → `videoobject`.
    static func localTypeName(_ s: String) -> String {
        let afterSlash = s.split(separator: "/").last.map(String.init) ?? s
        let afterColon = afterSlash.split(separator: ":").last.map(String.init) ?? afterSlash
        return afterColon.lowercased()
    }

    static func strings(_ v: Any?) -> [String] {
        if let s = v as? String { return [s] }
        if let a = v as? [Any] { return a.compactMap { $0 as? String } }
        if let o = v as? [String: Any], let s = (o["url"] ?? o["@id"]) as? String { return [s] }
        return []
    }

    static func heightText(_ v: Any?) -> String? {
        if let n = v as? Int { return String(n) }
        if let s = v as? String { return s }
        if let o = v as? [String: Any] { return heightText(o["value"]) }
        return nil
    }

    // MARK: The scan

    struct Scan {
        var raws: [Raw] = []
        var baseHref: String?
        var ogTitle: String?
        var ogImage: String?
        var jsonLdTitle: String?
        var jsonLdImage: String?
        var poster: String?
        /// Open `<video>`/`<audio>` elements, innermost last (true = audio).
        private var media: [Bool] = []
        private var metas: [(key: String, content: String, at: Int)] = []

        mutating func run(_ html: String) {
            let bytes = Array(html.utf8)
            var tokenizer = HTMLTokenizer(bytes: bytes)
            while let token = tokenizer.next() {
                switch token {
                case let .tag(name, attrs, closing, at):
                    closing ? close(name) : open(name, attrs, at: at)
                case let .script(attrs, body, at):
                    script(attrs, body, at: at)
                }
            }
            finishMeta()
        }

        private mutating func close(_ name: String) {
            if name == "video" || name == "audio", !media.isEmpty { media.removeLast() }
        }

        private mutating func open(_ name: String, _ rawAttrs: [String: String], at: Int) {
            let attrs = rawAttrs.mapValues(UrlResolver.decodeEntities)
            switch name {
            case "base":
                if baseHref == nil, let href = attrs["href"] { baseHref = href }
            case "video", "audio":
                let audio = name == "audio"
                // `data-src`: lazy-loading players fill `src` from it later.
                for src in [attrs["src"], attrs["data-src"]].compactMap({ $0 }) {
                    raws.append(Raw(value: src, type: attrs["type"], audio: audio, heightText: nil, label: nil, source: .mediaElement, position: at))
                }
                if poster == nil, let p = attrs["poster"] { poster = p }
                if !attrs.keys.contains("/") { media.append(audio) }
            case "source":
                if let audio = media.last {
                    let heightText = ["res", "size", "height", "data-res", "data-quality", "label"].lazy.compactMap { attrs[$0] }
                        .first { PageReader.height(fromAttribute: $0) != nil }
                    for src in [attrs["src"], attrs["data-src"]].compactMap({ $0 }) {
                        raws.append(Raw(value: src, type: attrs["type"], audio: audio, heightText: heightText,
                                        label: attrs["label"], source: .mediaElement, position: at))
                    }
                }
            case "meta":
                if let key = (attrs["property"] ?? attrs["name"])?.lowercased(), let content = attrs["content"] {
                    metas.append((key, content, at))
                }
            case "link":
                let rels = (attrs["rel"] ?? "").lowercased().split(whereSeparator: \.isWhitespace)
                if rels.contains("alternate"), let type = attrs["type"], let href = attrs["href"],
                   let c = MediaTypes.classify(contentType: type), c.format != .progressive {
                    raws.append(Raw(value: href, type: type, audio: false, heightText: nil, label: attrs["title"], source: .linkAlternate, position: at))
                }
            default:
                break
            }
            // data-* attribute values (entity-decoded), e.g. Video.js `data-setup`.
            for (key, value) in attrs where key.hasPrefix("data-") && key != "data-src" && value.contains(":") {
                for (v, offset) in PageReader.configValues(in: value) {
                    raws.append(Raw(value: v, type: nil, audio: false, heightText: nil, label: nil, source: .inlineConfig, position: at + offset))
                }
            }
        }

        private mutating func script(_ attrs: [String: String], _ body: String, at: Int) {
            let type = (attrs["type"] ?? "").lowercased()
            if type.contains("ld+json") {
                if let data = body.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
                   let json = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
                    PageReader.jsonLd(json, at: at, into: &self)
                }
                return
            }
            // Templates (`text/template`, `text/html`) are not configs.
            guard type.isEmpty || type.contains("javascript") || type.contains("ecmascript") || type == "module" || type.contains("json") else { return }
            for (v, offset) in PageReader.configValues(in: body) {
                raws.append(Raw(value: v, type: nil, audio: false, heightText: nil, label: nil, source: .inlineConfig, position: at + offset))
            }
        }

        /// og:video / og:audio groups (a repeated URL property starts a new group), twitter:player:stream.
        private mutating func finishMeta() {
            struct Group { var urls: [String: String] = [:]; var type: String?; var height: String?; var at: Int }
            for kind in ["video", "audio"] {
                var groups: [Group] = []
                let urlKeys = ["og:\(kind)", "og:\(kind):url", "og:\(kind):secure_url"]
                for m in metas {
                    if urlKeys.contains(m.key) {
                        if groups.isEmpty || groups[groups.count - 1].urls[m.key] != nil { groups.append(Group(at: m.at)) }
                        groups[groups.count - 1].urls[m.key] = m.content
                    } else if m.key == "og:\(kind):type", !groups.isEmpty {
                        groups[groups.count - 1].type = m.content
                    } else if m.key == "og:\(kind):height", !groups.isEmpty {
                        groups[groups.count - 1].height = m.content
                    }
                }
                for g in groups {
                    let type = g.type?.lowercased() ?? ""
                    if type.contains("html") || type.contains("flash") || type.contains("shockwave") { continue }
                    let preferred = [urlKeys[2], urlKeys[1], urlKeys[0]].lazy.compactMap { g.urls[$0] }.first { !$0.isEmpty }
                    guard let value = preferred else { continue }
                    raws.append(Raw(value: value, type: g.type, audio: kind == "audio", heightText: g.height, label: nil, source: .openGraph, position: g.at))
                }
            }
            if let stream = metas.first(where: { $0.key == "twitter:player:stream" }) {
                let type = metas.first { $0.key == "twitter:player:stream:content_type" }?.content
                raws.append(Raw(value: stream.content, type: type, audio: false, heightText: nil, label: nil, source: .twitter, position: stream.at))
            }
            ogTitle = metas.first { $0.key == "og:title" && !$0.content.isEmpty }?.content
            ogImage = (metas.first { $0.key == "og:image:secure_url" } ?? metas.first { $0.key == "og:image" })?.content
        }
    }
}

/// Splits HTML into tags (with attributes) and script bodies. Skips comments, `<style>` bodies and
/// `<!doctype>`. Byte-based, so positions are UTF-8 offsets.
struct HTMLTokenizer {
    enum Token {
        case tag(name: String, attributes: [String: String], closing: Bool, at: Int)
        case script(attributes: [String: String], body: String, at: Int)
    }

    let bytes: [UInt8]
    var i = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    private static let lt = UInt8(ascii: "<"), gt = UInt8(ascii: ">"), slash = UInt8(ascii: "/"), bang = UInt8(ascii: "!")
    private static let eq = UInt8(ascii: "="), dq = UInt8(ascii: "\""), sq = UInt8(ascii: "'")

    mutating func next() -> Token? {
        while i < bytes.count {
            guard bytes[i] == Self.lt, i + 1 < bytes.count else { i += 1; continue }
            let start = i
            if starts(with: "<!--", at: i) {
                i = find("-->", from: i + 4).map { $0 + 3 } ?? bytes.count
                continue
            }
            if bytes[i + 1] == Self.bang || bytes[i + 1] == UInt8(ascii: "?") {
                i = bytes[i...].firstIndex(of: Self.gt).map { $0 + 1 } ?? bytes.count
                continue
            }
            let closing = bytes[i + 1] == Self.slash
            var j = i + (closing ? 2 : 1)
            let nameStart = j
            while j < bytes.count, Self.isNameByte(bytes[j]) { j += 1 }
            guard j > nameStart else { i += 1; continue }
            let name = String(decoding: bytes[nameStart..<j], as: UTF8.self).lowercased()
            let end = tagEnd(from: j)
            let attrText = String(decoding: bytes[j..<min(end, bytes.count)], as: UTF8.self)
            i = min(end + 1, bytes.count)
            if closing { return .tag(name: name, attributes: [:], closing: true, at: start) }
            var attrs = UrlResolver.attributes(attrText)
            let selfClosing = end > j && bytes[end - 1] == Self.slash
            if selfClosing { attrs["/"] = "" }
            if name == "script" || name == "style" {
                let bodyStart = i
                let bodyEnd = findCaseInsensitive("</\(name)", from: i) ?? bytes.count
                i = bytes[bodyEnd...].firstIndex(of: Self.gt).map { $0 + 1 } ?? bytes.count
                if name == "script" {
                    return .script(attributes: attrs, body: String(decoding: bytes[bodyStart..<bodyEnd], as: UTF8.self), at: bodyStart)
                }
                continue
            }
            return .tag(name: name, attributes: attrs, closing: false, at: start)
        }
        return nil
    }

    /// The `>` that ends a tag, skipping quoted attribute values.
    private func tagEnd(from k: Int) -> Int {
        var k = k
        while k < bytes.count {
            let b = bytes[k]
            if b == Self.gt { return k }
            if b == Self.eq {
                k += 1
                while k < bytes.count, bytes[k] == 0x20 || bytes[k] == 0x09 || bytes[k] == 0x0A || bytes[k] == 0x0D { k += 1 }
                if k < bytes.count, bytes[k] == Self.dq || bytes[k] == Self.sq {
                    let q = bytes[k]
                    k += 1
                    while k < bytes.count, bytes[k] != q { k += 1 }
                }
            }
            k += 1
        }
        return bytes.count
    }

    private static func isNameByte(_ b: UInt8) -> Bool {
        (b >= 0x61 && b <= 0x7A) || (b >= 0x41 && b <= 0x5A) || (b >= 0x30 && b <= 0x39) || b == 0x2D || b == 0x3A || b == 0x5F
    }

    private func starts(with s: String, at k: Int) -> Bool {
        let p = Array(s.utf8)
        guard k + p.count <= bytes.count else { return false }
        return Array(bytes[k..<k + p.count]) == p
    }

    private func find(_ s: String, from k: Int) -> Int? {
        let p = Array(s.utf8)
        var k = k
        while k + p.count <= bytes.count {
            if bytes[k] == p[0], Array(bytes[k..<k + p.count]) == p { return k }
            k += 1
        }
        return nil
    }

    private func findCaseInsensitive(_ s: String, from k: Int) -> Int? {
        let p = Array(s.lowercased().utf8)
        var k = k
        while k + p.count <= bytes.count {
            var ok = true
            for (n, c) in p.enumerated() {
                var b = bytes[k + n]
                if b >= 0x41 && b <= 0x5A { b += 0x20 }
                if b != c { ok = false; break }
            }
            if ok { return k }
            k += 1
        }
        return nil
    }
}
