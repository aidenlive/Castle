package com.aidenlive.castle.data.media

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.receiver.Protocol
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** ADR 0011: who gets a Find video stream's headers. */
class HeaderPlanTest {
    private val caps = Capabilities(
        kinds = listOf(Kind.VIDEO), formats = listOf(Format.HLS, Format.PROGRESSIVE), containers = listOf(Container.MP4),
        queue = true, seek = true, volume = true, requestHeaders = false,
    )
    private val headers = mapOf("Referer" to "https://www.site.example/watch")
    private val mp4 = MediaItem("w-1", "https://cdn.example/a.mp4", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, title = "A", headers = headers)
    private val hls = MediaItem("w-2", "https://cdn.example/a.m3u8", Kind.VIDEO, Format.HLS, title = "B", headers = headers)

    @Test
    fun crpReceiversSendTheHeaders() = runTest {
        val plan = HeaderPlan.decide(Protocol.CRP, caps.copy(requestHeaders = true), hls) { error("no probe needed") }
        assertEquals(HeaderPlan.Send(hls, caps.copy(requestHeaders = true)), plan)
    }

    @Test
    fun streamsThatPlayWithoutHeadersGoWithout() = runTest {
        val plan = HeaderPlan.decide(Protocol.CAST, caps, hls) { false }
        assertEquals(HeaderPlan.Send(hls.copy(headers = emptyMap()), caps), plan)
    }

    @Test
    fun castCannotAndDlnaRelaysOnlyFiles() = runTest {
        assertEquals(HeaderPlan.CastCannot, HeaderPlan.decide(Protocol.CAST, caps, hls) { true })
        assertEquals(HeaderPlan.TvCannot, HeaderPlan.decide(Protocol.DLNA, caps, hls) { true })
        val dlna = HeaderPlan.decide(Protocol.DLNA, caps, mp4) { true }
        assertTrue(dlna is HeaderPlan.Send && dlna.item.headers == headers && dlna.caps.requestHeaders == true)
    }
}
