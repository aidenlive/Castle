import Foundation
import Testing
@testable import CastleKit

// Every case in packages/contracts/fixtures/pages/cases.json (ADR 0011), the contract Android runs too.

extension Fixtures {
    static var pagesDirectory: URL { directory.appendingPathComponent("pages", isDirectory: true) }

    struct ExpectedFind: Sendable, Hashable, CustomStringConvertible {
        let url: String
        let format: String
        let container: String?
        let kind: String
        var description: String { "\(url) [\(format)/\(container ?? "-")/\(kind)]" }
    }

    enum PageExpectation: Sendable, Hashable {
        case media([ExpectedFind])
        case needsBrowser
        case protectedSite(String)
    }

    struct PageCase: Sendable, CustomStringConvertible {
        let name: String
        let file: String
        let url: String
        let expect: PageExpectation
        var description: String { name }

        var html: String {
            (try? String(contentsOf: Fixtures.pagesDirectory.appendingPathComponent(file), encoding: .utf8)) ?? ""
        }
    }

    struct ManifestCase: Sendable, CustomStringConvertible {
        let name: String
        let file: String
        let drm: Bool
        var description: String { name }
    }

    struct HostCase: Sendable, CustomStringConvertible {
        let url: String
        let site: String?
        var description: String { url }
    }

    static func pagesRoot() -> [String: Any] {
        (try? json("pages/cases.json") as? [String: Any]) ?? [:]
    }

    static func pageCases() -> [PageCase] {
        let pages = pagesRoot()["pages"] as? [[String: Any]] ?? []
        return pages.compactMap { p in
            guard let name = p["name"] as? String, let file = p["file"] as? String, let url = p["url"] as? String,
                  let expect = p["expect"] as? [String: Any] else { return nil }
            let expectation: PageExpectation
            if let media = expect["media"] as? [[String: Any]] {
                expectation = .media(media.compactMap { m in
                    guard let u = m["url"] as? String, let f = m["format"] as? String, let k = m["kind"] as? String else { return nil }
                    return ExpectedFind(url: u, format: f, container: m["container"] as? String, kind: k)
                })
            } else if let site = expect["protectedSite"] as? String {
                expectation = .protectedSite(site)
            } else if expect["needsBrowser"] as? Bool == true {
                expectation = .needsBrowser
            } else {
                return nil
            }
            return PageCase(name: name, file: file, url: url, expect: expectation)
        }
    }

    static func manifestCases() -> [ManifestCase] {
        let manifests = pagesRoot()["manifests"] as? [[String: Any]] ?? []
        return manifests.compactMap { m in
            guard let name = m["name"] as? String, let file = m["file"] as? String,
                  let drm = (m["expect"] as? [String: Any])?["drm"] as? Bool else { return nil }
            return ManifestCase(name: name, file: file, drm: drm)
        }
    }

    static func hostCases() -> [HostCase] {
        let hosts = pagesRoot()["protectedHosts"] as? [[String: Any]] ?? []
        return hosts.compactMap { h in
            guard let url = h["url"] as? String else { return nil }
            return HostCase(url: url, site: h["site"] as? String)
        }
    }

    static func manifestText(_ file: String) -> String {
        (try? String(contentsOf: pagesDirectory.appendingPathComponent(file), encoding: .utf8)) ?? ""
    }
}

extension PageFind {
    var asExpected: Fixtures.ExpectedFind {
        Fixtures.ExpectedFind(url: url.absoluteString, format: classification.format.rawValue,
                              container: classification.format == .progressive ? classification.container?.rawValue : nil,
                              kind: classification.kind.rawValue)
    }
}

extension ResolvedMedia {
    var asExpected: Fixtures.ExpectedFind {
        Fixtures.ExpectedFind(url: url.absoluteString, format: classification.format.rawValue,
                              container: classification.format == .progressive ? classification.container?.rawValue : nil,
                              kind: classification.kind.rawValue)
    }
}

@Suite("Page fixtures (ADR 0011)")
struct PageFixtureTests {
    @Test("the fixture files are present")
    func present() {
        #expect(Fixtures.pageCases().count >= 20)
        #expect(!Fixtures.manifestCases().isEmpty)
        #expect(!Fixtures.hostCases().isEmpty)
    }

    @Test("page reading finds exactly the expected media, in order", arguments: Fixtures.pageCases())
    func pageReading(_ c: Fixtures.PageCase) throws {
        let pageURL = try #require(URL(string: c.url))
        let html = c.html
        #expect(!html.isEmpty, "missing \(c.file)")
        switch c.expect {
        case let .media(expected):
            #expect(PageReader.read(html: html, pageURL: pageURL).finds.map(\.asExpected) == expected)
        case .needsBrowser:
            #expect(PageReader.read(html: html, pageURL: pageURL).finds.isEmpty)
        case let .protectedSite(name):
            #expect(ProtectedSites.match(pageURL)?.name == name)
        }
    }

