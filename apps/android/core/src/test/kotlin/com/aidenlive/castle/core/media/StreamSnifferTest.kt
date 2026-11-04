package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

class StreamSnifferTest {
    private fun stream(url: String, type: String? = null, headers: Map<String, String> = emptyMap()) =
        assertIs<StreamSniffer.Result.Stream>(StreamSniffer.classify(url, type, headers)).draft

    private fun ignored(url: String, type: String? = null, headers: Map<String, String> = emptyMap()) =
        assertIs<StreamSniffer.Result.Ignored>(StreamSniffer.classify(url, type, headers)).reason

    @Test
    fun classifiesManifestsAndFiles() {
        assertEquals(Format.HLS, stream("https://cdn.example.net/v/master.m3u8?token=a").format)
        assertEquals(Format.DASH, stream("https://cdn.example.net/v/stream.mpd").format)
        val mp4 = stream("https://cdn.example.net/v/clip_720p.mp4")
        assertEquals(Container.MP4, mp4.container)
        assertEquals(720, mp4.height)
        assertEquals(Kind.AUDIO, stream("https://cdn.example.net/pod/ep1.mp3").kind)
        assertEquals(Container.WEBM, stream("https://cdn.example.net/v/a.webm").container)
    }

    @Test
    fun contentTypeDecidesWhenTheNameDoesNot() {
        assertEquals(Format.HLS, stream("https://cdn.example.net/play?id=7", "application/vnd.apple.mpegurl").format)
        assertEquals(Container.MP4, stream("https://cdn.example.net/get/7", "video/mp4").container)
        assertEquals(StreamSniffer.Reason.NOT_MEDIA, ignored("https://cdn.example.net/get/7", "text/html"))
        assertEquals(StreamSniffer.Reason.SEGMENT, ignored("https://cdn.example.net/get/7", "video/MP2T"))
        assertEquals(Format.HLS, stream("https://media.example.net/v1/clip.ism/manifest(format=m3u8-aapl)").format)
        assertEquals(Format.DASH, stream("https://media.example.net/v1/clip.ism/manifest(format=mpd-time-csf)").format)
    }

    @Test
    fun segmentsAreNotStreams() {
        for (u in listOf(
            "https://cdn.example.net/v/720/seg00012.ts",
            "https://cdn.example.net/v/720/seg-1.m4s",
            "https://cdn.example.net/v/720/init.mp4",
            "https://cdn.example.net/v/720/video_init.mp4",
            "https://cdn.example.net/v/720/init-v1.mp4",
            "https://cdn.example.net/v/segments/12.mp4",
            "https://cdn.example.net/v/en.vtt",
        )) assertEquals(StreamSniffer.Reason.SEGMENT, ignored(u), u)
        // Names that only look a little like segments are still streams.
        stream("https://cdn.example.net/v/fragrance-ad-free.mp4")
        stream("https://cdn.example.net/v/1080.mp4")
    }

    @Test
    fun byteRangeChunksAreNotStreams() {
        assertEquals(StreamSniffer.Reason.BYTE_RANGE_CHUNK, ignored("https://rr1.cdn.example.net/videoplayback?id=1&range=0-50000&mime=video%2Fmp4"))
        assertEquals(StreamSniffer.Reason.BYTE_RANGE_CHUNK, ignored("https://cdn.example.net/v/clip.mp4?bytestart=1000&byteend=2000"))
        assertEquals(StreamSniffer.Reason.BYTE_RANGE_CHUNK, ignored("https://cdn.example.net/range/0-1000/clip.mp4"))
        assertEquals(StreamSniffer.Reason.BYTE_RANGE_CHUNK, ignored("https://cdn.example.net/v/video_1080.mp4", headers = mapOf("range" to "bytes=1000-1999")))
        // A media element's own request is open-ended: a stream.
        val open = assertIs<StreamSniffer.Result.Stream>(StreamSniffer.classify("https://cdn.example.net/v/clip.mp4", null, mapOf("Range" to "bytes=0-")))
        assertFalse(open.partial)
        val first = assertIs<StreamSniffer.Result.Stream>(StreamSniffer.classify("https://cdn.example.net/v/video_1080.mp4", null, mapOf("Range" to "bytes=0-999")))
        assertTrue(first.partial)
    }

    @Test
    fun adsAndTrackersAreIgnored() {
        for (u in listOf(
            "https://pubads.g.doubleclick.net/gampad/ads?iu=/1/video&output=vast",
            "https://gcdn.2mdn.net/videoplayback/id/abc/file.mp4",
            "https://imasdk.googleapis.com/js/sdkloader/ima3.js",
            "https://cdn.example.net/ads/preroll/spot30.mp4",
            "https://video.example.net/vast/creative.mp4",
            "https://cdn.example.net/vmap",
        )) assertEquals(StreamSniffer.Reason.AD_OR_TRACKER, ignored(u), u)
        stream("https://cdn.example.net/films/vast-landscapes.mp4")
        stream("https://cdn.example.net/shadows/clip.mp4")
    }

