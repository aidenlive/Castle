import Foundation
import Observation
import WebKit
import CastleKit

/// What happened when the person pressed "Cast this".
enum FindVideoCastOutcome: Equatable, Sendable {
    /// Sent to the TV.
    case cast
    /// No TV chosen yet: the video waits at the top of the device list.
    case waitingForTV
    /// This TV can't play it; the sentence says why and what to do.
    case refused(String)
}

/// One message from the injected script (`FindVideoScript`), already out of WebKit's `Any`.
struct FindVideoMessage: Sendable, Equatable {
    enum Kind: String, Sendable { case req, media, mse, eme }
    let kind: Kind
    let url: URL?
    let contentType: String?
    let keySystem: String?
    /// The frame that made the request: its address is the Referer.
    let page: URL?
    let userAgent: String?

    /// `nil` for anything malformed: the page can post to the handler too, so nothing is trusted beyond shape.
    init?(body: Any) {
        guard let dict = body as? [String: Any], let t = dict["t"] as? String, let kind = Kind(rawValue: t) else { return nil }
        func string(_ key: String, max: Int) -> String? {
            guard let s = dict[key] as? String, !s.isEmpty, s.count <= max else { return nil }
            return s
        }
        self.kind = kind
        url = string("url", max: 8192).flatMap(URL.init(string:))
        contentType = string("ct", max: 255)
        keySystem = string("ks", max: 255)
        page = string("page", max: 8192).flatMap(URL.init(string:))
        userAgent = string("ua", max: 1024)
    }
}

/// A stream on the Find video list, with where it was seen.
struct FoundStream: Identifiable, Hashable, Sendable {
    let stream: SniffedStream
    let page: URL?
    let userAgent: String?
    var id: String { stream.id }
}

/// Find video (ADR 0011 step 3): an in-app browser that lists every stream the page plays.
/// Logic lives here and in CastleKit (`StreamCollector`, `StreamHeaders`, `ManifestFetcher`);
/// `FindVideoView` and `FindVideoWebView` only show it.
@MainActor @Observable
final class FindVideoModel: Identifiable {
    let id = UUID()
    /// Shown on the cast button ("Cast to Living Room"); nil when no TV is chosen yet.
    let receiverName: String?

    /// The address field.
    var address: String
    private(set) var pageURL: URL?
    private(set) var pageTitle: String?
    private(set) var isLoading = false
    private(set) var progress: Double = 0
    private(set) var canGoBack = false
    private(set) var found: [FoundStream] = []
    /// The stream the page is playing now, when the script could tell.
    private(set) var playingID: String?
    /// The page is on a platform that plays only in its own app.
    private(set) var protectedSite: ProtectedSite?
    /// DRM seen (EME, or a protected manifest): explains an empty list.
    private(set) var sawProtected = false
    private(set) var castingID: String?
    /// Per stream: why it can't go to this TV.
    private(set) var refusals: [String: String] = [:]

    @ObservationIgnored private var collector = StreamCollector()
    @ObservationIgnored private var seenIn: [String: (page: URL?, userAgent: String?)] = [:]
    @ObservationIgnored private weak var webView: WKWebView?
    @ObservationIgnored private var pendingLoad: URL?
    private let onCast: @MainActor (MediaItem) async -> FindVideoCastOutcome
    /// Recent links and favourites (ADR 0014): every page loaded here is a visit; the star saves the page.
    let links: LinksStore?
    /// Normalised links whose visit was already recorded where they entered the flow (typed, shared): their
    /// first load here only brings the page title, so one open counts once.
    @ObservationIgnored private var recordedElsewhere: Set<String> = []
    /// The page last recorded, so a reload or a late title doesn't count again.
    @ObservationIgnored private var lastRecorded: String?

    init(initialURL: URL?, receiverName: String?, links: LinksStore? = nil, initialAlreadyRecorded: Bool = false,
         onCast: @escaping @MainActor (MediaItem) async -> FindVideoCastOutcome) {
        self.receiverName = receiverName
        self.onCast = onCast
        self.links = links
        address = initialURL?.absoluteString ?? ""
        pendingLoad = initialURL
        protectedSite = initialURL.flatMap(ProtectedSites.match)
        if initialAlreadyRecorded, let initialURL, let key = LinkNormalizer.normalize(initialURL) { recordedElsewhere.insert(key) }
    }

    // MARK: Browser

    func attach(_ webView: WKWebView) {
        self.webView = webView
        if let url = pendingLoad {
            pendingLoad = nil
            webView.load(URLRequest(url: url))
        }
    }

    /// Loads what is in the address field: a URL, a bare host, or else a search.
    func go() {
        guard let url = Self.url(fromAddress: address) else { return }
        address = url.absoluteString
        if let webView { webView.load(URLRequest(url: url)) } else { pendingLoad = url }
    }

    func goBack() { webView?.goBack() }
    func reload() { webView?.reload() }

    static func url(fromAddress text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let u = URL(string: t), let s = u.scheme?.lowercased(), s == "http" || s == "https", u.host != nil { return u }
        if !t.contains(" "), t.contains("."), let u = URL(string: "https://" + t), u.host != nil { return u }
        var c = URLComponents(string: "https://duckduckgo.com/")
        c?.queryItems = [URLQueryItem(name: "q", value: t)]
        return c?.url
    }

