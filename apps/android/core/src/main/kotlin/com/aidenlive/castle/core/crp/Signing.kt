package com.aidenlive.castle.core.crp

import java.security.MessageDigest
import java.util.Base64
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/** HMAC-SHA256 request signing, crp-v1.md #4. */
object CrpSigning {
    const val HEADER_SENDER = "X-CRP-Sender"
    const val HEADER_TIMESTAMP = "X-CRP-Timestamp"
    const val HEADER_SIGNATURE = "X-CRP-Signature"

    /** Decodes a base64url-without-padding secret; it must be exactly 32 bytes. */
    fun decodeSecret(secret: String): ByteArray {
        require(Patterns.SECRET.matches(secret)) { "Secret must be 43 base64url characters without padding" }
        val bytes = Base64.getUrlDecoder().decode(secret)
        require(bytes.size == 32) { "Secret must decode to 32 bytes" }
        return bytes
    }

    fun encodeSecret(bytes: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

    fun sha256Hex(bytes: ByteArray): String = hex(MessageDigest.getInstance("SHA-256").digest(bytes))

    /** `METHOD\npath?query\ntimestamp\nsha256(body)`, no trailing newline. */
    fun canonical(method: String, pathAndQuery: String, timestamp: String, body: ByteArray): String =
        listOf(method.uppercase(), pathAndQuery, timestamp, sha256Hex(body)).joinToString("\n")

    fun sign(secret: ByteArray, canonical: String): String {
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(SecretKeySpec(secret, "HmacSHA256"))
        return hex(mac.doFinal(canonical.toByteArray(Charsets.UTF_8)))
    }

    fun headers(credentials: CrpCredentials, method: String, pathAndQuery: String, timestampMs: Long, body: ByteArray): Map<String, String> {
        val ts = timestampMs.toString()
        val sig = sign(credentials.secretBytes, canonical(method, pathAndQuery, ts, body))
        return linkedMapOf(HEADER_SENDER to credentials.senderId, HEADER_TIMESTAMP to ts, HEADER_SIGNATURE to sig)
    }

    internal fun hex(bytes: ByteArray): String {
        val chars = "0123456789abcdef"
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) {
            val v = b.toInt() and 0xff
            sb.append(chars[v ushr 4]).append(chars[v and 0x0f])
        }
        return sb.toString()
    }
}

/** What a sender holds after pairing with one receiver. */
class CrpCredentials(val receiverId: String, val senderId: String, secret: String) {
    val secretBytes: ByteArray = CrpSigning.decodeSecret(secret)
    override fun toString() = "CrpCredentials(receiverId=$receiverId, senderId=$senderId, secret=<redacted>)"
}

/**
 * Sender-minus-receiver clock offset, measured from `info.serverTime`.
 * The midpoint of the request round trip is taken as the moment the receiver read its clock.
 */
class ClockOffset(@Volatile var offsetMs: Long = 0) {
    fun update(serverTime: Long, sentAtMs: Long, receivedAtMs: Long) {
        offsetMs = serverTime - (sentAtMs + (receivedAtMs - sentAtMs) / 2)
    }

    /** Local time corrected into the receiver's clock. */
    fun receiverNow(localNowMs: Long): Long = localNowMs + offsetMs
}
