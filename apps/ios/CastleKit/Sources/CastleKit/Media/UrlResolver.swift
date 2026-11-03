import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A web URL resolved to something a receiver can fetch directly.
public struct ResolvedMedia: Sendable, Hashable {
    public var url: URL
    public var classification: MediaClassification
    public var title: String
    public var artworkUrl: URL?

    public func mediaItem(id: String) -> MediaItem {
        MediaItem(
            id: id, url: url.absoluteString, kind: classification.kind, format: classification.format,
            container: classification.container, mimeType: classification.mimeType,
            title: String(title.prefix(200)).isEmpty ? "Video" : String(title.prefix(200)),
            artworkUrl: artworkUrl.map(\.absoluteString).flatMap { $0.count <= 2048 ? $0 : nil },
            origin: .web)
    }
}

public enum UrlResolutionError: Error, Sendable, Hashable {
    case notHTTP
    /// The page has no directly playable media. The app shows the spec's sentence:
    /// "Castle couldn't find a video file on this page. Play it in the site's own app and use its cast button."
    case noPlayableMedia
    /// The server wants a sign-in (401/403). Castle never bypasses it.
    case signInRequired
    case unreachable(String)
}

/// Turns a pasted or shared URL into a MediaItem (spec "Media sources").
///
/// Rules: a URL whose path or Content-Type names a media type is used as is; an HTML page is read for
/// `og:video` metadata only. Page scripts are never executed and players are never scraped.
public struct UrlResolver: Sendable {
    public static let maxPageBytes = 512 * 1024
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport = URLSessionTransport.shared) {
        self.transport = transport
    }

    public func resolve(_ url: URL) async throws -> ResolvedMedia {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { throw UrlResolutionError.notHTTP }

        if let byPath = MediaTypes.classify(url: url) {
            return ResolvedMedia(url: url, classification: byPath, title: Self.title(fromPath: url), artworkUrl: nil)
        }

        let (data, response) = try await fetchHead(url)
        switch response.statusCode {
        case 401, 403: throw UrlResolutionError.signInRequired
        case 200..<300: break
        default: throw UrlResolutionError.unreachable("HTTP \(response.statusCode)")
        }
        let contentType = response.value(forHTTPHeaderField: "Content-Type") ?? ""
        let finalURL = response.url ?? url
        if let byType = MediaTypes.classify(contentType: contentType) {
            return ResolvedMedia(url: finalURL, classification: byType, title: Self.title(fromPath: finalURL), artworkUrl: nil)
        }
        guard contentType.lowercased().contains("html") else { throw UrlResolutionError.noPlayableMedia }

        let html = String(decoding: data.prefix(Self.maxPageBytes), as: UTF8.self)
        let meta = Self.openGraph(html: html, base: finalURL)
        guard let video = meta.video else { throw UrlResolutionError.noPlayableMedia }

        let classification: MediaClassification
        if let declared = meta.videoType.flatMap(MediaTypes.classify(contentType:)) {
            classification = declared
        } else if let byPath = MediaTypes.classify(url: video) {
            classification = byPath
        } else {
            // og:video often points at an embeddable player page; only a media Content-Type counts.
            let (_, r) = try await fetchHead(video, headOnly: true)
            guard let byType = MediaTypes.classify(contentType: r.value(forHTTPHeaderField: "Content-Type") ?? "") else {
                throw UrlResolutionError.noPlayableMedia
            }
            classification = byType
        }
        let title = meta.title ?? Self.htmlTitle(html) ?? Self.title(fromPath: finalURL)
        return ResolvedMedia(url: video, classification: classification, title: title, artworkUrl: meta.image)
    }

    /// HEAD first; servers that refuse HEAD get a GET (body capped by the caller).
    private func fetchHead(_ url: URL, headOnly: Bool = false) async throws -> (Data, HTTPURLResponse) {
        do {
            var head = URLRequest(url: url, timeoutInterval: 8)
            head.httpMethod = "HEAD"
            let (_, r) = try await transport.send(head)
            let ct = r.value(forHTTPHeaderField: "Content-Type") ?? ""
            if headOnly || (r.statusCode < 400 && !ct.lowercased().contains("html") && r.statusCode != 405) {
                return (Data(), r)
            }
            if r.statusCode == 401 || r.statusCode == 403 { return (Data(), r) }
            var get = URLRequest(url: url, timeoutInterval: 10)
            get.httpMethod = "GET"
            // Never download a whole video to read a page: ask for the head of the body only.
            get.setValue("bytes=0-\(Self.maxPageBytes - 1)", forHTTPHeaderField: "Range")
            return try await transport.send(get)
        } catch let e as UrlResolutionError {
            throw e
        } catch {
            throw UrlResolutionError.unreachable(error.localizedDescription)
        }
    }

    // MARK: HTML metadata

    public struct OpenGraph: Sendable, Hashable {
        public var video: URL?
        public var videoType: String?
        public var title: String?
        public var image: URL?
    }

    /// Reads `<meta property="og:…" content="…">` tags. Prefers `og:video:secure_url`, then
    /// `og:video:url`, then `og:video`.
    public static func openGraph(html: String, base: URL) -> OpenGraph {
        var props: [String: String] = [:]
        for tag in metaTags(html) {
            let key = (tag["property"] ?? tag["name"])?.lowercased()
            guard let key, key.hasPrefix("og:"), let content = tag["content"], props[key] == nil else { continue }
            props[key] = decodeEntities(content)
        }
        func url(_ s: String?) -> URL? {
            guard let s, !s.isEmpty, let u = URL(string: s, relativeTo: base)?.absoluteURL,
                  let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
            return u
        }
        return OpenGraph(
            video: url(props["og:video:secure_url"]) ?? url(props["og:video:url"]) ?? url(props["og:video"]),
            videoType: props["og:video:type"],
            title: props["og:title"].flatMap { $0.isEmpty ? nil : $0 },
            image: url(props["og:image:secure_url"]) ?? url(props["og:image"]))
    }

    /// Attribute maps of every `<meta …>` tag. A small scanner, not an HTML parser: enough for head metadata.
    static func metaTags(_ html: String) -> [[String: String]] {
        var tags: [[String: String]] = []
        var rest = html[...]
        while let start = rest.range(of: "<meta", options: .caseInsensitive) {
            guard let end = rest[start.upperBound...].firstIndex(of: ">") else { break }
            tags.append(attributes(String(rest[start.upperBound..<end])))
            rest = rest[rest.index(after: end)...]
        }
        return tags
    }

    static func attributes(_ s: String) -> [String: String] {
        var result: [String: String] = [:]
        let chars = Array(s)
        var i = 0
        func skipSpace() { while i < chars.count, chars[i].isWhitespace || chars[i] == "/" { i += 1 } }
        while i < chars.count {
            skipSpace()
            var name = ""
            while i < chars.count, !chars[i].isWhitespace, chars[i] != "=", chars[i] != "/" { name.append(chars[i]); i += 1 }
            guard !name.isEmpty else { i += 1; continue }
            while i < chars.count, chars[i].isWhitespace { i += 1 }
            var value = ""
            if i < chars.count, chars[i] == "=" {
                i += 1
                while i < chars.count, chars[i].isWhitespace { i += 1 }
                if i < chars.count, chars[i] == "\"" || chars[i] == "'" {
                    let quote = chars[i]; i += 1
                    while i < chars.count, chars[i] != quote { value.append(chars[i]); i += 1 }
                    i += 1
                } else {
                    while i < chars.count, !chars[i].isWhitespace { value.append(chars[i]); i += 1 }
                }
            }
            result[name.lowercased()] = value
        }
        return result
    }

    static func htmlTitle(_ html: String) -> String? {
        guard let open = html.range(of: "<title", options: .caseInsensitive),
              let gt = html[open.upperBound...].firstIndex(of: ">"),
              let close = html.range(of: "</title>", options: .caseInsensitive, range: gt..<html.endIndex) else { return nil }
        let t = decodeEntities(String(html[html.index(after: gt)..<close.lowerBound])).trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = s
        for (entity, ch) in [("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&#x2F;", "/"), ("&#47;", "/"), ("&amp;", "&")] {
            out = out.replacingOccurrences(of: entity, with: ch)
        }
        return out
    }

    static func title(fromPath url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let decoded = name.removingPercentEncoding ?? name
        return decoded.isEmpty || decoded == "/" ? (url.host ?? "Video") : decoded
    }
}
