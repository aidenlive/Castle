import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A web URL resolved to something a receiver can fetch directly.
public struct ResolvedMedia: Sendable, Hashable, Identifiable {
    public var url: URL
    public var classification: MediaClassification
    public var title: String
    public var artworkUrl: URL?
    /// Rendition height when known (chooser: "1080p").
    public var height: Int?
    /// The page's own label for this source ("SD", "English").
    public var label: String?
    /// Headers the TV should send (CRP `MediaItem.headers`); only the four allowed names.
    public var headers: [String: String]?
    public var isLive: Bool?
    /// The page's own title (`og:title`, JSON-LD or `<title>`) when a page was read; nil for a direct link.
    /// Recent links use it (ADR 0014); `title` falls back to the file name.
    public var pageTitle: String?

    public var id: String { url.absoluteString }

    public init(url: URL, classification: MediaClassification, title: String, artworkUrl: URL? = nil,
                height: Int? = nil, label: String? = nil, headers: [String: String]? = nil, isLive: Bool? = nil,
                pageTitle: String? = nil) {
        self.url = url; self.classification = classification; self.title = title; self.artworkUrl = artworkUrl
        self.height = height; self.label = label; self.headers = headers; self.isLive = isLive
        self.pageTitle = pageTitle
    }

    public func mediaItem(id: String) -> MediaItem {
        let clean = headers.map(StreamHeaders.allowlisted)
        return MediaItem(
            id: id, url: url.absoluteString, kind: classification.kind, format: classification.format,
            container: classification.container, mimeType: classification.mimeType,
            title: String(title.prefix(200)).isEmpty ? "Video" : String(title.prefix(200)),
            artworkUrl: artworkUrl.map(\.absoluteString).flatMap { $0.count <= 2048 ? $0 : nil },
            live: isLive == true ? true : nil,
            headers: clean?.isEmpty == false ? clean : nil,
            origin: .web)
    }
}

/// The answer for a pasted or shared link (ADR 0011).
public enum LinkResolution: Sendable, Hashable {
    /// Steps 1–2 found media: best first, never empty. More than one → the person chooses.
    case media([ResolvedMedia])
    /// Nothing without running the page: offer **Find video** on this address.
    case needsBrowser(URL)
    /// A platform that plays only in its own app: name it and offer to open it.
    case protectedSite(ProtectedSite)
    /// Everything found is DRM-protected. Castle never casts it.
    case drmProtected
}

public enum UrlResolutionError: Error, Sendable, Hashable {
    case notHTTP
    /// Nothing playable. `resolve(_:)` only; `resolveLink` answers `.needsBrowser`.
    case noPlayableMedia
    /// The server wants a sign-in (401/403). Castle never bypasses it.
    case signInRequired
    case unreachable(String)
    /// `resolve(_:)` only: the platform plays only in its own app.
    case protectedSite(ProtectedSite)
    /// `resolve(_:)` only: DRM signalled in the manifest.
    case drmProtected
}

