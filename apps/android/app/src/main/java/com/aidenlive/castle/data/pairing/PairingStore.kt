package com.aidenlive.castle.data.pairing

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.aidenlive.castle.core.crp.CrpCredentials
import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonNumber
import com.aidenlive.castle.core.json.JsonObject
import com.aidenlive.castle.core.json.JsonString
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.withContext
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** A receiver this phone holds a CRP secret for. The secret itself never leaves [PairingStore]. */
data class PairedReceiver(
    val receiverId: String,
    val name: String,
    val host: String,
    val port: Int,
    val pairedAtMs: Long,
)

/** Pairing module (architecture.md): secret storage. */
interface PairingStore {
    val paired: Flow<List<PairedReceiver>>
    suspend fun save(receiver: PairedReceiver, credentials: CrpCredentials, secret: String)
    suspend fun credentials(receiverId: String): CrpCredentials?
    suspend fun updateAddress(receiverId: String, host: String, port: Int)
    suspend fun forget(receiverId: String)
}

/**
 * AES-256-GCM with a non-exportable Android Keystore key. Values are `base64(iv || ciphertext)`.
 * The key never leaves the Keystore, so a copied DataStore file is useless on another device.
 */
class KeystoreCipher(private val alias: String = "castle.pairing.v1") {
    private fun key(): SecretKey {
        val ks = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        (ks.getEntry(alias, null) as? KeyStore.SecretKeyEntry)?.let { return it.secretKey }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        gen.init(
            KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .build(),
        )
        return gen.generateKey()
    }

    fun encrypt(plain: ByteArray, associated: ByteArray): String {
        val c = Cipher.getInstance(TRANSFORMATION)
        c.init(Cipher.ENCRYPT_MODE, key())
        c.updateAAD(associated)
        val out = c.iv + c.doFinal(plain)
        return Base64.encodeToString(out, Base64.NO_WRAP)
    }

    fun decrypt(encoded: String, associated: ByteArray): ByteArray {
        val bytes = Base64.decode(encoded, Base64.NO_WRAP)
        require(bytes.size > IV_BYTES) { "ciphertext too short" }
        val c = Cipher.getInstance(TRANSFORMATION)
        c.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, IV_BYTES))
        c.updateAAD(associated)
        return c.doFinal(bytes, IV_BYTES, bytes.size - IV_BYTES)
    }

    companion object {
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val IV_BYTES = 12
    }
}

private val Context.pairingStore: DataStore<Preferences> by preferencesDataStore(name = "pairing")

/**
 * One DataStore entry per receiver: public metadata in clear JSON, the secret and sender id
 * encrypted with [KeystoreCipher], bound to the receiver id as associated data.
 */
class DataStorePairingStore(private val context: Context, private val cipher: KeystoreCipher) : PairingStore {
    private val store get() = context.pairingStore

    override val paired: Flow<List<PairedReceiver>> = store.data.map { prefs ->
        prefs.asMap().entries
            .filter { it.key.name.startsWith(META) }
            .mapNotNull { e -> runCatching { decodeMeta(e.value as String) }.getOrNull() }
            .sortedBy { it.name.lowercase() }
    }

    override suspend fun save(receiver: PairedReceiver, credentials: CrpCredentials, secret: String) = withContext(Dispatchers.IO) {
        val aad = receiver.receiverId.toByteArray()
        val sealed = cipher.encrypt(CrpJson.writeBytes(JsonObject.of("senderId" to JsonString(credentials.senderId), "secret" to JsonString(secret))), aad)
        store.edit {
            it[stringPreferencesKey(META + receiver.receiverId)] = encodeMeta(receiver)
            it[stringPreferencesKey(SECRET + receiver.receiverId)] = sealed
        }
        Unit
    }

    override suspend fun credentials(receiverId: String): CrpCredentials? = withContext(Dispatchers.IO) {
        val sealed = store.data.first()[stringPreferencesKey(SECRET + receiverId)] ?: return@withContext null
        try {
            val o = CrpJson.parse(cipher.decrypt(sealed, receiverId.toByteArray())) as JsonObject
            CrpCredentials(receiverId, (o["senderId"] as JsonString).value, (o["secret"] as JsonString).value)
        } catch (e: Exception) {
            // Key lost (e.g. device restored from backup) or data corrupted: the pairing is unusable.
            forget(receiverId)
            null
        }
    }

    override suspend fun updateAddress(receiverId: String, host: String, port: Int) {
        store.edit { prefs ->
            val key = stringPreferencesKey(META + receiverId)
            val current = prefs[key]?.let { runCatching { decodeMeta(it) }.getOrNull() } ?: return@edit
            if (current.host != host || current.port != port) prefs[key] = encodeMeta(current.copy(host = host, port = port))
        }
    }

    override suspend fun forget(receiverId: String) {
        store.edit {
            it.remove(stringPreferencesKey(META + receiverId))
            it.remove(stringPreferencesKey(SECRET + receiverId))
        }
    }

    private fun encodeMeta(r: PairedReceiver) = CrpJson.write(
        JsonObject.of(
            "receiverId" to JsonString(r.receiverId), "name" to JsonString(r.name), "host" to JsonString(r.host),
            "port" to JsonNumber.of(r.port), "pairedAtMs" to JsonNumber.of(r.pairedAtMs),
        ),
    )

    private fun decodeMeta(s: String): PairedReceiver {
        val o = CrpJson.parse(s) as JsonObject
        return PairedReceiver(
            receiverId = (o["receiverId"] as JsonString).value,
            name = (o["name"] as JsonString).value,
            host = (o["host"] as JsonString).value,
            port = (o["port"] as JsonNumber).longOrNull()!!.toInt(),
            pairedAtMs = (o["pairedAtMs"] as JsonNumber).longOrNull()!!,
        )
    }

    private companion object {
        const val META = "meta."
        const val SECRET = "secret."
    }
}
