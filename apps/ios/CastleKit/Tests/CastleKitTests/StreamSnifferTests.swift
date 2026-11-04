import Foundation
import Testing
@testable import CastleKit

@Suite("Stream sniffer")
struct StreamSnifferTests {
    func verdict(_ s: String, _ contentType: String? = nil) -> SniffVerdict {
        StreamSniffer.classify(URL(string: s)!, contentType: contentType)
    }

    func role(_ s: String, _ contentType: String? = nil) -> SniffedStream.Role? {
        verdict(s, contentType).stream?.role
    }

    @Test("manifests: masters by name, renditions by size or rendition word")
    func manifests() {
        #expect(role("https://v.example/show/master.m3u8") == .hlsMaster)
        #expect(role("https://v.example/show/index.m3u8?token=abc") == .hlsMaster)
        #expect(role("https://v.example/show/playlist.m3u8") == .hlsMaster)
        #expect(role("https://v.example/show/720p.m3u8") == .hlsPlaylist)
        #expect(role("https://v.example/show/chunklist_b2000000.m3u8") == .hlsPlaylist)
        #expect(role("https://v.example/show/720/index.m3u8") == .hlsPlaylist)
        #expect(role("https://v.example/show/audio_en.m3u8") == .hlsPlaylist)
        #expect(role("https://v.example/show/stream.mpd") == .dash)
    }

    @Test("content type classifies extensionless requests")
    func contentTypes() {
        #expect(verdict("https://v.example/play?id=9", "application/vnd.apple.mpegurl").stream?.classification.format == .hls)
        #expect(verdict("https://v.example/play?id=9", "application/dash+xml").stream?.classification.format == .dash)
        #expect(verdict("https://v.example/file?id=9", "video/mp4").stream?.role == .file)
        #expect(verdict("https://v.example/seg?id=9", "video/MP2T") == .ignored(.segment))
        #expect(verdict("https://v.example/cc?id=9", "text/vtt; charset=utf-8") == .ignored(.textTrack))
        #expect(verdict("https://v.example/img?id=9", "image/jpeg") == .ignored(.notMedia))
    }

    @Test("segments and init chunks are never offered")
    func segments() {
        #expect(verdict("https://v.example/hls/720/seg00012.ts") == .ignored(.segment))
        #expect(verdict("https://v.example/dash/v/17.m4s") == .ignored(.segment))
        #expect(verdict("https://v.example/dash/v/init.mp4") == .ignored(.initChunk))
        #expect(verdict("https://v.example/dash/v/video_init.mp4") == .ignored(.initChunk))
        #expect(verdict("https://v.example/a/segment_00012.m4a") == .ignored(.segment))
        #expect(verdict("https://v.example/a/chunk-3.aac") == .ignored(.segment))
        #expect(verdict("https://v.example/v/frag7.mp4") == .ignored(.segment))
        #expect(verdict("https://v.example/v/00042.mp4") == .ignored(.segment))
        #expect(verdict("https://v.example/v/clip.mp4?range=0-500000") == .ignored(.segment))
        #expect(verdict("https://v.example/v/QualityLevels(2000000)/Fragments(video=0)") == .ignored(.segment))
        #expect(verdict("https://v.example/keys/k1.key") == .ignored(.segment))
    }

    @Test("whole files are offered, with height from the name")
    func files() {
        #expect(verdict("https://v.example/v/720.mp4").stream?.height == 720)
        #expect(verdict("https://v.example/v/8841236.mp4").stream?.role == .file)
        #expect(verdict("https://v.example/v/lake-loop_1080p.mp4").stream?.height == 1080)
        #expect(verdict("https://v.example/v/talk.webm").stream?.classification.container == .webm)
        #expect(verdict("https://a.example/ep/042-long-way-round.mp3").stream?.classification.kind == .audio)
        #expect(verdict("https://a.example/ep/042-long-way-round.mp3").stream?.height == nil)
    }

