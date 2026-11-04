import Foundation

/// A stream seen while a page plays in Find video (ADR 0011 step 3).
public struct SniffedStream: Sendable, Hashable, Identifiable {
    public enum Role: Sendable, Hashable {
        /// An HLS master playlist (variants inside), known from its text or guessed from its name.
        case hlsMaster
        /// An HLS media playlist (one rendition), or one not yet inspected.
        case hlsPlaylist
        case dash
        /// A progressive file: MP4, WebM, MP3, …
        case file
    }

    public var url: URL
    public var classification: MediaClassification
    public var role: Role
    public var height: Int?
    /// Signalled DRM (from the manifest, or EME on the page). Never offered.
    public var isProtected: Bool
    /// From an HLS media playlist without `#EXT-X-ENDLIST` or a dynamic MPD.
    public var isLive: Bool?
    /// Order of discovery, for stable ranking.
    public var sequence: Int

    public var id: String { url.absoluteString }

    public init(url: URL, classification: MediaClassification, role: Role, height: Int? = nil,
                isProtected: Bool = false, isLive: Bool? = nil, sequence: Int = 0) {
        self.url = url; self.classification = classification; self.role = role; self.height = height
        self.isProtected = isProtected; self.isLive = isLive; self.sequence = sequence
    }
}

/// Why a request seen in the page is not a stream to offer.
public enum SniffIgnoreReason: Sendable, Hashable {
    case notHTTP, blobOrData, adOrTracker, segment, initChunk, textTrack, notMedia
}

public enum SniffVerdict: Sendable, Hashable {
    case stream(SniffedStream)
    case ignored(SniffIgnoreReason)

    public var stream: SniffedStream? {
        if case let .stream(s) = self { return s }
        return nil
    }
}

/// Classifies a URL (and the content type, when known) that a page fetched or gave a media element.
/// Keeps manifests and whole files; drops segments, init chunks, captions, ads and trackers.
public enum StreamSniffer {
    static let segmentExtensions: Set<String> = ["ts", "m4s", "m4f", "cmfv", "cmfa", "cmft", "fmp4", "m2ts", "mts", "key"]
    static let textTrackExtensions: Set<String> = ["vtt", "webvtt", "srt", "ttml", "dfxp", "xml"]
    static let segmentContentTypes: Set<String> = ["video/mp2t", "video/iso.segment", "audio/iso.segment"]
    static let textTrackContentTypes: Set<String> = ["text/vtt", "application/ttml+xml", "application/x-subrip"]

    /// Ad servers, ad verification and analytics hosts whose media is never what the person pressed play on.
    /// A host matches itself and its subdomains.
    public static let adAndTrackerHosts: Set<String> = [
        "doubleclick.net", "2mdn.net", "googlesyndication.com", "googleadservices.com", "google-analytics.com",
        "googletagmanager.com", "googletagservices.com", "imasdk.googleapis.com", "adnxs.com", "adsrvr.org",
        "amazon-adsystem.com", "moatads.com", "scorecardresearch.com", "doubleverify.com", "adsafeprotected.com",
        "springserve.com", "spotxchange.com", "spotx.tv", "fwmrm.net", "freewheel.tv", "tremorhub.com", "teads.tv",
        "innovid.com", "serving-sys.com", "flashtalking.com", "criteo.com", "criteo.net", "taboola.com",
        "outbrain.com", "pubmatic.com", "rubiconproject.com", "openx.net", "smartadserver.com", "adform.net",
        "yieldmo.com", "jwpltx.com", "litix.io", "conviva.com", "nr-data.net", "hotjar.com", "facebook.net",
        "chartbeat.net", "omtrdc.net", "demdex.net", "mathtag.com", "casalemedia.com", "advertising.com",
        "adtechus.com", "unrulymedia.com", "vidoomy.com", "connatix.com", "aniview.com", "imrworldwide.com",
    ]
    /// Path segments that mark ad and tracking requests on otherwise ordinary hosts.
    static let adPathSegments: Set<String> = ["ads", "ad", "adserver", "advert", "adverts", "vast", "vmap", "vpaid", "pagead", "preroll", "midroll", "beacon", "pixel"]

