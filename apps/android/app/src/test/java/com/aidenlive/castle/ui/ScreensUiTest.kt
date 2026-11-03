package com.aidenlive.castle.ui

import android.app.Application
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.aidenlive.castle.R
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.ReceiverKind
import com.aidenlive.castle.ui.common.UiText
import com.aidenlive.castle.ui.home.HomeScreen
import com.aidenlive.castle.ui.home.HomeUiState
import com.aidenlive.castle.ui.home.ReceiverRowUi
import com.aidenlive.castle.ui.home.RowState
import com.aidenlive.castle.ui.pairing.PairUi
import com.aidenlive.castle.ui.pairing.PairingContent
import com.aidenlive.castle.ui.theme.CastleTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config

/** Compose UI tests for the main journeys' states (architecture.md, Testing strategy). */
@RunWith(AndroidJUnit4::class)
@Config(sdk = [35], application = Application::class)
class ScreensUiTest {
    @get:Rule
    val compose = createComposeRule()

    private fun str(id: Int, vararg args: Any) = RuntimeEnvironment.getApplication().getString(id, *args)

    private fun home(state: HomeUiState, onRow: (ReceiverRowUi) -> Unit = {}, onAdd: () -> Unit = {}) = compose.setContent {
        CastleTheme(dark = false) {
            HomeScreen(
                state = state, pending = null, onRefresh = {}, onRow = onRow, onAddByAddress = onAdd, onSettings = {},
                onOpenNowPlaying = {}, onClearPending = {}, onAllowLan = {}, onOpenAppSettings = {}, onOpenWifi = {},
            )
        }
    }

    @Test
    fun receiversAreGroupedAndTappable() {
        val tapped = mutableListOf<String>()
        val roku = ReceiverRowUi("roku:1", "Living Room", ReceiverKind.ROKU, RowState.PAIRED, Protocol.CRP)
        val tv = ReceiverRowUi("upnp:2", "Bedroom TV", ReceiverKind.TV, RowState.NEEDS_PAIRING, Protocol.DLNA)
        home(HomeUiState(ready = listOf(roku), nearby = listOf(tv)), onRow = { tapped += it.id })
        compose.onNodeWithText(str(R.string.home_section_ready).uppercase()).assertIsDisplayed()
        compose.onNodeWithText(str(R.string.home_section_nearby).uppercase()).assertIsDisplayed()
        val description = str(R.string.receiver_row_description, "Living Room", str(R.string.kind_roku), str(R.string.state_paired))
        compose.onNodeWithContentDescription(description).performClick()
        assertEquals(listOf("roku:1"), tapped)
    }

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
}