    @Test("the resolver gives the same answer end to end", arguments: Fixtures.pageCases())
    func resolver(_ c: Fixtures.PageCase) async throws {
        let pageURL = try #require(URL(string: c.url))
        let html = c.html
        let t = FakeTransport { req in
            // The page itself; any manifest fetch for the DRM check finds nothing and the find stays.
            req.url == pageURL ? (200, req.httpMethod == "HEAD" ? "" : html, ["Content-Type": "text/html; charset=utf-8"]) : (404, "", [:])
        }
        let result = try await UrlResolver(transport: t).resolveLink(pageURL)
        switch c.expect {
        case let .media(expected):
            guard case let .media(found) = result else {
                Issue.record("expected media, got \(result)")
                return
            }
            #expect(found.map(\.asExpected) == expected)
            // Page finds carry the page as Referer (allowlisted header only).
            #expect(found.allSatisfy { $0.headers?["Referer"] == pageURL.absoluteString })
            #expect(found.allSatisfy { (try? $0.mediaItem(id: "w1").validate()) != nil })
        case .needsBrowser:
            #expect(result == .needsBrowser(pageURL))
        case let .protectedSite(name):
            guard case let .protectedSite(site) = result else {
                Issue.record("expected protected site, got \(result)")
                return
            }
            #expect(site.name == name)
            #expect(site.openURL == pageURL)
            #expect(t.requests.isEmpty, "a protected host is decided before any fetch")
        }
    }

    @Test("DRM in a manifest", arguments: Fixtures.manifestCases())
    func manifest(_ c: Fixtures.ManifestCase) throws {
        let text = Fixtures.manifestText(c.file)
        #expect(!text.isEmpty, "missing \(c.file)")
        let url = try #require(URL(string: "https://media.example/" + c.file))
        let report = ManifestInspector.inspect(text, url: url)
        #expect(report.kind != .unknown)
        #expect(report.isProtected == c.drm)
    }

    @Test("protected hosts", arguments: Fixtures.hostCases())
    func host(_ c: Fixtures.HostCase) throws {
        let url = try #require(URL(string: c.url))
        #expect(ProtectedSites.match(url)?.name == c.site)
    }

    @Test("a DRM page is refused once its manifest is read")
    func drmPage() async throws {
        let c = try #require(Fixtures.pageCases().first { $0.file == "drm-page.html" })
        let pageURL = try #require(URL(string: c.url))
        let html = c.html
        let master = Fixtures.manifestText("manifests/fairplay-master.m3u8")
        let t = FakeTransport { req in
            if req.url == pageURL { return (200, req.httpMethod == "HEAD" ? "" : html, ["Content-Type": "text/html"]) }
            if req.url?.pathExtension == "m3u8" { return (200, master, ["Content-Type": "application/vnd.apple.mpegurl"]) }
            return (404, "", [:])
        }
        #expect(try await UrlResolver(transport: t).resolveLink(pageURL) == .drmProtected)
        await #expect(throws: UrlResolutionError.drmProtected) {
            _ = try await UrlResolver(transport: t).resolve(pageURL)
        }
    }

    @Test("a clear master's rendition is read for DRM too")
    func deepCheck() async throws {
        let master = Fixtures.manifestText("manifests/clear-master.m3u8")
        let protectedMedia = Fixtures.manifestText("manifests/sample-aes-media.m3u8")
        let t = FakeTransport { req in
            req.url?.lastPathComponent == "master.m3u8" ? (200, master, [:]) : (200, protectedMedia, [:])
        }
        let url = try #require(URL(string: "https://cdn.example/show/master.m3u8"))
        #expect(try await UrlResolver(transport: t).resolveLink(url) == .drmProtected)
        #expect(t.requests.map { $0.url?.absoluteString } == ["https://cdn.example/show/master.m3u8", "https://cdn.example/show/1080/index.m3u8"])
    }

    @Test("receiver capabilities move supported finds ahead, keeping order")
    func capabilities() throws {
        let c = try #require(Fixtures.pageCases().first { $0.file == "videojs-data-setup.html" })
        let pageURL = try #require(URL(string: c.url))
        let dashOnly = Capabilities(kinds: [.video], formats: [.dash], containers: [], queue: false, seek: true, volume: false)
        let finds = PageReader.read(html: c.html, pageURL: pageURL, preferring: dashOnly).finds
        #expect(finds.map(\.classification.format) == [.dash, .hls])
    }

    @Test("rank orders by tier, then height, then page order")
    func ranking() throws {
        func find(_ path: String, _ format: MediaFormat, _ container: MediaContainer?, _ kind: MediaKind, height: Int?, at: Int) -> PageFind {
            let c = MediaClassification(kind: kind, format: format, container: container, mimeType: "x/y")
            return PageFind(url: URL(string: "https://e.example/" + path)!, classification: c, height: height, label: nil, source: .mediaElement, position: at)
        }
        let finds = [
            find("a.mp3", .progressive, .mp3, .audio, height: nil, at: 0),
            find("b.webm", .progressive, .webm, .video, height: 2160, at: 1),
            find("c.mp4", .progressive, .mp4, .video, height: nil, at: 2),
            find("d.mp4", .progressive, .mp4, .video, height: 480, at: 3),
            find("e.mpd", .dash, nil, .video, height: nil, at: 4),
            find("f.mov", .progressive, .mov, .video, height: 1080, at: 5),
            find("g.m3u8", .hls, nil, .video, height: nil, at: 6),
        ]
        #expect(PageReader.rank(finds).map(\.url.lastPathComponent) == ["g.m3u8", "e.mpd", "f.mov", "d.mp4", "c.mp4", "b.webm", "a.mp3"])
    }
}

