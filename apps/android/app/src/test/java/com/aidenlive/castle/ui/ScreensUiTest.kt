package com.aidenlive.castle.ui

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.aidenlive.castle.R
import com.aidenlive.castle.core.crp.PlaybackState
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.ReceiverKind
import com.aidenlive.castle.data.settings.Look
import com.aidenlive.castle.core.links.LinkLibrary
import com.aidenlive.castle.ui.common.UiText
import com.aidenlive.castle.ui.findvideo.FindVideoScreen
import com.aidenlive.castle.ui.findvideo.FindVideoUi
import com.aidenlive.castle.ui.home.HomeScreen
import com.aidenlive.castle.ui.home.HomeUiState
import com.aidenlive.castle.ui.home.ReceiverRowUi
import com.aidenlive.castle.ui.home.RowState
import com.aidenlive.castle.ui.nowplaying.NowPlayingScreen
import com.aidenlive.castle.ui.nowplaying.NowPlayingUi
import com.aidenlive.castle.ui.pairing.PairUi
import com.aidenlive.castle.ui.pairing.PairingContent
import com.aidenlive.castle.ui.picker.LinkActions
import com.aidenlive.castle.ui.picker.PickerContent
import com.aidenlive.castle.ui.picker.PickerUi
import com.aidenlive.castle.ui.settings.AppearanceSection
import com.aidenlive.castle.ui.theme.CastleTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** Compose UI tests for the main journeys' states (architecture.md, Testing strategy), in every look (ADR 0013). */
@RunWith(AndroidJUnit4::class)
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h891dp")
class ScreensUiTest {
    @get:Rule
    val compose = createComposeRule()

    private fun str(id: Int, vararg args: Any) = RuntimeEnvironment.getApplication().getString(id, *args)

    private val roku = ReceiverRowUi("roku:1", "Living Room", ReceiverKind.ROKU, RowState.PAIRED, Protocol.CRP)
    private val tv = ReceiverRowUi("upnp:2", "Bedroom TV", ReceiverKind.TV, RowState.NEEDS_PAIRING, Protocol.DLNA)

    private fun home(state: HomeUiState, look: Look = Look.CINEMA, onRow: (ReceiverRowUi) -> Unit = {}, onAdd: () -> Unit = {}) = compose.setContent {
        CastleTheme(look = look) {
            HomeScreen(
                state = state, pending = null, onRefresh = {}, onRow = onRow, onAddByAddress = onAdd, onSettings = {},
                onOpenNowPlaying = {}, onClearPending = {}, onAllowLan = {}, onOpenAppSettings = {}, onOpenWifi = {},
            )
        }
    }

    @Test
    fun cinemaShowsTheHeroAndNearbyTvsAndTapsReachTheRow() {
        val tapped = mutableListOf<String>()
        home(HomeUiState(ready = listOf(roku), nearby = listOf(tv)), onRow = { tapped += it.id })
        compose.onNodeWithText(str(R.string.home_section_nearby).uppercase()).assertExists()
        compose.onNodeWithContentDescription(str(R.string.receiver_row_description, "Bedroom TV", str(R.string.kind_tv), str(R.string.state_needs_pairing))).assertExists()
        val description = str(R.string.receiver_row_description, "Living Room", str(R.string.kind_roku), str(R.string.state_paired))
        compose.onNodeWithContentDescription(description).performClick()
        assertEquals(listOf("roku:1"), tapped)
    }

    private fun selectThenCast(look: Look) {
        val tapped = mutableListOf<String>()
        home(HomeUiState(ready = listOf(roku), nearby = listOf(tv)), look = look, onRow = { tapped += it.id })
        val bedroom = str(R.string.receiver_row_description, "Bedroom TV", str(R.string.kind_tv), str(R.string.state_needs_pairing))
        compose.onNodeWithContentDescription(bedroom).performClick().assertIsSelected()
        // Choosing only selects; the main button acts on the selection ("Pair" for this TV).
        assertEquals(emptyList<String>(), tapped)
        compose.onNodeWithText(str(R.string.action_pair)).performClick()
        assertEquals(listOf("upnp:2"), tapped)
    }

    @Test
    fun signalSelectsATvOnTheRingsThenCastsToIt() = selectThenCast(Look.SIGNAL)

    @Test
    fun gallerySelectsARowThenCastsToIt() = selectThenCast(Look.GALLERY)

    @Test
    fun emptyStateNamesCausesAndOffersAddByAddress() {
        var added = 0
        home(
            HomeUiState(showEmpty = true, emptyCauses = listOf(R.string.cause_wifi, R.string.cause_permission, R.string.cause_isolation, R.string.cause_off)),
            onAdd = { added++ },
        )
        compose.onNodeWithText(str(R.string.empty_title)).assertIsDisplayed()
        compose.onNodeWithText(str(R.string.cause_wifi)).assertIsDisplayed()
        compose.onNodeWithText(str(R.string.cause_permission)).assertExists()
        compose.onNodeWithText(str(R.string.home_add_by_address)).performClick()
        assertEquals(1, added)
    }

    @Test
    fun offlineAndPermissionStatesExplainThemselves() {
        home(HomeUiState(offline = true, lan = com.aidenlive.castle.data.permission.LocalNetworkAccess.State.NEEDS_REQUEST))
        compose.onNodeWithText(str(R.string.offline_title)).assertIsDisplayed()
        compose.onNodeWithText(str(R.string.lan_title)).assertExists()
        compose.onNodeWithText(str(R.string.lan_allow)).assertExists()
    }

