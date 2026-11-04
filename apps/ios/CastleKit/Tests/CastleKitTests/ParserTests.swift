import Foundation
import Testing
@testable import CastleKit

@Suite("SSDP")
struct SsdpTests {
    @Test("multicast M-SEARCH has MX and the group host")
    func multicast() {
        let text = String(decoding: SSDP.mSearch(searchTarget: SSDP.SearchTarget.crp), as: UTF8.self)
        #expect(text.hasPrefix("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\n"))
        #expect(text.contains("MAN: \"ssdp:discover\"\r\n"))
        #expect(text.contains("MX: 2\r\n"))
        #expect(text.contains("ST: urn:castle-cast:service:receiver:1\r\n"))
        #expect(text.hasSuffix("\r\n\r\n"))
    }

    @Test("unicast M-SEARCH targets the host and omits MX")
    func unicast() {
        let text = String(decoding: SSDP.mSearch(searchTarget: SSDP.SearchTarget.rokuEcp, unicastHost: "192.168.1.40"), as: UTF8.self)
        #expect(text.contains("HOST: 192.168.1.40:1900\r\n"))
        #expect(!text.contains("MX:"))
    }

    @Test("parses a CRP receiver's response (crp-v1.md #2)")
    func crpResponse() throws {
        let raw = "HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\nST: urn:castle-cast:service:receiver:1\r\nUSN: uuid:rk-YJ00AB123456::urn:castle-cast:service:receiver:1\r\nLOCATION: http://192.168.1.40:47630/crp/v1/info\r\nSERVER: Roku/14.5 UPnP/1.1 Castle/0.1.0\r\nX-CRP-NAME: Living Room\r\n\r\n"
        let m = try #require(SSDP.parse(raw))
        #expect(m.kind == .response)
        #expect(m.isCrp)
        #expect(m.uuid == "rk-YJ00AB123456")
        #expect(m.location?.port == 47630)
        #expect(m.crpName == "Living Room")
        #expect(m.maxAge == 1800)
    }

    @Test("parses a Roku ECP response with lower-case headers")
    func rokuResponse() throws {
        let raw = "HTTP/1.1 200 OK\r\nCache-Control: max-age=3600\r\nSt: roku:ecp\r\nUsn: uuid:roku:ecp:YJ00AB123456\r\nExt: \r\nServer: Roku/14.5.4 UPnP/1.0 Roku/14.5.4\r\nLOCATION: http://192.168.1.40:8060/\r\ndevice-group.roku.com: 1D2E3F\r\n\r\n"
        let m = try #require(SSDP.parse(raw))
        #expect(m.isRokuEcp)
        #expect(m.rokuSerial == "YJ00AB123456")
        #expect(m.location?.absoluteString == "http://192.168.1.40:8060/")
    }

    @Test("parses NOTIFY alive and byebye")
    func notify() throws {
        let alive = "NOTIFY * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nCACHE-CONTROL: max-age=1800\r\nLOCATION: http://192.168.1.50:49152/description.xml\r\nNT: urn:schemas-upnp-org:device:MediaRenderer:1\r\nNTS: ssdp:alive\r\nUSN: uuid:5f9ec1b3-ed59-1900-4530-00a0deadbeef::urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n"
        let m = try #require(SSDP.parse(alive))
        #expect(m.kind == .alive)
        #expect(m.isMediaRenderer)
        #expect(m.uuid == "5f9ec1b3-ed59-1900-4530-00a0deadbeef")
        let bye = alive.replacingOccurrences(of: "ssdp:alive", with: "ssdp:byebye")
        #expect(SSDP.parse(bye)?.kind == .byebye)
    }

    @Test("ignores non-200 responses and junk")
    func junk() {
        #expect(SSDP.parse("HTTP/1.1 404 Not Found\r\n\r\n") == nil)
        #expect(SSDP.parse("hello") == nil)
        #expect(SSDP.parse("") == nil)
    }
}