    @Test("ads, trackers, captions, blob and data URLs are ignored")
    func ignored() {
        #expect(verdict("https://pubads.g.doubleclick.net/gampad/ads?iu=x") == .ignored(.adOrTracker))
        #expect(verdict("https://s0.2mdn.net/videoplayback/ad.mp4") == .ignored(.adOrTracker))
        #expect(verdict("https://imasdk.googleapis.com/js/sdkloader/ima3.js") == .ignored(.adOrTracker))
        #expect(verdict("https://cdn.news.example/ads/preroll-30s.mp4") == .ignored(.adOrTracker))
        #expect(verdict("https://cdn.news.example/vast/creative.mp4") == .ignored(.adOrTracker))
        #expect(verdict("https://v.example/subs/en.vtt") == .ignored(.textTrack))
        #expect(verdict("blob:https://v.example/5b1c9e2a") == .ignored(.blobOrData))
        #expect(verdict("data:video/mp4;base64,AAAA") == .ignored(.blobOrData))
        #expect(verdict("ftp://v.example/a.mp4") == .ignored(.notHTTP))
        #expect(verdict("https://v.example/player.js") == .ignored(.notMedia))
        // Not an ad host: label-wise match only.
        #expect(verdict("https://notdoubleclick.net.example/v/a.mp4").stream != nil)
    }

    @Test("the fragment is dropped")
    func fragment() {
        #expect(verdict("https://v.example/v/a.mp4#t=10").stream?.url.absoluteString == "https://v.example/v/a.mp4")
    }
}

@Suite("Stream collector")
struct StreamCollectorTests {
    let base = URL(string: "https://cdn.example/show/")!

    @Test("deduplicates and ranks masters, DASH, renditions, files by height, audio last")
    func ranking() {
        var c = StreamCollector()
        c.add(URL(string: "a.mp3", relativeTo: base)!.absoluteURL)
        c.add(URL(string: "clip_480.mp4", relativeTo: base)!.absoluteURL)
        c.add(URL(string: "clip_1080.mp4", relativeTo: base)!.absoluteURL)
        c.add(URL(string: "720p.m3u8", relativeTo: base)!.absoluteURL)
        c.add(URL(string: "stream.mpd", relativeTo: base)!.absoluteURL)
        c.add(URL(string: "master.m3u8", relativeTo: base)!.absoluteURL)
        #expect(c.add(URL(string: "master.m3u8#x", relativeTo: base)!.absoluteURL) == nil)
        #expect(c.add(URL(string: "seg-1.ts", relativeTo: base)!.absoluteURL) == nil)
        #expect(c.offered.map(\.url.lastPathComponent) == ["master.m3u8", "stream.mpd", "720p.m3u8", "clip_1080.mp4", "clip_480.mp4", "a.mp3"])
    }

    @Test("a master's text folds its renditions into it, before and after they are seen")
    func folding() throws {
        let master = Fixtures.manifestText("manifests/clear-master.m3u8")
        let masterURL = URL(string: "https://cdn.example/show/master.m3u8")!
        var c = StreamCollector()
        c.add(URL(string: "https://cdn.example/show/720/index.m3u8")!)
        c.add(masterURL)
        c.apply(ManifestInspector.inspect(master, url: masterURL), to: masterURL)
        #expect(c.add(URL(string: "https://cdn.example/show/1080/index.m3u8")!) == nil)
        #expect(c.offered.map(\.url) == [masterURL])
        #expect(c.offered.first?.height == 1080)
        #expect(c.offered.first?.role == .hlsMaster)
    }

    @Test("a protected manifest is removed and never listed again")
    func drm() {
        let text = Fixtures.manifestText("manifests/fairplay-master.m3u8")
        let url = URL(string: "https://secure.example/t/master.m3u8")!
        var c = StreamCollector()
        c.add(url)
        c.apply(ManifestInspector.inspect(text, url: url), to: url)
        #expect(c.offered.isEmpty)
        #expect(c.sawProtected)
        #expect(c.add(url) == nil)
    }

    @Test("EME use on the page withholds everything")
    func eme() {
        var c = StreamCollector()
        c.add(URL(string: "https://cdn.example/a/master.m3u8")!)
        c.notePageDRM()
        #expect(c.offered.isEmpty)
        #expect(c.pageUsesDRM)
        c.removeAll()
        #expect(!c.pageUsesDRM)
    }
}

@Suite("Stream headers")
struct StreamHeadersTests {
    let page = URL(string: "https://www.news.example/story/1#video")!
    let stream = URL(string: "https://media.cdn.example/v/master.m3u8")!

    @Test("Referer, cross-origin Origin, User-Agent and matching cookies")
    func make() {
        let cookies = [
            BrowserCookie(name: "session", value: "abc", domain: ".cdn.example", path: "/"),
            BrowserCookie(name: "deep", value: "1", domain: "media.cdn.example", path: "/v"),
            BrowserCookie(name: "other", value: "x", domain: "news.example"),
            BrowserCookie(name: "old", value: "y", domain: ".cdn.example", expires: Date(timeIntervalSince1970: 0)),
            BrowserCookie(name: "narrow", value: "z", domain: ".cdn.example", path: "/video"),
        ]
        let h = StreamHeaders.make(stream: stream, page: page, userAgent: "Mozilla/5.0 Castle", cookies: cookies)
        #expect(h["Referer"] == "https://www.news.example/story/1")
        #expect(h["Origin"] == "https://www.news.example")
        #expect(h["User-Agent"] == "Mozilla/5.0 Castle")
        #expect(h["Cookie"] == "deep=1; session=abc")
        #expect(Set(h.keys).isSubset(of: MediaItem.allowedHeaderNames))
    }

