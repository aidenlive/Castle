package com.aidenlive.castle.data

import android.app.Application
import android.content.Intent
import android.net.Uri
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.aidenlive.castle.data.intent.IncomingRequest
import com.aidenlive.castle.data.intent.IncomingRequests
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config

@RunWith(AndroidJUnit4::class)
@Config(sdk = [35], application = Application::class)
class IncomingRequestsTest {
    @Test
    fun qrPairLinkIsParsed() {
        val i = Intent(Intent.ACTION_VIEW, Uri.parse("castle://pair?r=rk-1&h=192.168.1.40&p=47630&c=7K3M9QX2TA&n=Living%20Room"))
        val r = IncomingRequests.parse(i) as IncomingRequest.Pair
        assertEquals("Living Room", r.link.name)
        assertEquals(47630, r.link.port)
    }

    @Test
    fun badPairLinkIsUnusable() {
        val r = IncomingRequests.parse(Intent(Intent.ACTION_VIEW, Uri.parse("castle://pair?r=x")))
        assertEquals(IncomingRequest.Unusable(IncomingRequest.Unusable.Reason.BAD_PAIR_LINK), r)
    }

    @Test
    fun sharedTextYieldsTheFirstUrl() {
        val i = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "Look: https://example.org/v.mp4 nice")
        assertEquals(IncomingRequest.ShareLink("https://example.org/v.mp4"), IncomingRequests.parse(i))
    }

    @Test
    fun sharedTextWithoutUrlIsUnusable() {
        val i = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "no link")
        assertTrue(IncomingRequests.parse(i) is IncomingRequest.Unusable)
    }

    @Test
    fun sharedFilesAreCollected() {
        val a = Uri.parse("content://media/external/video/media/1")
        val b = Uri.parse("content://media/external/images/media/2")
        val one = Intent(Intent.ACTION_SEND).setType("video/mp4").putExtra(Intent.EXTRA_STREAM, a)
        assertEquals(IncomingRequest.ShareFiles(listOf(a)), IncomingRequests.parse(one))
        val many = Intent(Intent.ACTION_SEND_MULTIPLE).setType("*/*").putParcelableArrayListExtra(Intent.EXTRA_STREAM, arrayListOf(a, b))
        assertEquals(IncomingRequest.ShareFiles(listOf(a, b)), IncomingRequests.parse(many))
    }

    @Test
    fun launcherIntentIsIgnored() {
        assertNull(IncomingRequests.parse(Intent(Intent.ACTION_MAIN)))
        assertNull(IncomingRequests.parse(null))
    }
}
