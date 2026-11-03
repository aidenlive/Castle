package com.aidenlive.castle.data.pairing

import com.aidenlive.castle.core.crp.CrpClient
import com.aidenlive.castle.core.crp.CrpCredentials
import com.aidenlive.castle.core.crp.CrpException
import com.aidenlive.castle.core.crp.CrpFailure
import com.aidenlive.castle.core.crp.PairConfirmRequest
import com.aidenlive.castle.core.crp.PairingLink
import com.aidenlive.castle.core.crp.failure
import com.aidenlive.castle.data.adapters.RokuEcpLauncher
import com.aidenlive.castle.data.settings.SettingsRepository
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Pairing module: PIN and QR flows (crp-v1.md #3). */
class PairingRepository(
    private val store: PairingStore,
    private val settings: SettingsRepository,
    val launcher: RokuEcpLauncher,
) {
    sealed interface StartResult {
        data class Started(val pairingId: String, val expiresInMs: Long) : StartResult
        data class Failed(val failure: CrpFailure, val message: String?) : StartResult
    }

    sealed interface ConfirmResult {
        data class Paired(val receiverId: String) : ConfirmResult
        data object Mismatch : ConfirmResult
        data object Expired : ConfirmResult
        data object Locked : ConfirmResult
        data class Failed(val failure: CrpFailure, val message: String?) : ConfirmResult
    }

    suspend fun start(host: String, port: Int): StartResult = withContext(Dispatchers.IO) {
        try {
            val r = CrpClient(host, port).pairStart(settings.senderIdentity())
            StartResult.Started(r.pairingId, r.expiresInMs)
        } catch (e: CrpException) {
            StartResult.Failed(e.failure, (e as? CrpException.Remote)?.serverMessage)
        }
    }

    suspend fun confirmPin(host: String, port: Int, pairingId: String, pin: String): ConfirmResult =
        confirm(host, port) { sender -> PairConfirmRequest.WithPin(sender, pairingId, pin) }

    suspend fun confirmCode(link: PairingLink): ConfirmResult =
        confirm(link.host, link.port) { sender -> PairConfirmRequest.WithCode(sender, link.code) }

    private suspend fun confirm(host: String, port: Int, build: (com.aidenlive.castle.core.crp.SenderIdentity) -> PairConfirmRequest): ConfirmResult =
        withContext(Dispatchers.IO) {
            val sender = settings.senderIdentity()
            val client = CrpClient(host, port)
            try {
                val info = client.info()
                val res = client.pairConfirm(build(sender))
                store.save(
                    PairedReceiver(res.receiverId, info.receiver.name, host, port, System.currentTimeMillis()),
                    CrpCredentials(res.receiverId, res.senderId, res.secret),
                    res.secret,
                )
                ConfirmResult.Paired(res.receiverId)
            } catch (e: CrpException) {
                when (e.failure) {
                    CrpFailure.PIN_MISMATCH -> ConfirmResult.Mismatch
                    CrpFailure.EXPIRED -> ConfirmResult.Expired
                    CrpFailure.LOCKED -> ConfirmResult.Locked
                    else -> ConfirmResult.Failed(e.failure, (e as? CrpException.Remote)?.serverMessage)
                }
            }
        }

    /** Tells the receiver to forget this phone when it can be reached, then forgets it locally either way. */
    suspend fun forget(receiver: PairedReceiver) = withContext(Dispatchers.IO) {
        store.credentials(receiver.receiverId)?.let { creds ->
            runCatching {
                CrpClient(receiver.host, receiver.port).apply {
                    credentials = creds
                    info(timeoutMs = 2_000)
                }.unpair()
            }
        }
        store.forget(receiver.receiverId)
    }
}
