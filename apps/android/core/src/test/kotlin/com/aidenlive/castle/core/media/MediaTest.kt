package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.TextTrack
import com.aidenlive.castle.core.crp.TextTrackFormat
import com.aidenlive.castle.core.discovery.SubnetSweep
import org.junit.Test
import java.net.InetAddress
import java.net.Inet4Address
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

class CompatibilityCheckTest {
    private val roku = Capabilities(
        kinds = listOf(Kind.VIDEO, Kind.AUDIO, Kind.IMAGE), formats = listOf(Format.HLS, Format.DASH, Format.PROGRESSIVE),
        containers = listOf(Container.MP4, Container.MOV, Container.MKV, Container.TS, Container.MP3, Container.JPEG, Container.PNG),
        videoCodecs = listOf("h264", "hevc"), audioCodecs = listOf("aac", "ac3", "mp3"), textTrackFormats = listOf(TextTrackFormat.WEBVTT),
        maxVideoHeight = 1080, queue = true, seek = true, volume = false, requestHeaders = false,
    )
    private val mp4 = MediaItem("a", "http://h/a.mp4", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, title = "A")

    @Test
    fun compatibleItemPasses() {
        assertEquals(Compatibility.Compatible, CompatibilityCheck.check(mp4, roku, MediaProbe("h264", "aac", 1080)))
    }

    @Test
    fun namesTheContainer() {
        val r = CompatibilityCheck.check(mp4.copy(container = Container.WEBM), roku)
        assertIs<Compatibility.Incompatible>(r)
        assertEquals("This TV can't play WEBM files.", r.primary.message)
    }

    @Test
    fun namesHevc10Bit() {
        val r = CompatibilityCheck.check(mp4, roku.copy(videoCodecs = listOf("h264")), MediaProbe("hevc", "aac", 1080, videoBitDepth = 10))
        assertIs<Compatibility.Incompatible>(r)
        assertEquals("This TV can't play HEVC 10-bit.", r.primary.message)
    }

    @Test
    fun resolutionKindFormatHeadersAndDrm() {
        assertEquals(Incompatibility.Reason.RESOLUTION, (CompatibilityCheck.check(mp4, roku, MediaProbe(videoHeight = 2160)) as Compatibility.Incompatible).primary.reason)
        val noPhotos = roku.copy(kinds = listOf(Kind.VIDEO))
        assertEquals("This TV can't show photos.", (CompatibilityCheck.check(mp4.copy(kind = Kind.IMAGE, container = Container.JPEG), noPhotos) as Compatibility.Incompatible).primary.message)
        val hls = MediaItem("h", "https://h/x.m3u8", Kind.VIDEO, Format.HLS, title = "H", headers = mapOf("Referer" to "https://h/"))
        val r = CompatibilityCheck.check(hls, roku.copy(formats = listOf(Format.PROGRESSIVE))) as Compatibility.Incompatible
        assertEquals(listOf(Incompatibility.Reason.FORMAT, Incompatibility.Reason.HEADERS), r.reasons.map { it.reason })
        assertEquals(Incompatibility.Reason.DRM, (CompatibilityCheck.check(mp4, roku, MediaProbe(drmProtected = true)) as Compatibility.Incompatible).primary.reason)
    }

    @Test
    fun unsupportedSubtitlesOnlyWarn() {
        val withSrt = mp4.copy(textTracks = listOf(TextTrack("en", "http://h/en.srt", "en", "English", TextTrackFormat.SRT)))
        val r = CompatibilityCheck.check(withSrt, roku)
        assertIs<Compatibility.Warn>(r)
        assertEquals(Incompatibility.Reason.SUBTITLES, r.notes.single().reason)
    }

    @Test
    fun unknownCodecListsDoNotBlock() {
        assertEquals(Compatibility.Compatible, CompatibilityCheck.check(mp4, roku.copy(videoCodecs = null), MediaProbe("av1")))
    }
}

class UrlResolverTest {
    @Test
    fun extractsUrlsFromSharedText() {
        assertEquals("https://example.org/v/clip.mp4", UrlResolver.extractUrl("Watch this: https://example.org/v/clip.mp4."))
        assertEquals("http://h.example/a?b=1", UrlResolver.extractUrl("(http://h.example/a?b=1)"))
        assertNull(UrlResolver.extractUrl("no links here"))
        assertNull(UrlResolver.extractUrl("ftp://x/y"))
    }

    @Test
    fun classifiesByExtension() {
        val hls = UrlResolver.fromUrl("https://media.example.org/talk/master.m3u8?token=abc") as Resolution.Playable
        assertEquals(Format.HLS, hls.draft.format)
        val dash = UrlResolver.fromUrl("https://media.example.org/a/manifest.mpd") as Resolution.Playable
        assertEquals(Format.DASH, dash.draft.format)
        val mp4 = UrlResolver.fromUrl("https://media.example.org/a/clip.MP4") as Resolution.Playable
        assertEquals(Container.MP4, mp4.draft.container)
        assertEquals("clip.MP4", mp4.draft.title)
        val m4a = UrlResolver.fromUrl("https://h.example/song.m4a") as Resolution.Playable
        assertEquals(Kind.AUDIO, m4a.draft.kind)
        assertIs<Resolution.NeedsFetch>(UrlResolver.fromUrl("https://www.example.com/watch?v=123"))
        assertIs<Resolution.NotPlayable>(UrlResolver.fromUrl("javascript:alert(1)"))
        assertIs<Resolution.NotPlayable>(UrlResolver.fromUrl("file:///sdcard/a.mp4"))
    }

