package com.aidenlive.castle.ui

import android.app.Application
import android.content.Intent
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.aidenlive.castle.R
import com.aidenlive.castle.data.intent.IncomingRequests
import com.aidenlive.castle.data.network.NetworkMonitor
import com.aidenlive.castle.data.serve.LocalMediaHost
import com.aidenlive.castle.data.session.CastSession
import com.aidenlive.castle.data.settings.SettingsRepository
import com.aidenlive.castle.ui.common.UiText
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config

@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(AndroidJUnit4::class)
@Config(sdk = [35], application = Application::class)
class AppViewModelTest {
    private val dispatcher = UnconfinedTestDispatcher()
    private lateinit var incoming: IncomingRequests
    private lateinit var vm: AppViewModel

    @Before
    fun setUp() {
        Dispatchers.setMain(dispatcher)
        val app = ApplicationProvider.getApplicationContext<Application>()
        val scope = TestScope(dispatcher)
        val network = NetworkMonitor(app, scope)
        val session = CastSession(app, scope, emptyMap(), LocalMediaHost(app, network), SettingsRepository(app))
        incoming = IncomingRequests()
        vm = AppViewModel(incoming, session)
    }

    @After
    fun tearDown() = Dispatchers.resetMain()

    @Test
    fun qrLinkOpensThePairingSheet() {
        incoming.offer(Intent(Intent.ACTION_VIEW, Uri.parse("castle://pair?r=rk-1&h=10.0.0.2&p=47630&c=7K3M9QX2TA")))
        val sheet = vm.nav.value.sheet as Sheet.Pair
        assertEquals("rk-1", sheet.link?.receiverId)
        assertNull("request is consumed", incoming.pending.value)
    }

    @Test
    fun sharedLinkWaitsForATv() {
        incoming.offer(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "https://example.org/a.m3u8"))
        assertEquals(PendingShare.Link("https://example.org/a.m3u8"), vm.nav.value.pending)
        assertEquals(Screen.HOME, vm.nav.value.screen)
        vm.clearPending()
        assertNull(vm.nav.value.pending)
    }

    @Test
    fun unusableShareShowsAMessage() {
        incoming.offer(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "hello"))
        assertEquals(UiText.res(R.string.home_share_unusable_link), vm.nav.value.message)
        vm.messageShown()
        assertNull(vm.nav.value.message)
    }

    @Test
    fun backClosesSheetsThenScreens() {
        vm.open(Screen.SETTINGS)
        vm.show(Sheet.AddAddress)
        assertTrue(vm.back())
        assertNull(vm.nav.value.sheet)
        assertEquals(Screen.SETTINGS, vm.nav.value.screen)
        assertTrue(vm.back())
        assertEquals(Screen.HOME, vm.nav.value.screen)
        assertFalse("home lets the system handle back", vm.back())
    }

    @Test
    fun castStartedShowsNowPlayingAndDropsTheShare() {
        incoming.offer(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "https://example.org/a.mp4"))
        vm.show(Sheet.Picker("roku:x"))
        vm.onCastStarted()
        assertEquals(listOf(Screen.HOME, Screen.NOW_PLAYING), vm.nav.value.stack)
        assertNull(vm.nav.value.pending)
        assertNull(vm.nav.value.sheet)
    }
}
