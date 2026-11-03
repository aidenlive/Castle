package com.aidenlive.castle.core.crp

import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonSyntaxException
import com.aidenlive.castle.core.json.JsonValue
import com.aidenlive.castle.core.net.HttpRequest
import com.aidenlive.castle.core.net.HttpResponse
import com.aidenlive.castle.core.net.HttpTransport
import com.aidenlive.castle.core.net.UrlConnectionTransport
import java.io.IOException
import java.util.concurrent.atomic.AtomicLong

/** Everything that can go wrong talking to a CRP receiver. */
sealed class CrpException(message: String, cause: Throwable? = null) : Exception(message, cause) {
    /**
     * The receiver answered with a non-2xx status. [code] is null when the body was missing,
     * unparseable, or carried a code this client does not know: callers then act on [httpStatus]
     * (crp-v1.md, Versioning).
     */
    class Remote(val httpStatus: Int, val code: ErrorCode?, val serverMessage: String?, val field: String?) :
        CrpException("CRP $httpStatus ${code?.wire ?: "unknown"}: ${serverMessage ?: ""}")

    /** Could not reach the receiver, or the connection broke. */
    class Transport(cause: IOException) : CrpException(cause.message ?: "Network error", cause)

    /** The receiver answered 2xx with something that is not a valid CRP message. */
    class InvalidResponse(detail: String, cause: Throwable? = null) : CrpException(detail, cause)

    /** The request was refused locally before sending (for example, a body over 64 KiB). */
    class LocalRefusal(detail: String) : CrpException(detail)
}

/** The kind of failure, resolved from the error code, or from the HTTP status when the code is unknown. */
enum class CrpFailure { BAD_REQUEST, UNSUPPORTED_COMMAND, UNAUTHORIZED, PIN_MISMATCH, NOT_FOUND, CONFLICT, EXPIRED, TOO_LARGE, UNSUPPORTED_MEDIA, LOCKED, RATE_LIMITED, RECEIVER_FAULT, UNREACHABLE, INVALID_RESPONSE, REFUSED_LOCALLY }

val CrpException.failure: CrpFailure
    get() = when (this) {
        is CrpException.Transport -> CrpFailure.UNREACHABLE
        is CrpException.InvalidResponse -> CrpFailure.INVALID_RESPONSE
        is CrpException.LocalRefusal -> CrpFailure.REFUSED_LOCALLY
        is CrpException.Remote -> when (code) {
            ErrorCode.BAD_REQUEST -> CrpFailure.BAD_REQUEST
            ErrorCode.UNSUPPORTED_COMMAND -> CrpFailure.UNSUPPORTED_COMMAND
            ErrorCode.UNAUTHORIZED -> CrpFailure.UNAUTHORIZED
            ErrorCode.PIN_MISMATCH -> CrpFailure.PIN_MISMATCH
            ErrorCode.NOT_FOUND -> CrpFailure.NOT_FOUND
            ErrorCode.CONFLICT -> CrpFailure.CONFLICT
            ErrorCode.PAIRING_EXPIRED -> CrpFailure.EXPIRED
            ErrorCode.PAYLOAD_TOO_LARGE -> CrpFailure.TOO_LARGE
            ErrorCode.UNSUPPORTED_MEDIA -> CrpFailure.UNSUPPORTED_MEDIA
            ErrorCode.PAIRING_LOCKED -> CrpFailure.LOCKED
            ErrorCode.RATE_LIMITED -> CrpFailure.RATE_LIMITED
            ErrorCode.INTERNAL -> CrpFailure.RECEIVER_FAULT
            null -> when (httpStatus) {
                400 -> CrpFailure.BAD_REQUEST
                401 -> CrpFailure.UNAUTHORIZED
                403 -> CrpFailure.PIN_MISMATCH
                404 -> CrpFailure.NOT_FOUND
                409 -> CrpFailure.CONFLICT
                410 -> CrpFailure.EXPIRED
                413 -> CrpFailure.TOO_LARGE
                415 -> CrpFailure.UNSUPPORTED_MEDIA
                429 -> CrpFailure.RATE_LIMITED
                else -> CrpFailure.RECEIVER_FAULT
            }
        }
    }

/**
 * Blocking CRP v1 client for one receiver. Thread-safe: a status long-poll and commands
 * may run on different threads at once. Callers own threading (the app wraps calls in
 * `Dispatchers.IO`).
 */