@Suite("Page reader details")
struct PageReaderDetailTests {
    let page = URL(string: "https://www.site.example/watch/1")!

    @Test("JS string escapes are decoded")
    func jsEscapes() {
        #expect(PageReader.decodeJSString(#"https:\/\/a.example\/v.m3u8"#) == "https://a.example/v.m3u8")
        #expect(PageReader.decodeJSString(#"https://a.example/v.mp4?a=1&b=2"#) == "https://a.example/v.mp4?a=1&b=2")
        #expect(PageReader.decodeJSString(#"say \"hi\""#) == "say \"hi\"")
    }

    @Test("JSON inside a JS string with escaped quotes")
    func escapedQuotes() {
        let html = #"<script>var cfg = JSON.parse("{\"hlsUrl\":\"https:\/\/cdn.site.example\/x\/master.m3u8\"}");</script>"#
        #expect(PageReader.read(html: html, pageURL: page).finds.map(\.url.absoluteString) == ["https://cdn.site.example/x/master.m3u8"])
    }

    @Test("root-relative and protocol-relative config URLs")
    func relativeConfig() {
        let html = #"<script>p = {"file": "/media/a.mp4", "hls": "//cdn.site.example/b.m3u8"}</script>"#
        #expect(PageReader.read(html: html, pageURL: page).finds.map(\.url.absoluteString)
                == ["https://cdn.site.example/b.m3u8", "https://www.site.example/media/a.mp4"])
    }

    @Test("comments and non-media keys are ignored; poster and og:image become the picture")
    func ignored() {
        let html = """
        <meta property="og:image" content="/cover.jpg">
        <!-- <video src="/old.mp4"></video> -->
        <script>x = {"poster": "/p.mp4", "file": "/captions.vtt", "src": "/segment-1.ts"}</script>
        <video poster="/poster.jpg"><source src="/a.mp4"></video>
        """
        let reading = PageReader.read(html: html, pageURL: page)
        #expect(reading.finds.map(\.url.path) == ["/a.mp4"])
        #expect(reading.image?.absoluteString == "https://www.site.example/cover.jpg")
    }

    @Test("several og:video groups, each its own find")
    func ogGroups() {
        let html = """
        <meta property="og:video" content="https://v.site.example/one.mp4">
        <meta property="og:video:type" content="video/mp4">
        <meta property="og:video" content="https://v.site.example/embed/2">
        <meta property="og:video:type" content="text/html">
        <meta property="og:audio" content="https://v.site.example/three.mp3">
        """
        let finds = PageReader.read(html: html, pageURL: page).finds
        #expect(finds.map(\.url.lastPathComponent) == ["one.mp4", "three.mp3"])
        #expect(finds.last?.classification.kind == .audio)
    }

    @Test("height from attributes and file names")
    func heights() {
        #expect(PageReader.height(fromAttribute: "720p") == 720)
        #expect(PageReader.height(fromAttribute: "HD") == nil)
        #expect(PageReader.height(fromURL: URL(string: "https://e.example/a/lesson3_360p.mp4")!) == 360)
        #expect(PageReader.height(fromURL: URL(string: "https://e.example/1080/clip.mp4")!) == nil)
        #expect(PageReader.height(fromURL: URL(string: "https://e.example/a/042-episode.mp3")!) == nil)
    }

    @Test("HTML entities, named and numeric")
    func entities() {
        #expect(UrlResolver.decodeEntities("a&amp;b &quot;c&quot; &#x2F; &#47; &lt;&gt; &unknown; &") == "a&b \"c\" / / <> &unknown; &")
    }
}

@Suite("Lazy-loaded and audio sources")
struct LazySourceTests {
    let page = URL(string: "https://www.site.example/watch/1")!

    @Test("data-src on <video>, <audio> and <source> is read")
    func dataSrc() {
        let html = """
        <video data-src="/lazy/clip_720.mp4"></video>
        <audio controls><source data-src="/lazy/episode.mp3" type="audio/mpeg"></audio>
        <img data-src="/lazy/photo.jpg">
        """
        let finds = PageReader.read(html: html, pageURL: page).finds
        #expect(finds.map(\.url.path) == ["/lazy/clip_720.mp4", "/lazy/episode.mp3"])
        #expect(finds.last?.classification.kind == .audio)
    }

    @Test("og:audio is a find of kind audio")
    func ogAudio() {
        let html = #"<meta property="og:audio" content="https://a.site.example/ep.m4a"><meta property="og:audio:type" content="audio/mp4">"#
        let finds = PageReader.read(html: html, pageURL: page).finds
        #expect(finds.map(\.url.absoluteString) == ["https://a.site.example/ep.m4a"])
        #expect(finds.first?.classification.kind == .audio)
        #expect(finds.first?.classification.container == .mp4)
    }
}