    /// From the web view's KVO and navigation callbacks.
    func sync(from webView: WKWebView, addressToo: Bool) {
        isLoading = webView.isLoading
        progress = webView.estimatedProgress
        canGoBack = webView.canGoBack
        if let title = webView.title, !title.isEmpty, title != pageTitle {
            pageTitle = title
            // A title that arrives after the load finished (set by the page's scripts).
            if let url = pageURL, lastRecorded != nil, lastRecorded == LinkNormalizer.normalize(url) {
                links?.refreshTitle(url, title: title)
            }
        }
        if addressToo, let url = webView.url {
            pageURL = url
            address = url.absoluteString
        }
    }

    /// A new document in the main frame: its streams replace the last page's.
    func mainFrameCommitted(_ url: URL?) {
        collector.removeAll()
        seenIn = [:]
        playingID = nil
        refusals = [:]
        sawProtected = false
        pageTitle = nil
        pageURL = url
        protectedSite = url.flatMap(ProtectedSites.match)
        publish()
    }

    /// The main frame finished loading: a visit to Recent (ADR 0014), titled from `WKWebView.title`.
    func pageFinished(_ webView: WKWebView) {
        guard let links, let url = webView.url, let key = LinkNormalizer.normalize(url), !Self.isSearchPage(url) else { return }
        let title = webView.title
        if recordedElsewhere.remove(key) != nil || key == lastRecorded {
            links.refreshTitle(url, title: title)
        } else {
            links.visit(url, title: title)
        }
        lastRecorded = key
    }

    /// The search the address field falls back to: not a page the person opened.
    private static func isSearchPage(_ url: URL) -> Bool {
        url.host?.lowercased() == "duckduckgo.com" && (url.path.isEmpty || url.path == "/")
    }

    // MARK: Favourite

    /// The page in Find video is a favourite (the star's state follows the list).
    var isFavorite: Bool { links?.isFavorite(pageURL) ?? false }

    var canFavorite: Bool { links != nil && LinksStore.canSave(pageURL) }

    func toggleFavorite() {
        guard let links, let pageURL, LinksStore.canSave(pageURL) else { return }
        links.toggleFavorite(pageURL, title: pageTitle)
    }

    // MARK: Script messages

    func receive(_ message: FindVideoMessage) {
        switch message.kind {
        case .eme:
            collector.notePageDRM()
        case .req, .media, .mse:
            guard let url = message.url else { break }
            if let added = collector.add(url, contentType: message.contentType) {
                let context = (page: message.page ?? pageURL, userAgent: message.userAgent)
                seenIn[added.id] = context
                if added.role != .file { inspect(added.url, page: context.page, userAgent: context.userAgent) }
            }
            if message.kind != .req {
                let key = StreamSniffer.canonical(url).absoluteString
                if collector.offered.contains(where: { $0.id == key }) { playingID = key }
            }
        }
        publish()
    }

    /// Reads a manifest for DRM, master or rendition and height, with the page's headers.
    private func inspect(_ url: URL, page: URL?, userAgent: String?) {
        Task { [weak self] in
            let cookies = await BrowserStorage.cookies()
            let headers = StreamHeaders.make(stream: url, page: page, userAgent: userAgent, cookies: cookies)
            guard let report = await ManifestFetcher.inspectDeep(url, headers: headers) else { return }
            self?.apply(report, to: url)
        }
    }

    private func apply(_ report: ManifestReport, to url: URL) {
        collector.apply(report, to: url)
        publish()
    }

    private func publish() {
        sawProtected = collector.sawProtected
        found = collector.offered.map { s in
            let context = seenIn[s.id]
            return FoundStream(stream: s, page: context?.page ?? pageURL, userAgent: context?.userAgent)
        }
        if let playingID, !found.contains(where: { $0.id == playingID }) { self.playingID = nil }
    }

    // MARK: Casting

    func cast(_ stream: FoundStream) async {
        guard castingID == nil else { return }
        castingID = stream.id
        refusals[stream.id] = nil
        defer { castingID = nil }
        // Headers just before sending: cookies may have changed since the stream was seen (ADR 0011).
        let cookies = await BrowserStorage.cookies()
        let headers = StreamHeaders.make(stream: stream.stream.url, page: stream.page, userAgent: stream.userAgent, cookies: cookies)
        let fallbackTitle = stream.page?.host ?? stream.stream.url.host ?? String(localized: "Video")
        let media = ResolvedMedia(url: stream.stream.url, classification: stream.stream.classification,
                                  title: pageTitle ?? fallbackTitle, height: stream.stream.height,
                                  headers: headers, isLive: stream.stream.isLive)
        pausePage()
        let outcome = await onCast(media.mediaItem(id: MediaPreparer.newItemId()))
        if case let .refused(reason) = outcome { refusals[stream.id] = reason }
    }

    /// The TV plays it now; the phone should stop. Main frame only (iframes keep their own players).
    private func pausePage() {
        webView?.evaluateJavaScript("document.querySelectorAll('video,audio').forEach(function(m){try{m.pause()}catch(e){}});", completionHandler: nil)
    }
}