    @Test("no Origin on the same origin")
    func sameOrigin() {
        let h = StreamHeaders.make(stream: URL(string: "https://www.news.example/v/a.mp4")!, page: page, userAgent: nil, cookies: [])
        #expect(h["Origin"] == nil)
        #expect(h.keys.sorted() == ["Referer"])
    }

    @Test("secure cookies only over https")
    func secure() {
        let c = BrowserCookie(name: "s", value: "1", domain: "cdn.example", isSecure: true)
        #expect(c.matches(URL(string: "https://cdn.example/a")!))
        #expect(!c.matches(URL(string: "http://cdn.example/a")!))
        #expect(!c.matches(URL(string: "https://evilcdn.example/a")!))
    }

    @Test("only the four allowed headers, within the CRP length limit")
    func allowlist() {
        let long = String(repeating: "a", count: 5000)
        let h = StreamHeaders.allowlisted(["referer": "https://a.example/", "Authorization": "Bearer x", "X-Forwarded-For": "1.2.3.4",
                                           "user-agent": long, "Cookie": "a=1\r\nX: y", "Origin": "https://a.example"])
        #expect(h == ["Referer": "https://a.example/", "Origin": "https://a.example"])
    }

    @Test("a long cookie jar is cut at whole cookies")
    func cookieLimit() {
        let cookies = (0..<300).map { BrowserCookie(name: "c\($0)", value: String(repeating: "v", count: 20), domain: "cdn.example") }
        let header = StreamHeaders.cookieHeader(cookies, for: URL(string: "https://cdn.example/a.mp4")!)
        #expect((header?.count ?? 0) <= StreamHeaders.maxValueLength)
        #expect(header?.hasSuffix("v") == true)
    }

    @Test("a found item carries only allowed headers into MediaItem")
    func mediaItem() throws {
        let c = MediaClassification(kind: .video, format: .hls, container: nil, mimeType: "application/vnd.apple.mpegurl")
        let r = ResolvedMedia(url: stream, classification: c, title: "Clip", headers: ["Referer": "https://a.example/", "X-Token": "t"])
        let item = r.mediaItem(id: "f1")
        #expect(item.headers == ["Referer": "https://a.example/"])
        try item.validate()
    }
}

@Suite("Header need and policy")
struct HeaderPolicyTests {
    let url = URL(string: "https://cdn.example/v/master.m3u8")!
    let headers = ["Referer": "https://news.example/a", "Cookie": "s=1", "User-Agent": "UA"]

    @Test("probe: plays bare, with cookies, only with everything")
    func probe() async {
        let bare = FakeTransport { _ in (206, "", [:]) }
        #expect(await HeaderNeedProbe.probe(url, headers: headers, transport: bare) == .notNeeded)

        let cookies = FakeTransport { req in req.value(forHTTPHeaderField: "Cookie") == "s=1" ? (206, "", [:]) : (403, "", [:]) }
        #expect(await HeaderNeedProbe.probe(url, headers: headers, transport: cookies) == .cookiesOnly)

        let referer = FakeTransport { req in req.value(forHTTPHeaderField: "Referer") != nil ? (200, "", [:]) : (403, "", [:]) }
        #expect(await HeaderNeedProbe.probe(url, headers: headers, transport: referer) == .all)

        let broken = FakeTransport { _ in (500, "", [:]) }
        #expect(await HeaderNeedProbe.probe(url, headers: headers, transport: broken) == .unknown)
        #expect(await HeaderNeedProbe.probe(url, headers: [:], transport: broken) == .notNeeded)
    }

    func item() -> MediaItem {
        MediaItem(id: "i", url: url.absoluteString, kind: .video, format: .hls, title: "T", headers: headers)
    }

