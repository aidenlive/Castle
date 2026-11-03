package com.aidenlive.castle.data.adapters

import com.aidenlive.castle.BuildConfig
import com.aidenlive.castle.core.crp.CrpClient
import com.aidenlive.castle.core.crp.CrpException
import com.aidenlive.castle.core.roku.LaunchResult
import com.aidenlive.castle.core.roku.RokuEcp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

/**
 * Starts the Castle channel on a Roku over ECP, once, then waits for CRP to answer
 * (crp-v1.md #8, ADR 0006). Castle never sends keypresses.
 */
class RokuEcpLauncher(private val ecp: RokuEcp = RokuEcp()) {
    sealed interface Outcome {
        /** The channel is running and answering CRP at [port]. */
        data class Ready(val host: String, val port: Int) : Outcome

        /** Roku OS Limited network access refused the launch (feasibility R2). */
        data object LimitedMode : Outcome

        /** The Castle channel isn't installed on this Roku. */
        data object NotInstalled : Outcome

        /** The channel launched but CRP didn't answer within 15 s. */
        data object NoAnswer : Outcome

        data class Failed(val message: String) : Outcome
    }

    suspend fun launch(host: String, channelId: String = BuildConfig.CASTLE_ROKU_CHANNEL_ID): Outcome = withContext(Dispatchers.IO) {
        // Already running? Then don't relaunch it.
        if (answers(host)) return@withContext Outcome.Ready(host, CrpClient.DEFAULT_PORT)
        when (val r = ecp.launch(host, channelId)) {
            LaunchResult.Launched -> Unit
            LaunchResult.LimitedMode -> return@withContext Outcome.LimitedMode
            LaunchResult.NotInstalled -> return@withContext Outcome.NotInstalled
            is LaunchResult.Refused -> return@withContext Outcome.Failed("The Roku refused (HTTP ${r.httpStatus}).")
            is LaunchResult.Unreachable -> return@withContext Outcome.Failed(r.message)
        }
        val deadline = System.currentTimeMillis() + WAIT_MS
        while (System.currentTimeMillis() < deadline) {
            if (answers(host)) return@withContext Outcome.Ready(host, CrpClient.DEFAULT_PORT)
            delay(750)
        }
        Outcome.NoAnswer
    }

    private fun answers(host: String): Boolean = try {
        CrpClient(host).info(timeoutMs = 1_000)
        true
    } catch (_: CrpException) {
        false
    }

    private companion object {
        const val WAIT_MS = 15_000L
    }
}
