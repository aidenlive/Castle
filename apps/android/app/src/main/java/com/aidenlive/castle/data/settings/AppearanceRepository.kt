package com.aidenlive.castle.data.settings

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.aidenlive.castle.ui.theme.CastlePrimaryOptions
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

/** A complete presentation of the same screens (ADR 0013). Cinema is the default. */
enum class Look { CINEMA, SIGNAL, GALLERY }

/** The person's look and primary colour family (ADR 0012), as stored on this device. */
data class Appearance(val look: Look = Look.CINEMA, val primary: String = CastlePrimaryOptions.DEFAULT)

private val Context.appearanceStore: DataStore<Preferences> by preferencesDataStore(name = "appearance")

/**
 * Look and primary colour, persisted in their own DataStore file. [appearance] is null only
 * until the file has been read once (a few milliseconds at cold start), so the first frame
 * never flashes the wrong look.
 */
class AppearanceRepository(private val context: Context, private val scope: CoroutineScope) {
    private val store get() = context.appearanceStore

    val appearance: StateFlow<Appearance?> = store.data
        .map { p ->
            Appearance(
                look = p[LOOK]?.let { v -> Look.entries.firstOrNull { it.name == v } } ?: Look.CINEMA,
                primary = p[PRIMARY]?.takeIf { it in CastlePrimaryOptions.families } ?: CastlePrimaryOptions.DEFAULT,
            )
        }
        .stateIn(scope, SharingStarted.Eagerly, null)

    /** The stored appearance, or the default before it has loaded (for notifications and services). */
    val current: Appearance get() = appearance.value ?: Appearance()

    fun setLook(look: Look) {
        scope.launch { store.edit { it[LOOK] = look.name } }
    }

    fun setPrimary(family: String) {
        if (family !in CastlePrimaryOptions.families) return
        scope.launch { store.edit { it[PRIMARY] = family } }
    }

    private companion object {
        val LOOK = stringPreferencesKey("look")
        val PRIMARY = stringPreferencesKey("primary")
    }
}