    @Test
    fun nowPlayingHasLabelledTransportInEveryLook() {
        var look by mutableStateOf(Look.CINEMA)
        var paused = 0
        compose.setContent {
            CastleTheme(look = look) {
                NowPlayingScreen(
                    state = NowPlayingUi(
                        active = true, receiverId = "roku:1", receiverName = "Living Room", title = "Beach, July",
                        state = PlaybackState.PLAYING, positionMs = 504_000, durationMs = 1_325_000, canSeek = true, protocol = Protocol.CRP,
                    ),
                    onBack = {}, onPlayPause = { paused++ }, onBack10 = {}, onForward30 = {}, onSeek = {}, onPrevious = {}, onNext = {},
                    onStop = {}, onQueue = {}, onSubtitles = {}, onVolume = {}, onAdd = {}, onDismissError = {},
                )
            }
        }
        for ((i, l) in Look.entries.withIndex()) {
            look = l
            compose.waitForIdle()
            compose.onNodeWithText("Beach, July").assertExists()
            compose.onNodeWithContentDescription(str(R.string.np_position)).assertExists()
            compose.onNodeWithContentDescription(str(R.string.np_pause)).performClick()
            assertEquals(i + 1, paused)
        }
    }

    @Test
    fun colourSwatchesAreNamedAndSelectable() {
        var primary by mutableStateOf("pink")
        compose.setContent {
            CastleTheme {
                AppearanceSection(look = Look.CINEMA, primary = primary, onLook = {}, onPrimary = { primary = it })
            }
        }
        compose.onNodeWithContentDescription(str(R.string.color_pink)).assertIsSelected()
        compose.onNodeWithContentDescription(str(R.string.color_teal)).performClick()
        assertEquals("teal", primary)
        compose.onNodeWithContentDescription(str(R.string.color_teal)).assertIsSelected()
    }

    @Test
    fun pinEntryReportsDigitsAndShowsMismatch() {
        val typed = mutableListOf<String>()
        compose.setContent {
            CastleTheme(dark = true) {
                PairingContent(
                    state = PairUi.EnterPin("Living Room", pin = "04", error = UiText.res(R.string.pair_error_mismatch), shake = 1),
                    onPin = { typed += it }, onNewPin = {}, onRetry = {}, onCancel = {},
                )
            }
        }
        compose.onNodeWithText(str(R.string.pair_title, "Living Room")).assertIsDisplayed()
        compose.onNodeWithText(str(R.string.pair_error_mismatch)).assertIsDisplayed()
        compose.onNodeWithContentDescription(str(R.string.pair_pin_field)).performTextInput("2")
        assertEquals("042", typed.last())
    }

    @Test
    fun expiredPinOffersANewOne() {
        var newPin = 0
        compose.setContent {
            CastleTheme {
                PairingContent(PairUi.Expired("Den", UiText.res(R.string.pair_error_expired)), {}, { newPin++ }, {}, {})
            }
        }
        compose.onNodeWithText(str(R.string.pair_new_pin)).performClick()
        assertEquals(1, newPin)
    }

    @Test
    fun linkSectionListsFavouritesThenRecentsAndTapsOpenThem() {
        val now = System.currentTimeMillis()
        val library = LinkLibrary()
            .visit("https://news.example/live", "Evening news", now - 3 * 60 * 60 * 1000)
            .visit("https://www.fest.example/stage", null, now - 2 * 60 * 60 * 1000)
            .visit("https://www.fest.example/stage", null, now - 2 * 60 * 60 * 1000)
            .favorite("https://news.example/live", null, now)
        var look by mutableStateOf(Look.CINEMA)
        val opened = mutableListOf<String>()
        compose.setContent {
            CastleTheme(look = look) {
                PickerContent(
                    state = PickerUi.Choose("Living Room"), library = library, linkActions = LinkActions(onOpen = { opened += it }),
                    onPhotos = {}, onFiles = {}, onLink = {}, onPlayRest = {}, onReplace = {}, onBack = {}, onCancel = {},
                )
            }
        }
        val visits = RuntimeEnvironment.getApplication().resources.getQuantityString(R.plurals.links_visits, 2, 2)
        for (l in Look.entries) {
            look = l
            opened.clear()
            compose.waitForIdle()
            compose.onNodeWithText(str(R.string.links_favorites).uppercase()).assertExists()
            compose.onNodeWithText(str(R.string.links_recent).uppercase()).assertExists()
            compose.onNodeWithContentDescription("Evening news, news.example").performClick()
            compose.onNodeWithContentDescription("fest.example, fest.example, ${str(R.string.links_time_hours, 2)}, $visits").performClick()
            assertEquals(listOf("https://news.example/live", "https://www.fest.example/stage"), opened)
        }
    }

    @Test
    fun linkSectionHasAnEmptyState() {
        compose.setContent {
            CastleTheme {
                PickerContent(
                    state = PickerUi.Choose("Living Room"),
                    onPhotos = {}, onFiles = {}, onLink = {}, onPlayRest = {}, onReplace = {}, onBack = {}, onCancel = {},
                )
            }
        }
        // The Link tile opens the field and the lists.
        compose.onNodeWithContentDescription(str(R.string.picker_link)).performClick()
        compose.onNodeWithText(str(R.string.links_empty)).assertIsDisplayed()
    }

    @Test
    fun findVideoStarSavesAndSaysSo() {
        var saved by mutableStateOf(false)
        compose.setContent {
            CastleTheme {
                FindVideoScreen(
                    state = FindVideoUi("Living Room", "https://a.example/page", pageTitle = "Page"),
                    onClose = {}, onCast = {}, onReplace = {}, onKeep = {}, onDismissMessage = {},
                    saved = saved, onToggleSaved = { saved = !saved },
                    page = {},
                )
            }
        }
        compose.onNodeWithContentDescription(str(R.string.links_save_cd)).performClick()
        assertEquals(true, saved)
        compose.onNodeWithContentDescription(str(R.string.links_unsave_cd)).assertExists()
    }
}