    @Test
    fun mediaElementSourcesWithoutATypeNeedAProbe() {
        assertIs<StreamSniffer.Result.NeedsType>(StreamSniffer.classify("https://cdn.example.net/stream/9f8e", fromMediaElement = true))
        assertEquals(StreamSniffer.Reason.NOT_MEDIA, ignored("https://cdn.example.net/stream/9f8e"))
        assertEquals(StreamSniffer.Reason.NOT_HTTP, ignored("blob:https://www.example.net/5b1c9e2a"))
        assertEquals(Kind.AUDIO, (StreamSniffer.classify("https://cdn.example.net/live.m3u8", audioElement = true) as StreamSniffer.Result.Stream).draft.kind)
    }
}

class SniffedStreamsTest {
    private fun d(url: String) = (StreamSniffer.classify(url) as StreamSniffer.Result.Stream).draft

    private val master = """
        #EXTM3U
        #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",URI="audio/en/index.m3u8"
        #EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,AUDIO="aud"
        1080/index.m3u8
        #EXT-X-STREAM-INF:BANDWIDTH=900000,RESOLUTION=640x360,AUDIO="aud"
        https://cdn.example.net/v/360/index.m3u8
    """.trimIndent()

    @Test
    fun mastersHideTheirVariants() {
        val s = SniffedStreams()
        assertTrue(s.add(d("https://cdn.example.net/v/master.m3u8")))
        s.add(d("https://cdn.example.net/v/1080/index.m3u8"))
        assertEquals(2, s.shown().size)
        s.onManifest("https://cdn.example.net/v/master.m3u8", master)
        s.add(d("https://cdn.example.net/v/360/index.m3u8"))
        s.add(d("https://cdn.example.net/v/audio/en/index.m3u8"))
        assertEquals(listOf("https://cdn.example.net/v/master.m3u8"), s.shown().map { it.url })
    }

    @Test
    fun mediaPlaylistsHideOnceAMasterIsKnown() {
        val s = SniffedStreams()
        s.add(d("https://other.example.net/x/chunklist.m3u8"))
        s.onManifest("https://other.example.net/x/chunklist.m3u8", "#EXTM3U\n#EXTINF:6,\na.ts\n")
        assertEquals(1, s.shown().size, "a media playlist on its own is offered")
        s.add(d("https://cdn.example.net/v/master.m3u8"))
        s.onManifest("https://cdn.example.net/v/master.m3u8", master)
        assertEquals(listOf("https://cdn.example.net/v/master.m3u8"), s.shown().map { it.url })
    }

    @Test
    fun drmManifestsAndChildrenAreNotOffered() {
        val s = SniffedStreams()
        s.add(d("https://cdn.example.net/v/master.m3u8"))
        s.onManifest("https://cdn.example.net/v/master.m3u8", "#EXTM3U\n#EXT-X-SESSION-KEY:METHOD=SAMPLE-AES,URI=\"skd://k\",KEYFORMAT=\"com.apple.streamingkeydelivery\"\n" + master.removePrefix("#EXTM3U\n"))
        s.add(d("https://cdn.example.net/v/1080/index.m3u8"))
        assertTrue(s.pageUsesDrm)
        assertTrue(s.isDrm("https://cdn.example.net/v/master.m3u8"))
        assertTrue(s.shown().isEmpty())
    }

    @Test
    fun dedupesAndRanksAndKeepsHeaders() {
        val s = SniffedStreams()
        s.add(d("https://cdn.example.net/v/clip_360.mp4"))
        s.add(d("https://cdn.example.net/v/clip_1080.mp4#t=3"))
        assertFalse(s.add(d("https://cdn.example.net/v/clip_1080.mp4")))
        s.add(d("https://cdn.example.net/v/stream.mpd"))
        assertTrue(s.add(d("https://cdn.example.net/v/clip_360.mp4").copy(headers = mapOf("Referer" to "https://www.example.net/"))))
        assertEquals(
            listOf("https://cdn.example.net/v/stream.mpd", "https://cdn.example.net/v/clip_1080.mp4", "https://cdn.example.net/v/clip_360.mp4"),
            s.shown().map { it.url },
        )
        assertEquals("https://www.example.net/", s.find("https://cdn.example.net/v/clip_360.mp4")?.headers?.get("Referer"))
    }

    @Test
    fun partialFilesHideOnceAManifestIsSeen() {
        val s = SniffedStreams()
        s.add(d("https://cdn.example.net/v/video_1080.mp4"), partial = true)
        assertEquals(1, s.shown().size)
        s.add(d("https://cdn.example.net/v/stream.mpd"))
        assertEquals(listOf(Format.DASH), s.shown().map { it.format })
    }

    @Test
    fun pageSignals() {
        val s = SniffedStreams()
        s.markMse()
        s.markDrm()
        assertTrue(s.pageUsesMse && s.pageUsesDrm)
        s.clear()
        assertFalse(s.pageUsesMse || s.pageUsesDrm)
    }
}

class StreamHeadersTest {
    @Test
    fun keepsOnlyTheAllowlist() {
        val h = StreamHeaders.allowed(
            mapOf("referer" to "https://a.example/", "X-Token" to "secret", "Authorization" to "Bearer x", "cookie" to "a=1", "User-Agent" to "UA\r\nX: y"),
        )
        assertEquals(mapOf("Referer" to "https://a.example/", "Cookie" to "a=1"), h)
    }