@Suite("Roku ECP")
struct RokuEcpTests {
    static let deviceInfo = """
    <?xml version="1.0" encoding="UTF-8" ?>
    <device-info>
        <udn>29380000-0800-1025-80a4-d83134a2c7f2</udn>
        <serial-number>YJ00AB123456</serial-number>
        <device-id>S0A3ABCD1234</device-id>
        <vendor-name>Roku</vendor-name>
        <model-number>4802X</model-number>
        <model-name>Roku Ultra</model-name>
        <friendly-device-name>Living Room Roku Ultra</friendly-device-name>
        <user-device-name>Living Room</user-device-name>
        <is-tv>false</is-tv>
        <supports-airplay>true</supports-airplay>
        <software-version>14.5.4</software-version>
        <ecp-setting-mode>limited</ecp-setting-mode>
    </device-info>
    """

    @Test("parses device-info")
    func parse() throws {
        let info = try #require(RokuDeviceInfo.parse(Data(Self.deviceInfo.utf8)))
        #expect(info.serialNumber == "YJ00AB123456")
        #expect(info.name == "Living Room")
        #expect(info.modelNumber == "4802X")
        #expect(!info.isTV)
        #expect(info.supportsAirPlay)
        #expect(info.reportsLimitedMode)
    }

    @Test("falls back to the friendly name")
    func friendlyName() throws {
        let xml = "<device-info><serial-number>X1</serial-number><friendly-device-name>Bedroom TV</friendly-device-name><is-tv>true</is-tv></device-info>"
        let info = try #require(RokuDeviceInfo.parse(Data(xml.utf8)))
        #expect(info.name == "Bedroom TV")
        #expect(info.isTV)
    }

    @Test("classifies launch answers, including Limited mode")
    func launch() {
        #expect(RokuEcpLauncher.outcome(httpStatus: 200, body: Data()) == .launched)
        #expect(RokuEcpLauncher.outcome(httpStatus: 204, body: Data()) == .launched)
        #expect(RokuEcpLauncher.outcome(httpStatus: 403, body: Data("ECP command not allowed in Limited mode.".utf8)) == .limitedMode)
        #expect(RokuEcpLauncher.outcome(httpStatus: 403, body: Data()) == .limitedMode)
        #expect(RokuEcpLauncher.outcome(httpStatus: 404, body: Data()) == .notInstalled)
        #expect(RokuEcpLauncher.outcome(httpStatus: 503, body: Data()) == .refused(httpStatus: 503))
    }

    @Test("builds the documented launch URL")
    func launchURL() {
        let url = RokuEcpLauncher(channelId: "dev").launchURL(host: "192.168.1.40")
        #expect(url?.absoluteString == "http://192.168.1.40:8060/launch/dev?contentId=castle.receiver&mediaType=shortFormVideo")
    }
}

@Suite("DLNA")
struct DlnaTests {
    static let location = URL(string: "http://192.168.1.50:49152/description.xml")!
    static let description = """
    <?xml version="1.0"?>
    <root xmlns="urn:schemas-upnp-org:device-1-0" xmlns:dlna="urn:schemas-dlna-org:device-1-0">
      <specVersion><major>1</major><minor>0</minor></specVersion>
      <device>
        <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
        <friendlyName>[TV] Samsung Q60</friendlyName>
        <manufacturer>Samsung Electronics</manufacturer>
        <modelName>QE55Q60</modelName>
        <modelNumber>AllShare1.0</modelNumber>
        <UDN>uuid:5f9ec1b3-ed59-1900-4530-00a0deadbeef</UDN>
        <serviceList>
          <service>
            <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
            <serviceId>urn:upnp-org:serviceId:RenderingControl</serviceId>
            <controlURL>/upnp/control/RenderingControl1</controlURL>
            <eventSubURL>/upnp/event/RenderingControl1</eventSubURL>
            <SCPDURL>/RenderingControl_1.xml</SCPDURL>
          </service>
          <service>
            <serviceType>urn:schemas-upnp-org:service:ConnectionManager:1</serviceType>
            <serviceId>urn:upnp-org:serviceId:ConnectionManager</serviceId>
            <controlURL>upnp/control/ConnectionManager1</controlURL>
            <eventSubURL>/upnp/event/ConnectionManager1</eventSubURL>
            <SCPDURL>/ConnectionManager_1.xml</SCPDURL>
          </service>
          <service>
            <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
            <serviceId>urn:upnp-org:serviceId:AVTransport</serviceId>
            <controlURL>/upnp/control/AVTransport1</controlURL>
            <eventSubURL>/upnp/event/AVTransport1</eventSubURL>
            <SCPDURL>/AVTransport_1.xml</SCPDURL>
          </service>
        </serviceList>
      </device>
    </root>
    """