    @Test("fit: keep, strip, hand cookies to AirPlay, or keep for a refusal")
    func fit() {
        #expect(HeaderPolicy.fit(item(), need: .all, support: .all).item.headers == headers)
        #expect(HeaderPolicy.fit(item(), need: .notNeeded, support: .nothing).item.headers == nil)
        let airplay = HeaderPolicy.fit(item(), need: .cookiesOnly, support: .cookies)
        #expect(airplay.item.headers == nil)
        #expect(airplay.cookieHandOff == "s=1")
        #expect(HeaderPolicy.fit(item(), need: .all, support: .cookies).item.headers == headers)
        #expect(HeaderPolicy.fit(item(), need: .cookiesOnly, support: .nothing).item.headers == headers)
    }

    @Test("a stream that keeps its headers is refused on Cast, with the reason")
    func refusal() {
        let cast = CompatibilityCheck.check(HeaderPolicy.fit(item(), need: .all, support: .nothing).item,
                                            against: Capabilities(kinds: [.video], formats: [.hls], containers: [], queue: true, seek: true, volume: true, requestHeaders: false))
        #expect(cast.reason == .requestHeaders)
        #expect(HeaderPolicy.explanation(need: .all, endpointProtocol: .cast) != nil)
        #expect(HeaderPolicy.explanation(need: .all, endpointProtocol: .airplay) != nil)
        #expect(HeaderPolicy.explanation(need: .cookiesOnly, endpointProtocol: .airplay) == nil)
        #expect(HeaderPolicy.explanation(need: .all, endpointProtocol: .crp) == nil)
    }

    @Test("support by protocol")
    func support() {
        let crp = Capabilities(kinds: [.video], formats: [.hls], containers: [], queue: true, seek: true, volume: true, requestHeaders: true)
        #expect(HeaderSupport.of(.crp, capabilities: crp) == .all)
        #expect(HeaderSupport.of(.airplay, capabilities: nil) == .cookies)
        #expect(HeaderSupport.of(.cast, capabilities: nil) == .nothing)
        #expect(HeaderSupport.of(.dlna, capabilities: nil) == .nothing)
    }
}

@Suite("Manifest inspector details")
struct ManifestInspectorTests {
    @Test("variants best first, relative to the master, with renditions")
    func variants() {
        let text = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="English",URI="audio/en.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360
        low/index.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=5600000,RESOLUTION=1920x1080,CODECS="avc1.640028,mp4a.40.2"
        high/index.m3u8
        """
        let r = ManifestInspector.inspect(text, url: URL(string: "https://c.example/s/master.m3u8")!)
        #expect(r.kind == .hlsMaster)
        #expect(r.variants.map(\.absoluteString) == ["https://c.example/s/high/index.m3u8", "https://c.example/s/low/index.m3u8"])
        #expect(r.renditions.map(\.absoluteString) == ["https://c.example/s/audio/en.m3u8"])
        #expect(r.maxHeight == 1080)
    }

    @Test("live media playlist and dynamic MPD")
    func live() {
        let hls = ManifestInspector.inspect("#EXTM3U\n#EXTINF:6,\na.ts\n", url: URL(string: "https://c.example/l.m3u8")!)
        #expect(hls.kind == .hlsMedia)
        #expect(hls.isLive == true)
        let mpd = ManifestInspector.inspect(#"<?xml version="1.0"?><MPD type="dynamic"><Period/></MPD>"#, url: URL(string: "https://c.example/l.mpd")!)
        #expect(mpd.kind == .dash)
        #expect(mpd.isLive == true)
    }

    @Test("quoted attribute values keep their commas")
    func attributes() {
        let a = ManifestInspector.hlsAttributes(#"METHOD=SAMPLE-AES,URI="skd://x,y",KEYFORMAT="com.apple.streamingkeydelivery""#)
        #expect(a["URI"] == "skd://x,y")
        #expect(a["KEYFORMAT"] == "com.apple.streamingkeydelivery")
    }
}

@Suite("Header policy, end to end")
struct HeaderPrepareTests {
    @Test("no probe when the receiver sends headers; a probe otherwise")
    func prepare() async {
        let item = MediaItem(id: "i", url: "https://cdn.example/v/a.mp4", kind: .video, format: .progressive, container: .mp4,
                             title: "T", headers: ["Referer": "https://news.example/"])
        let t = FakeTransport { _ in (206, "", [:]) }
        let crp = await HeaderPolicy.prepare(item, support: .all, transport: t)
        #expect(crp.item.headers == ["Referer": "https://news.example/"])
        #expect(t.requests.isEmpty)
        let cast = await HeaderPolicy.prepare(item, support: .nothing, transport: t)
        #expect(cast.item.headers == nil)
        #expect(cast.need == .notNeeded)
        #expect(t.requests.count == 1)
        #expect(t.requests.first?.value(forHTTPHeaderField: "Referer") == nil)
    }
}