class CrpClient(
    val host: String,
    val port: Int = DEFAULT_PORT,
    private val transport: HttpTransport = UrlConnectionTransport,
    private val clock: () -> Long = System::currentTimeMillis,
    val clockOffset: ClockOffset = ClockOffset(),
) {
    @Volatile
    var credentials: CrpCredentials? = null

    /**
     * True once `info` said `pairing.required: false`: such a receiver accepts unsigned requests
     * (crp-v1.md #4), so without credentials the client sends them unsigned instead of refusing.
     * With credentials, requests are always signed.
     */
    @Volatile
    var unsignedAllowed: Boolean = false

    private val commandSeq = AtomicLong(clock())

    private val origin: String = if (host.contains(':') && !host.startsWith("[")) "http://[$host]:$port" else "http://$host:$port"

    /** A fresh command id: unique per client, valid as a CRP `Id`. */
    fun newCommandId(): String = "cmd-${commandSeq.incrementAndGet().toString(36)}"

    /** `GET /info`, unauthenticated. Also measures the clock offset used for signing. */
    fun info(timeoutMs: Int = 3_000): Info {
        val sent = clock()
        val res = exchange("GET", "$BASE/info", null, signed = false, connectTimeoutMs = timeoutMs, readTimeoutMs = timeoutMs)
        val received = clock()
        val info = decode(res) { Info.decode(it) }
        clockOffset.update(info.serverTime, sent, received)
        unsignedAllowed = !info.pairing.required
        return info
    }

    fun pairStart(sender: SenderIdentity): PairStartResponse =
        decode(exchange("POST", "$BASE/pair/start", CrpJson.writeBytes(sender.toJson()), signed = false)) { PairStartResponse.decode(it) }

    fun pairConfirm(request: PairConfirmRequest): PairConfirmResponse {
        val res = decode(exchange("POST", "$BASE/pair/confirm", CrpJson.writeBytes(request.toJson()), signed = false)) {
            PairConfirmResponse.decode(it)
        }
        if (res.senderId != request.sender.senderId) throw CrpException.InvalidResponse("Receiver paired a different sender id")
        return res
    }

    /** `DELETE /pair`, signed. The receiver forgets this sender. */
    fun unpair() {
        val res = exchange("DELETE", "$BASE/pair", null, signed = true)
        if (res.status != 204 && res.status != 200) throw CrpException.InvalidResponse("Unexpected status ${res.status} for unpair")
    }

    /**
     * `GET /status`. With [since], the receiver holds the request until `seq > since` or
     * [waitMs] passes, then answers with the current status either way.
     */
    fun status(since: Long? = null, waitMs: Int = 0): Status {
        val wait = waitMs.coerceIn(0, MAX_WAIT_MS)
        val path = buildString {
            append("$BASE/status")
            if (since != null) append("?since=").append(since).append("&waitMs=").append(wait)
        }
        val res = exchange("GET", path, null, signed = true, readTimeoutMs = wait + 5_000)
        return decode(res) { Status.decode(it) }
    }

    /**
     * `POST /commands`, signed. A transport failure is retried once with the same command id:
     * the receiver deduplicates ids for 60 s and returns the cached result.
     */
    fun send(command: Command): CommandResult {
        val body = command.encode()
        if (body.size > MAX_BODY_BYTES) throw CrpException.LocalRefusal("Command is ${body.size} bytes; CRP bodies are at most $MAX_BODY_BYTES")
        val res = try {
            exchange("POST", "$BASE/commands", body, signed = true)
        } catch (e: CrpException.Transport) {
            exchange("POST", "$BASE/commands", body, signed = true)
        }
        val result = decode(res) { CommandResult.decode(it) }
        if (result.id != command.id) throw CrpException.InvalidResponse("Result is for command ${result.id}, not ${command.id}")
        return result
    }

    private fun exchange(
        method: String,
        path: String,
        body: ByteArray?,
        signed: Boolean,
        connectTimeoutMs: Int = 3_000,
        readTimeoutMs: Int = 5_000,
    ): HttpResponse {
        val headers = LinkedHashMap<String, String>()
        headers["Accept"] = "application/json"
        if (body != null) headers["Content-Type"] = "application/json; charset=utf-8"
        if (signed) {
            val creds = credentials
            when {
                creds != null -> headers.putAll(CrpSigning.headers(creds, method, path, clockOffset.receiverNow(clock()), body ?: ByteArray(0)))
                !unsignedAllowed -> throw CrpException.LocalRefusal("Not paired with this receiver")
            }
        }
        val res = try {
            transport.execute(
                HttpRequest(method, origin + path, headers, body, connectTimeoutMs = connectTimeoutMs, readTimeoutMs = readTimeoutMs),
            )
        } catch (e: IOException) {
            throw CrpException.Transport(e)
        }
        if (res.status !in 200..299) throw remoteError(res)
        return res
    }

    private fun <T> decode(res: HttpResponse, block: (JsonValue) -> T): T = try {
        block(CrpJson.parse(res.body))
    } catch (e: JsonSyntaxException) {
        throw CrpException.InvalidResponse("Receiver sent invalid JSON: ${e.message}", e)
    } catch (e: CrpDecodeException) {
        throw CrpException.InvalidResponse("Receiver sent a message that fails the CRP schema: ${e.message}", e)
    }

    companion object {
        const val DEFAULT_PORT = 47630
        const val BASE = "/crp/v1"
        const val MAX_WAIT_MS = 25_000
        const val MAX_BODY_BYTES = 64 * 1024

        /** Maps a non-2xx response. An unknown or unparseable error body still yields a typed error by status. */
        fun remoteError(res: HttpResponse): CrpException.Remote {
            val parsed = try {
                ErrorBody.decode(CrpJson.parse(res.body))
            } catch (_: Exception) {
                null
            }
            return if (parsed != null) {
                CrpException.Remote(res.status, parsed.code, parsed.message, parsed.field)
            } else {
                CrpException.Remote(res.status, null, null, null)
            }
        }
    }
}