    @Test("parses a renderer description and resolves control URLs")
    func describe() throws {
        let d = try #require(DlnaDevice.parse(Data(Self.description.utf8), location: Self.location))
        #expect(d.udn == "5f9ec1b3-ed59-1900-4530-00a0deadbeef")
        #expect(d.friendlyName == "[TV] Samsung Q60")
        #expect(d.isMediaRenderer)
        #expect(d.avTransport?.controlURL.absoluteString == "http://192.168.1.50:49152/upnp/control/AVTransport1")
        #expect(d.connectionManager?.controlURL.absoluteString == "http://192.168.1.50:49152/upnp/control/ConnectionManager1")
        #expect(d.renderingControl != nil)
    }

    @Test("builds a SetAVTransportURI envelope with escaped DIDL-Lite")
    func setURI() throws {
        let d = try #require(DlnaDevice.parse(Data(Self.description.utf8), location: Self.location))
        let item = MediaItem(id: "a1", url: "http://192.168.1.20:47631/m/abc/clip.mp4", kind: .video, format: .progressive,
                             container: .mp4, title: "Beach & Sun", durationMs: 65_000)
        let req = Dlna.setAVTransportURI(try #require(d.avTransport), item: item, quirks: DlnaQuirks())
        #expect(req.soapAction == "urn:schemas-upnp-org:service:AVTransport:1#SetAVTransportURI")
        #expect(req.body.contains("<CurrentURI>http://192.168.1.20:47631/m/abc/clip.mp4</CurrentURI>"))
        #expect(req.body.contains("&lt;dc:title&gt;Beach &amp;amp; Sun&lt;/dc:title&gt;"))
        #expect(req.urlRequest.value(forHTTPHeaderField: "SOAPACTION") == "\"urn:schemas-upnp-org:service:AVTransport:1#SetAVTransportURI\"")
        // The envelope parses as XML and the metadata argument decodes to DIDL-Lite.
        let root = try #require(XmlNode.parse(req.body))
        let meta = try #require(root.first("CurrentURIMetaData")?.text)
        let didl = try #require(XmlNode.parse(meta))
        #expect(didl.name == "DIDL-Lite")
        #expect(didl.first("title")?.text == "Beach & Sun")
        #expect(didl.first("res")?.attributes["protocolInfo"]?.hasPrefix("http-get:*:video/mp4:") == true)
        #expect(didl.first("res")?.attributes["duration"] == "0:01:05.000")
    }

    @Test("parses GetPositionInfo and GetTransportInfo responses")
    func responses() throws {
        let pos = """
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>
        <u:GetPositionInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1"><Track>1</Track><TrackDuration>0:22:05</TrackDuration>
        <TrackMetaData>NOT_IMPLEMENTED</TrackMetaData><TrackURI>http://x/clip.mp4</TrackURI><RelTime>0:01:01.500</RelTime><AbsTime>NOT_IMPLEMENTED</AbsTime>
        <RelCount>2147483647</RelCount><AbsCount>2147483647</AbsCount></u:GetPositionInfoResponse></s:Body></s:Envelope>
        """
        guard case let .success(out) = Dlna.parseResponse(Data(pos.utf8), httpStatus: 200) else { Issue.record("fault"); return }
        #expect(Dlna.parseTime(out["RelTime"]) == 61_500)
        #expect(Dlna.parseTime(out["TrackDuration"]) == 1_325_000)
        #expect(Dlna.parseTime(out["AbsTime"]) == nil)

        let info = """
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><u:GetTransportInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">
        <CurrentTransportState>PAUSED_PLAYBACK</CurrentTransportState><CurrentTransportStatus>OK</CurrentTransportStatus><CurrentSpeed>1</CurrentSpeed>
        </u:GetTransportInfoResponse></s:Body></s:Envelope>
        """
        guard case let .success(t) = Dlna.parseResponse(Data(info.utf8), httpStatus: 200) else { Issue.record("fault"); return }
        #expect(Dlna.state(transportState: t["CurrentTransportState"], hasMedia: true) == .paused)
        #expect(Dlna.state(transportState: "STOPPED", hasMedia: false) == .idle)
    }

    @Test("parses a UPnP fault")
    func fault() {
        let xml = """
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body><s:Fault><faultcode>s:Client</faultcode><faultstring>UPnPError</faultstring>
        <detail><UPnPError xmlns="urn:schemas-upnp-org:control-1-0"><errorCode>714</errorCode><errorDescription>Illegal MIME-type</errorDescription></UPnPError></detail>
        </s:Fault></s:Body></s:Envelope>
        """
        guard case let .failure(f) = Dlna.parseResponse(Data(xml.utf8), httpStatus: 500) else { Issue.record("expected fault"); return }
        #expect(f.code == 714)
        #expect(f.description == "Illegal MIME-type")
    }

    @Test("reads capabilities from a GetProtocolInfo sink list")
    func sink() {
        let sink = "http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_BL_L3L_SD_AAC,http-get:*:audio/mpeg:*,http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG,http-get:*:video/x-matroska:*,rtsp-rtp-udp:*:video/h264:*"
        let caps = Dlna.capabilities(fromSink: sink, quirks: DlnaQuirks())
        #expect(caps.kinds == [.video, .audio, .image])
        #expect(Set(caps.containers) == [.mp4, .mp3, .jpeg, .mkv])
        #expect(caps.formats == [.progressive])
        #expect(!caps.queue)
    }

    @Test("formats seek targets")
    func times() {
        #expect(Dlna.formatTime(61_500) == "0:01:01")
        #expect(Dlna.formatTime(3_725_000) == "1:02:05")
        #expect(Dlna.parseTime("1:02:05") == 3_725_000)
        #expect(Dlna.parseTime("") == nil)
    }
}

@Suite("URL resolver")
struct UrlResolverTests {
    @Test("direct files need no fetch; direct manifests are read for DRM only")
    func direct() async throws {
        let t = FakeTransport { req in
            guard req.url?.pathExtension == "m3u8" else { Issue.record("should not fetch \(req.url?.absoluteString ?? "")"); return (500, "", [:]) }
            return (200, "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1280x720\n720.m3u8\n", [:])
        }
        let r = UrlResolver(transport: t)
        let hls = try await r.resolve(URL(string: "https://media.example.org/talk/master.m3u8")!)
        #expect(hls.classification.format == .hls)
        #expect(hls.height == 720)
        let mp4 = try await r.resolve(URL(string: "http://example.org/v/Clip%20One.mp4?x=1")!)
        #expect(mp4.classification.container == .mp4)
        #expect(mp4.title == "Clip One")
        let item = mp4.mediaItem(id: "w1")
        #expect(item.origin == .web)
        #expect(item.headers == nil)
        #expect((try? item.validate()) != nil)
        #expect(t.requests.allSatisfy { $0.httpMethod == "GET" && $0.url?.pathExtension == "m3u8" })
    }