    public static func classify(_ url: URL, contentType: String? = nil, sequence: Int = 0) -> SniffVerdict {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "blob" || scheme == "data" { return .ignored(.blobOrData) }
        guard scheme == "http" || scheme == "https", url.host != nil else { return .ignored(.notHTTP) }
        if isAdOrTracker(url) { return .ignored(.adOrTracker) }

        let ext = url.pathExtension.lowercased()
        let name = url.lastPathComponent.lowercased()
        let path = url.path.lowercased()
        let bareType = contentType.flatMap { $0.split(separator: ";").first }.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }

        if textTrackExtensions.contains(ext) || bareType.map(textTrackContentTypes.contains) == true { return .ignored(.textTrack) }
        if segmentExtensions.contains(ext) || bareType.map(segmentContentTypes.contains) == true { return .ignored(.segment) }
        if path.contains("/fragments(") || path.contains("/qualitylevels(") { return .ignored(.segment) }

        let classification: MediaClassification
        if let byType = bareType.flatMap(MediaTypes.classify(contentType:)), byType.kind != .image, byType.container != .ts {
            classification = byType
        } else if PageReader.mediaExtensions.contains(ext), let byExt = MediaTypes.classify(pathExtension: ext) {
            classification = byExt
        } else {
            return .ignored(.notMedia)
        }