/// Turns a pasted or shared URL into media, in the widening steps of ADR 0011:
/// 1. the URL or its `Content-Type` is a playable file or manifest;
/// 2. the page's HTML names media (`PageReader`; no scripts run).
/// Step 3, Find video, is the app's in-app browser. Known protected platforms are named before any fetch.
public struct UrlResolver: Sendable {
    public static let maxPageBytes = 512 * 1024
    /// Manifests read for DRM per page; more finds than this are offered unchecked (the TV refuses DRM anyway).
    static let maxManifestChecks = 4
    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport = URLSessionTransport.shared) {
        self.transport = transport
    }

    /// The best single item, for callers that cannot offer a choice.
    public func resolve(_ url: URL, capabilities: Capabilities? = nil) async throws -> ResolvedMedia {
        let resolution = try await resolveLink(url, capabilities: capabilities)
        switch resolution {
        case let .media(found): return found[0]
        case .needsBrowser: throw UrlResolutionError.noPlayableMedia
        case let .protectedSite(site): throw UrlResolutionError.protectedSite(site)
        case .drmProtected: throw UrlResolutionError.drmProtected
        }
    }

    public func resolveLink(_ url: URL, capabilities: Capabilities? = nil) async throws -> LinkResolution {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else {
            throw UrlResolutionError.notHTTP
        }
        if let site = ProtectedSites.match(url) { return .protectedSite(site) }

        // Step 1a: the path names media.
        if let byPath = Self.directClassification(url) {
            return try await direct(url, byPath)
        }

        let (data, response) = try await fetchHead(url)
        switch response.statusCode {
        case 401, 403: throw UrlResolutionError.signInRequired
        case 200..<300: break
        default: throw UrlResolutionError.unreachable("HTTP \(response.statusCode)")
        }
        let finalURL = response.url ?? url
        if finalURL != url, let site = ProtectedSites.match(finalURL) { return .protectedSite(site) }

        // Step 1b: the content type names media.
        let contentType = response.value(forHTTPHeaderField: "Content-Type") ?? ""
        if let byType = MediaTypes.classify(contentType: contentType), byType.kind != .image {
            return try await direct(finalURL, byType)
        }
        guard contentType.lowercased().contains("html") || contentType.isEmpty else { return .needsBrowser(finalURL) }

        // Step 2: read the page.
        let html = String(decoding: data.prefix(Self.maxPageBytes), as: UTF8.self)
        let reading = PageReader.read(html: html, pageURL: finalURL, preferring: capabilities)
        guard !reading.finds.isEmpty else { return .needsBrowser(finalURL) }

        let title = reading.title ?? Self.title(fromPath: finalURL)
        let referer = StreamHeaders.allowlisted(["Referer": StreamSniffer.canonical(finalURL).absoluteString])
        var offered: [ResolvedMedia] = []
        var sawDRM = false
        var checks = 0
        for find in reading.finds {
            var media = ResolvedMedia(url: find.url, classification: find.classification, title: title, artworkUrl: reading.image,
                                      height: find.height, label: find.label, headers: referer, pageTitle: reading.title)
            if find.classification.format != .progressive, checks < Self.maxManifestChecks {
                checks += 1
                if let report = await ManifestFetcher.inspectDeep(find.url, headers: referer, transport: transport) {
                    if report.isProtected { sawDRM = true; continue }
                    media.height = media.height ?? report.maxHeight
                    media.isLive = report.isLive
                }
            }
            offered.append(media)
        }
        if offered.isEmpty { return sawDRM ? .drmProtected : .needsBrowser(finalURL) }
        return .media(offered)
    }

    /// A direct file or manifest. Manifests are read for DRM; when they can't be read they are offered anyway.
    private func direct(_ url: URL, _ classification: MediaClassification) async throws -> LinkResolution {
        var media = ResolvedMedia(url: url, classification: classification, title: Self.title(fromPath: url))
        if classification.format != .progressive, let report = await ManifestFetcher.inspectDeep(url, transport: transport) {
            if report.isProtected { return .drmProtected }
            media.height = report.maxHeight
            media.isLive = report.isLive
        }
        return .media([media])
    }

    /// Step 1 by path: the page-reading media extensions plus `.ts` files pasted on their own.
    static func directClassification(_ url: URL) -> MediaClassification? {
        guard let c = MediaTypes.classify(url: url), c.kind != .image else { return nil }
        return c
    }

    /// HEAD first; servers that refuse HEAD get a GET (body capped by the caller).
    private func fetchHead(_ url: URL) async throws -> (Data, HTTPURLResponse) {
        do {
            var head = URLRequest(url: url, timeoutInterval: 8)
            head.httpMethod = "HEAD"
            let (_, r) = try await transport.send(head)
            let ct = r.value(forHTTPHeaderField: "Content-Type") ?? ""
            if r.statusCode < 400 && r.statusCode != 405 && !ct.isEmpty && !ct.lowercased().contains("html") {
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

    // MARK: HTML helpers (shared with PageReader and ManifestInspector)

    /// Attributes of one tag's inside (`name="v" name2='v' bare=v flag`). Names lower-cased; values raw.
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
            let key = name.lowercased()
            if result[key] == nil { result[key] = value }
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

    static let namedEntities: [String: String] = [
        "amp": "&", "quot": "\"", "apos": "'", "lt": "<", "gt": ">", "nbsp": "\u{00A0}", "ndash": "–", "mdash": "—",
        "hellip": "…", "rsquo": "\u{2019}", "lsquo": "\u{2018}", "rdquo": "\u{201D}", "ldquo": "\u{201C}", "sol": "/", "colon": ":",
    ]

    /// One pass over `&name;`, `&#NN;` and `&#xHH;`. Unknown entities stay as written.
    static func decodeEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var out = ""
        var i = s.startIndex
        while i < s.endIndex {
            guard s[i] == "&", let semi = s[i...].prefix(12).firstIndex(of: ";") else {
                out.append(s[i]); i = s.index(after: i); continue
            }
            let body = s[s.index(after: i)..<semi]
            var decoded: String?
            if body.hasPrefix("#x") || body.hasPrefix("#X") {
                decoded = UInt32(body.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
            } else if body.hasPrefix("#") {
                decoded = UInt32(body.dropFirst(), radix: 10).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
            } else {
                decoded = namedEntities[String(body)]
            }
            if let decoded {
                out += decoded
                i = s.index(after: semi)
            } else {
                out.append(s[i]); i = s.index(after: i)
            }
        }
        return out
    }

    static func title(fromPath url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let decoded = name.removingPercentEncoding ?? name
        return decoded.isEmpty || decoded == "/" ? (url.host ?? "Video") : decoded
    }
}