    @Test("content type decides when the path does not")
    func contentType() async throws {
        let t = FakeTransport { req in
            (200, req.httpMethod == "GET" ? "#EXTM3U\n#EXTINF:6,\na.ts\n#EXT-X-ENDLIST\n" : "", ["Content-Type": "application/x-mpegURL; charset=utf-8"])
        }
        let m = try await UrlResolver(transport: t).resolve(URL(string: "https://cdn.example.org/play?id=9")!)
        #expect(m.classification.format == .hls)
        #expect(m.isLive == false)
    }

    @Test("a page with og:video and an inline config offers both, og:video first")
    func openGraph() async throws {
        let html = """
        <html><head><title>Ignored &amp; title</title>
        <meta property="og:title" content="Beach, July">
        <meta content="https://cdn.example.org/beach.mp4" property="og:video:secure_url" />
        <meta property='og:image' content='/poster.jpg'>
        </head><body><script>window.player = {src: "https://cdn.example.org/hidden.mp4"}</script></body></html>
        """
        let t = FakeTransport { req in (200, req.httpMethod == "HEAD" ? "" : html, ["Content-Type": "text/html; charset=utf-8"]) }
        let result = try await UrlResolver(transport: t).resolveLink(URL(string: "https://example.org/watch/1")!)
        guard case let .media(found) = result else { Issue.record("\(result)"); return }
        #expect(found.map(\.url.lastPathComponent) == ["beach.mp4", "hidden.mp4"])
        #expect(found[0].title == "Beach, July")
        #expect(found[0].artworkUrl?.absoluteString == "https://example.org/poster.jpg")
        #expect(found[0].headers == ["Referer": "https://example.org/watch/1"])
    }

