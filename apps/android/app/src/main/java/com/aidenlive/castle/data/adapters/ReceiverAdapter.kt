package com.aidenlive.castle.data.adapters

import com.aidenlive.castle.core.crp.Capabilities
import com.aidenlive.castle.core.crp.Command
import com.aidenlive.castle.core.crp.Status
import com.aidenlive.castle.core.receiver.Endpoint
import com.aidenlive.castle.core.receiver.Protocol
import kotlinx.coroutines.flow.StateFlow

/** Adapters module (architecture.md): one per protocol, translating CRP shapes. */
interface ReceiverAdapter {
    val protocol: Protocol

    /** Pairing happens before this. Throws [AdapterException] when the receiver can't be used. */
    suspend fun connect(endpoint: Endpoint, receiverName: String): Connection
}

interface Connection {
    val capabilities: Capabilities

    /** The receiver's status in CRP shape; null until the first status arrives. */
    val status: StateFlow<Status?>

    /** Whether the link to the receiver is currently healthy (status is fresh). */
    val link: StateFlow<LinkState>

    /** The sender id this connection uses, to tell our own playback from someone else's. */
    val controllerId: String?

    /** Applies one CRP command and returns the status after it. Throws [AdapterException]. */
    suspend fun send(command: Command): Status

    /** Stops following the receiver. Does not stop playback (spec F6). */
    suspend fun close()
}

enum class LinkState { CONNECTED, RECONNECTING, LOST }

/** A failure with a reason the UI can name (spec principle 2). */
class AdapterException(val reason: Reason, val detail: String? = null, cause: Throwable? = null) :
    Exception(detail ?: reason.name, cause) {
    enum class Reason {
        UNREACHABLE,
        NOT_PAIRED,
        PAIRING_REVOKED,
        UNSUPPORTED_COMMAND,
        UNSUPPORTED_MEDIA,
        CONFLICT,
        NOT_FOUND,
        BUSY,
        CAST_UNAVAILABLE,
        RECEIVER_ERROR,
    }
}