    @Test
    fun capturesFromRequestPageBrowserAndCookies() {
        val h = StreamHeaders.capture(
            streamUrl = "https://cdn.example.net/v/master.m3u8",
            format = Format.HLS,
            request = mapOf("Accept" to "*/*"),
            pageUrl = "https://www.news.example/story#video",
            userAgent = "Mozilla/5.0 (Linux; Android 15) Castle",
            cookies = "sess=abc; cf=1",
        )
        assertEquals(listOf("Referer", "Origin", "User-Agent", "Cookie"), h.keys.toList())
        assertEquals("https://www.news.example/story", h["Referer"])
        assertEquals("https://www.news.example", h["Origin"])
        assertEquals("sess=abc; cf=1", h["Cookie"])
    }

    @Test
    fun requestValuesWinAndOriginIsNotInventedForSameOriginOrFiles() {
        val same = StreamHeaders.capture("https://www.news.example/v/a.m3u8", Format.HLS, mapOf("Referer" to "https://www.news.example/x"), "https://www.news.example/story", null, null)
        assertEquals(mapOf("Referer" to "https://www.news.example/x"), same)
        val file = StreamHeaders.capture("https://cdn.example.net/a.mp4", Format.PROGRESSIVE, emptyMap(), "https://www.news.example/story", null, "")
        assertNull(file["Origin"])
        assertNull(file["Cookie"])
        assertEquals("https://www.news.example:8443", StreamHeaders.originOf("https://www.news.example:8443/a"))
    }

    @Test
    fun headersReachTheMediaItem() {
        val draft = MediaDraft("https://cdn.example.net/a.mp4", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, null, "A", headers = mapOf("Referer" to "https://p.example/", "X-Other" to "1"))
        val item = draft.toMediaItem("w-1").validate()
        assertEquals(mapOf("Referer" to "https://p.example/"), item.headers)
    }

    @Test
    fun needsHeadersOnlyWhenRefusedWithoutAndAcceptedWith() {
        assertTrue(StreamHeaders.needsHeaders(403, 206))
        assertFalse(StreamHeaders.needsHeaders(206, 206))
        assertFalse(StreamHeaders.needsHeaders(403, 403))
        assertFalse(StreamHeaders.needsHeaders(null, null))
    }
}

class MediaRankingTest {
    private val cast = Capabilities(
        kinds = listOf(Kind.VIDEO, Kind.AUDIO), formats = listOf(Format.HLS, Format.PROGRESSIVE),
        containers = listOf(Container.MP4, Container.MP3), queue = true, seek = true, volume = true,
    )

    @Test
    fun prefersWhatTheReceiverPlays() {
        val dash = MediaDraft("https://h.example/a.mpd", Kind.VIDEO, Format.DASH, null, null, "a")
        val webm = MediaDraft("https://h.example/a.webm", Kind.VIDEO, Format.PROGRESSIVE, Container.WEBM, null, "a")
        val mp4 = MediaDraft("https://h.example/a.mp4", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, null, "a")
        assertEquals(listOf(mp4, dash, webm), MediaRanking.preferSupported(listOf(dash, mp4, webm), cast))
        assertEquals(listOf(dash, mp4, webm), MediaRanking.preferSupported(listOf(dash, mp4, webm), null))
    }

    @Test
    fun heights() {
        assertEquals(720, MediaRanking.heightFromLabel("720p"))
        assertNull(MediaRanking.heightFromLabel("HD"))
        assertEquals(1080, MediaRanking.heightFromUrl("https://h.example/v/lake-1080.mp4?v=3"))
        assertNull(MediaRanking.heightFromUrl("https://h.example/1080/clip.mp4"))
        assertNull(MediaRanking.heightFromUrl("https://h.example/v/042-long-way-round.mp3"))
    }
}

class PageReaderTest {
    @Test
    fun ignoresMarkupInsideCommentsAndScriptStrings() {
        val html = """<!-- <video src="https://h.example/old.mp4"></video> -->
            <script>document.write('<video src="https://h.example/written.mp4"></video>')</script>"""
        assertTrue(PageReader.read("https://h.example/", html).isEmpty())
    }

    @Test
    fun lazySrcAndProtocolRelative() {
        val html = """<video data-src="//cdn.h.example/lazy.mp4"></video>"""
        assertEquals(listOf("https://cdn.h.example/lazy.mp4"), PageReader.read("https://h.example/p", html).map { it.url })
    }

    @Test
    fun malformedJsonLdFallsBackToKeys() {
        val html = """<script type="application/ld+json">{"@type":"VideoObject","contentUrl":"https://h.example/a.mp4",}</script>"""
        assertEquals(listOf("https://h.example/a.mp4"), PageReader.read("https://h.example/", html).map { it.url })
    }

    @Test
    fun unescapesJsStrings() {
        assertEquals("https://a/b?c=1&d=2", InlineScanner.unescape("https:\\/\\/a\\u002Fb?c=1\\x26d=2"))
    }
}
