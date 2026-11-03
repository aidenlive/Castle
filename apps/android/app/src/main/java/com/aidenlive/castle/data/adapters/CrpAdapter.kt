package com.aidenlive.castle.data.adapters

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Command
import com.aidenlive.castle.core.crp.CrpClient
import com.aidenlive.castle.core.crp.CrpException
import com.aidenlive.castle.core.crp.CrpFailure
import com.aidenlive.castle.core.crp.Status
import com.aidenlive.castle.core.crp.StatusCursor
import com.aidenlive.castle.core.crp.failure
import com.aidenlive.castle.core.receiver.Endpoint
import com.aidenlive.castle.core.receiver.Protocol
import com.aidenlive.castle.core.receiver.ReceiverRegistry
import com.aidenlive.castle.data.pairing.PairingStore
import com.aidenlive.castle.data.settings.SettingsRepository
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** CRP to a Castle receiver (the Roku channel): full queue, status by long-poll. */
class CrpAdapter(
    private val pairingStore: PairingStore,
    private val settings: SettingsRepository,
) : ReceiverAdapter {
    override val protocol = Protocol.CRP

    override suspend fun connect(endpoint: Endpoint, receiverName: String): Connection {
        val crpId = endpoint.details[ReceiverRegistry.DETAIL_CRP_ID]
            ?: throw AdapterException(AdapterException.Reason.RECEIVER_ERROR, "Endpoint has no CRP receiver id")
        val creds = pairingStore.credentials(crpId)
        val host = endpoint.host ?: throw AdapterException(AdapterException.Reason.UNREACHABLE)
        val client = CrpClient(host, endpoint.port ?: CrpClient.DEFAULT_PORT).apply { credentials = creds }
        val info = io { client.info() }
        // A receiver with pairing.required = false accepts unsigned requests (crp-v1.md #4).
        if (creds == null && info.pairing.required) throw AdapterException(AdapterException.Reason.NOT_PAIRED)
        val sender = creds?.senderId ?: settings.senderIdentity().senderId
        return CrpConnection(client, info.capabilities, sender).also { it.start() }
    }
}

internal class CrpConnection(
    private val client: CrpClient,
    override val capabilities: Capabilities,
    override val controllerId: String,
) : Connection {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val cursor = StatusCursor()
    private val _status = MutableStateFlow<Status?>(null)
    override val status: StateFlow<Status?> = _status.asStateFlow()
    private val _link = MutableStateFlow(LinkState.CONNECTED)
    override val link: StateFlow<LinkState> = _link.asStateFlow()

    /** One long-poll per session: receivers cap concurrent long-polls at 4. */
    fun start() {
        scope.launch {
            var failures = 0
            var resynced = false
            while (isActive) {
                try {
                    val since = cursor.since
                    val s = if (since == null) client.status() else client.status(since = since, waitMs = LONG_POLL_MS)
                    accept(s)
                    _link.value = LinkState.CONNECTED
                    failures = 0
                    resynced = false
                } catch (e: CrpException) {
                    when (e.failure) {
                        CrpFailure.UNAUTHORIZED -> {
                            // A stale clock offset also yields 401: re-measure once before giving up.
                            if (!resynced) {
                                resynced = true
                                runCatching { client.info() }
                                continue
                            }
                            _link.value = LinkState.LOST
                            return@launch
                        }
                        CrpFailure.RATE_LIMITED -> delay(2_000)
                        else -> {
                            failures++
                            _link.value = if (failures > 6) LinkState.LOST else LinkState.RECONNECTING
                            delay(minOf(10_000L, 500L shl minOf(failures, 5)))
                        }
                    }
                }
            }
        }
    }

    /** A new bootId resets the cursor, so a restarted receiver's seq 0 is not ignored. */
    private fun accept(s: Status) {
        if (cursor.accept(s)) _status.value = s
    }

    override suspend fun send(command: Command): Status = io {
        try {
            client.send(command).status.also { accept(it) }
        } catch (e: CrpException) {
            throw e.toAdapterException()
        }
    }

    override suspend fun close() {
        scope.cancel()
    }

    private companion object {
        const val LONG_POLL_MS = 20_000
    }
}

internal fun CrpException.toAdapterException(): AdapterException {
    val msg = (this as? CrpException.Remote)?.serverMessage
    val reason = when (failure) {
        CrpFailure.UNREACHABLE -> AdapterException.Reason.UNREACHABLE
        CrpFailure.UNAUTHORIZED -> AdapterException.Reason.PAIRING_REVOKED
        CrpFailure.UNSUPPORTED_COMMAND -> AdapterException.Reason.UNSUPPORTED_COMMAND
        CrpFailure.UNSUPPORTED_MEDIA -> AdapterException.Reason.UNSUPPORTED_MEDIA
        CrpFailure.CONFLICT -> AdapterException.Reason.CONFLICT
        CrpFailure.NOT_FOUND -> AdapterException.Reason.NOT_FOUND
        CrpFailure.RATE_LIMITED -> AdapterException.Reason.BUSY
        else -> AdapterException.Reason.RECEIVER_ERROR
    }
    return AdapterException(reason, msg, this)
}

internal suspend fun <T> io(block: () -> T): T = withContext(Dispatchers.IO) {
    try {
        block()
    } catch (e: CrpException) {
        throw e.toAdapterException()
    }
}