        let role: SniffedStream.Role
        switch classification.format {
        case .hls: role = looksLikeMaster(url) ? .hlsMaster : .hlsPlaylist
        case .dash: role = .dash
        case .progressive:
            if isInitChunk(name) { return .ignored(.initChunk) }
            if isSegmentName(name, query: url.query) { return .ignored(.segment) }
            role = .file
        }
        let height = classification.kind == .audio ? nil : PageReader.height(fromURL: url)
        return .stream(SniffedStream(url: canonical(url), classification: classification, role: role, height: height, sequence: sequence))
    }

    /// The URL without its fragment (fragments never reach the server).
    public static func canonical(_ url: URL) -> URL {
        guard url.fragment != nil, var c = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        c.fragment = nil
        return c.url ?? url
    }

    public static func isAdOrTracker(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        var labels = host.split(separator: ".")
        while labels.count >= 2 {
            if adAndTrackerHosts.contains(labels.joined(separator: ".")) { return true }
            labels.removeFirst()
        }
        return url.pathComponents.contains { adPathSegments.contains($0.lowercased()) }
    }

    /// `init.mp4`, `init-v1.m4s`, `video_init.mp4`, `IS.mp4` (Akamai init segment).
    static func isInitChunk(_ name: String) -> Bool {
        let stem = (name as NSString).deletingPathExtension
        return stem == "init" || stem == "is" || stem.hasPrefix("init-") || stem.hasPrefix("init_")
            || stem.hasSuffix("-init") || stem.hasSuffix("_init") || stem.hasSuffix(".init")
    }

    /// `seg-12.mp4`, `segment_00012.m4a`, `chunk-3.aac`, `frag7.mp4`, `00042.mp4`, `17.m4a`, and byte-range
    /// addressing in the query (`range=0-500000`). A bare number is a segment only when short or zero-padded
    /// and not a rendition height (`720.mp4` is a file); long numbers are usually ids (`8841236.mp4`).
    static func isSegmentName(_ name: String, query: String?) -> Bool {
        if let q = query?.lowercased(), q.contains("range=") || q.contains("bytestart=") { return true }
        let stem = (name as NSString).deletingPathExtension
        if !stem.isEmpty, stem.allSatisfy({ $0.isASCII && $0.isNumber }) {
            if let n = Int(stem), PageReader.standardHeights.contains(n), !stem.hasPrefix("0") { return false }
            return stem.hasPrefix("0") || stem.count <= 4
        }
        return segmentNameRegex.firstMatch(in: stem) != nil
    }

    static let segmentNameRegex = SendableRegex(#"(^|[-_.])(seg|segment|chunk|frag|fragment|part)[-_]?\d+$"#, options: [.caseInsensitive])

    /// Master playlists are usually named `master`, `index`, `playlist` or `manifest`; renditions carry
    /// a size (`720p`, `1280x720`, `_2000k`) or a rendition word (`chunklist`, `media_`, `prog_index`).
    static func looksLikeMaster(_ url: URL) -> Bool {
        let stem = (url.lastPathComponent as NSString).deletingPathExtension.lowercased()
        if renditionNameRegex.firstMatch(in: stem) != nil { return false }
        // `…/720/index.m3u8`: a numbered folder is a rendition.
        let parent = url.deletingLastPathComponent().lastPathComponent
        if let n = Int(parent), PageReader.standardHeights.contains(n) || n > 1000 { return false }
        return ["master", "index", "playlist", "manifest", "main", "video", "stream", "live"].contains { stem.contains($0) }
    }

    static let renditionNameRegex = SendableRegex(#"chunklist|prog_index|media[-_]|variant|rendition|\d{3,4}p|\d{3,4}x\d{3,4}|[-_]\d+k(bps)?$|audio|subtitle"#)
}

/// The live list of streams in Find video: deduplicated, protected ones removed, renditions of a
/// known master folded into it, best first.
public struct StreamCollector: Sendable {
    public private(set) var streams: [SniffedStream] = []
    /// Rendition playlists of a master already listed, and protected streams: never listed again.
    private var suppressed: Set<String> = []
    private var nextSequence = 0
    /// The page used EME (`requestMediaKeySystemAccess`): what it plays is DRM-protected.
    public private(set) var pageUsesDRM = false
    /// Something protected was seen and left out, so the empty state can say why.
    public private(set) var sawProtected = false

    public init() {}

    /// Classifies and adds. Returns the stream when it is new.
    @discardableResult
    public mutating func add(_ url: URL, contentType: String? = nil) -> SniffedStream? {
        guard case var .stream(s) = StreamSniffer.classify(url, contentType: contentType, sequence: nextSequence) else { return nil }
        let key = s.id
        guard !suppressed.contains(key) else { return nil }
        guard !streams.contains(where: { $0.id == key }) else { return nil }
        nextSequence += 1
        s.sequence = nextSequence
        streams.append(s)
        sort()
        return s
    }

    /// Applies what a manifest's text said: master or rendition, DRM, height, live.
    public mutating func apply(_ report: ManifestReport, to url: URL) {
        let key = StreamSniffer.canonical(url).absoluteString
        guard let i = streams.firstIndex(where: { $0.id == key }) else { return }
        if report.isProtected {
            streams.remove(at: i)
            suppressed.insert(key)
            sawProtected = true
            return
        }
        switch report.kind {
        case .hlsMaster:
            streams[i].role = .hlsMaster
            let children = Set((report.variants + report.renditions).map { StreamSniffer.canonical($0).absoluteString })
            suppressed.formUnion(children)
            streams.removeAll { children.contains($0.id) }
        case .hlsMedia:
            if streams[i].role == .hlsMaster { streams[i].role = .hlsPlaylist }
        case .dash, .unknown:
            break
        }
        if let h = report.maxHeight { streams[i].height = h }
        if let live = report.isLive { streams[i].isLive = live }
        sort()
    }

    /// The page asked for a DRM key system. Castle offers nothing it plays from then on (ADR 0011).
    public mutating func notePageDRM() {
        pageUsesDRM = true
        sawProtected = true
    }

    /// Streams to offer: none once the page has used DRM, since its media is protected.
    public var offered: [SniffedStream] { pageUsesDRM ? [] : streams }

    public mutating func removeAll() {
        streams = []
        suppressed = []
        pageUsesDRM = false
        sawProtected = false
    }

    /// Masters and DASH first, then renditions, then files (taller first, video before audio), then order seen.
    private mutating func sort() {
        streams.sort { a, b in
            let (ra, rb) = (Self.rank(a), Self.rank(b))
            if ra != rb { return ra < rb }
            if (a.height ?? -1) != (b.height ?? -1) { return (a.height ?? -1) > (b.height ?? -1) }
            return a.sequence < b.sequence
        }
    }

    static func rank(_ s: SniffedStream) -> Int {
        switch s.role {
        case .hlsMaster: return 0
        case .dash: return 1
        case .hlsPlaylist: return 2
        case .file:
            if s.classification.kind == .audio { return 5 }
            return s.classification.container == .mp4 || s.classification.container == .mov ? 3 : 4
        }
    }
}