    @Test
    fun classifiesByContentType() {
        val r = UrlResolver.fromResponse("https://cdn.example/stream", "application/vnd.apple.mpegurl; charset=utf-8", "#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1\nlow.m3u8") as Resolution.Playable
        assertEquals(Format.HLS, r.draft.format)
        val v = UrlResolver.fromResponse("https://cdn.example/get?id=9", "video/mp4", null) as Resolution.Playable
        assertEquals(Container.MP4, v.draft.container)
        assertEquals("video/mp4", v.draft.mimeType)
        assertIs<Resolution.NotPlayable>(UrlResolver.fromResponse("https://cdn.example/doc", "application/pdf", null))
        val oct = UrlResolver.fromResponse("https://cdn.example/a.mkv", "application/octet-stream", null) as Resolution.Playable
        assertEquals(Container.MKV, oct.draft.container)
    }

    @Test
    fun readsOgVideo() {
        val html = """<!doctype html><html><head>
            <meta property="og:title" content="Sunset &amp; Waves">
            <meta property="og:image" content="/poster.jpg">
            <meta property="og:video" content="https://player.example/embed/1">
            <meta property="og:video:type" content="text/html">
            <meta content="https://cdn.example/v/sunset.mp4" property="og:video:url" />
            <meta property="og:video:secure_url" content='https://cdn.example/v/sunset.mp4?s=1'>
            <meta property="og:video:type" content="video/mp4">
            <script>window.location='https://evil.example/'</script>
            </head></html>"""
        val r = UrlResolver.fromHtml("https://www.example.org/watch/1", html) as Resolution.Found
        val d = r.finds.single()
        assertEquals("https://cdn.example/v/sunset.mp4?s=1", d.url)
        assertEquals("Sunset & Waves", d.title)
        assertEquals("https://www.example.org/poster.jpg", d.artworkUrl)
        assertEquals(Container.MP4, d.container)
    }

    @Test
    fun pageWithoutMediaOffersFindVideo() {
        val r = UrlResolver.fromResponse("https://www.example.org/", "text/html; charset=utf-8", "<html><head><title>Hi</title></head></html>") as Resolution.NeedsBrowser
        assertEquals("https://www.example.org/", r.pageUrl)
        assertEquals(UrlResolver.NEEDS_BROWSER_MESSAGE, r.message)
    }

    @Test
    fun protectedStreamsAreRefused() {
        val fairplay = "#EXTM3U\n#EXT-X-SESSION-KEY:METHOD=SAMPLE-AES,URI=\"skd://k\",KEYFORMAT=\"com.apple.streamingkeydelivery\"\n"
        assertEquals(Resolution.Reason.PROTECTED, (UrlResolver.fromResponse("https://h/a.m3u8", "application/x-mpegURL", fairplay) as Resolution.NotPlayable).reason)
        val aes128 = "#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI=\"https://h/key\"\n#EXTINF:6,\nseg1.ts\n"
        assertIs<Resolution.Playable>(UrlResolver.fromResponse("https://h/a.m3u8", "application/x-mpegURL", aes128))
        val dash = "<MPD><Period><AdaptationSet><ContentProtection schemeIdUri=\"urn:uuid:edef8ba9-79d6-4ace-a3c8-27dcd51d21ed\"/></AdaptationSet></Period></MPD>"
        assertTrue(ManifestInspector.dashIsProtected(dash))
    }

    @Test
    fun mimeTypesForItems() {
        assertEquals("video/mp4", MimeTypes.forItem(MediaItem("a", "http://h/a", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, title = "a")))
        assertEquals("audio/mp4", MimeTypes.forItem(MediaItem("a", "http://h/a", Kind.AUDIO, Format.PROGRESSIVE, Container.MP4, title = "a")))
        assertEquals("application/x-mpegURL", MimeTypes.forItem(MediaItem("a", "http://h/a", Kind.VIDEO, Format.HLS, title = "a")))
        assertEquals("mp4", MimeTypes.extensionOf("/a/b.c/clip.MP4?x=1"))
        assertNull(MimeTypes.extensionOf("/a/b.c/clip"))
    }
}

class SubnetSweepTest {
    @Test
    fun coversThe24ExceptSelfOnBothPorts() {
        val self = InetAddress.getByName("192.168.1.20") as Inet4Address
        val t = SubnetSweep.targets(self)
        assertEquals(253 * 2, t.size)
        assertTrue(t.none { it.host == "192.168.1.20" })
        assertTrue(t.none { it.host.endsWith(".0") || it.host.endsWith(".255") })
        assertEquals(setOf(47630, 8060), t.map { it.port }.toSet())
        assertEquals(setOf("192.168.1.19", "192.168.1.21"), t.take(4).map { it.host }.toSet(), "nearest hosts first")
        assertEquals(16, SubnetSweep.batches(t).size)
        assertTrue(SubnetSweep.batches(t).all { it.size <= 32 })
    }

    @Test
    fun refusesPublicAndSpecialAddresses() {
        for (a in listOf("8.8.8.8", "127.0.0.1", "169.254.1.1", "224.0.0.1")) {
            assertTrue(SubnetSweep.targets(InetAddress.getByName(a) as Inet4Address).isEmpty(), a)
        }
        assertTrue(SubnetSweep.targets(InetAddress.getByName("10.1.2.3") as Inet4Address).isNotEmpty())
        assertTrue(SubnetSweep.targets(InetAddress.getByName("172.20.0.5") as Inet4Address).isNotEmpty())
    }
}