    @Test("a <video> tag is read; a page with nothing playable needs Find video")
    func videoTagAndNothing() async throws {
        let withTag = "<html><head><title>Clip</title></head><body><video src=\"/a.mp4\"></video></body></html>"
        let t1 = FakeTransport { _ in (200, withTag, ["Content-Type": "text/html"]) }
        let m = try await UrlResolver(transport: t1).resolve(URL(string: "https://example.org/p")!)
        #expect(m.url.absoluteString == "https://example.org/a.mp4")
        #expect(m.title == "Clip")

        let nothing = "<html><body><div id=player></div><script src=/bundle.js></script></body></html>"
        let t2 = FakeTransport { _ in (200, nothing, ["Content-Type": "text/html"]) }
        let page = URL(string: "https://example.org/p")!
        #expect(try await UrlResolver(transport: t2).resolveLink(page) == .needsBrowser(page))
        await #expect(throws: UrlResolutionError.noPlayableMedia) {
            _ = try await UrlResolver(transport: t2).resolve(page)
        }
    }

    @Test("og:video pointing at an embed page is not media")
    func embed() async {
        let html = #"<meta property="og:video" content="https://player.example.org/embed/abc">"#
        let t = FakeTransport { _ in (200, html, ["Content-Type": "text/html"]) }
        await #expect(throws: UrlResolutionError.noPlayableMedia) {
            _ = try await UrlResolver(transport: t).resolve(URL(string: "https://example.org/p")!)
        }
    }

    @Test("sign-in walls are reported, not bypassed")
    func signIn() async {
        let t = FakeTransport { _ in (403, "", [:]) }
        await #expect(throws: UrlResolutionError.signInRequired) {
            _ = try await UrlResolver(transport: t).resolve(URL(string: "https://example.org/private")!)
        }
    }

    @Test("short links to a protected platform are named before any fetch")
    func shortLinkToProtected() async throws {
        let t = FakeTransport { _ in (200, "", ["Content-Type": "text/html"]) }
        let result = try await UrlResolver(transport: t).resolveLink(URL(string: "https://youtu.be/AbC")!)
        #expect(result == .protectedSite(ProtectedSite(name: "YouTube", openURL: URL(string: "https://youtu.be/AbC")!)))
        #expect(t.requests.isEmpty)
    }
}
