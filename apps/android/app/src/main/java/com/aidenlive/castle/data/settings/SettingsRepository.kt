package com.aidenlive.castle.data.settings

import android.content.Context
import android.os.Build
import android.provider.Settings
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.aidenlive.castle.core.crp.Platform
import com.aidenlive.castle.core.crp.SenderIdentity
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import java.security.SecureRandom

private val Context.settingsStore: DataStore<Preferences> by preferencesDataStore(name = "settings")

data class UserSettings(
    val senderName: String,
    val photoSeconds: Int,
)

/** Plain preferences. Secrets are not stored here (see PairingStore). */
class SettingsRepository(private val context: Context) {
    private val store get() = context.settingsStore

    val settings: Flow<UserSettings> = store.data.map { p ->
        UserSettings(
            senderName = p[SENDER_NAME] ?: defaultDeviceName(),
            photoSeconds = p[PHOTO_SECONDS] ?: DEFAULT_PHOTO_SECONDS,
        )
    }

    /** Stable sender id for CRP (`and-` + 10 random base-36 characters), created on first use. */
    suspend fun senderIdentity(): SenderIdentity {
        var id = store.data.first()[SENDER_ID]
        if (id == null) {
            val rnd = SecureRandom()
            val alphabet = "0123456789abcdefghijklmnopqrstuvwxyz"
            val generated = "and-" + (1..10).map { alphabet[rnd.nextInt(alphabet.length)] }.joinToString("")
            store.edit { if (it[SENDER_ID] == null) it[SENDER_ID] = generated }
            id = store.data.first()[SENDER_ID] ?: generated
        }
        val name = settings.first().senderName
        return SenderIdentity(id, SenderIdentity.safeName(name), Platform.ANDROID)
    }

    suspend fun setSenderName(name: String) {
        store.edit { it[SENDER_NAME] = SenderIdentity.safeName(name) }
    }

    suspend fun setPhotoSeconds(seconds: Int) {
        store.edit { it[PHOTO_SECONDS] = seconds.coerceIn(2, 600) }
    }

    /** The TV last chosen to cast to: Cinema's hero card when nothing is playing (ADR 0013). */
    val lastReceiverId: Flow<String?> = store.data.map { it[LAST_RECEIVER] }

    suspend fun setLastReceiverId(id: String) {
        store.edit { it[LAST_RECEIVER] = id }
    }

    suspend fun localNetworkRequested(): Boolean = store.data.first()[LAN_REQUESTED] ?: false

    suspend fun markLocalNetworkRequested() {
        store.edit { it[LAN_REQUESTED] = true }
    }

    private fun defaultDeviceName(): String =
        Settings.Global.getString(context.contentResolver, Settings.Global.DEVICE_NAME)?.takeIf { it.isNotBlank() }
            ?: Build.MODEL?.takeIf { it.isNotBlank() }
            ?: "Android phone"

    companion object {
        const val DEFAULT_PHOTO_SECONDS = 6
        val PHOTO_CHOICES = listOf(4, 6, 10, 20)
        private val SENDER_ID = stringPreferencesKey("sender_id")
        private val SENDER_NAME = stringPreferencesKey("sender_name")
        private val PHOTO_SECONDS = intPreferencesKey("photo_seconds")
        private val LAN_REQUESTED = booleanPreferencesKey("local_network_requested")
        private val LAST_RECEIVER = stringPreferencesKey("last_receiver_id")
    }
}
