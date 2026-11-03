package com.aidenlive.castle.core.crp

import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/**
 * Drives [CrpClient] against packages/sim over loopback. Runs only when the simulator is
 * up and `CASTLE_SIM_PORT` is set (tools/local-core-test/run.sh does this); otherwise it
 * returns without asserting. The simulator must be started with `--pin 1234`.
 */
class SimEndToEndTest {
    private val port = (System.getenv("CASTLE_SIM_PORT") ?: System.getProperty("castle.sim.port"))?.toIntOrNull()
    private val sender = SenderIdentity("and-e2e${System.nanoTime() % 100000}", "Pixel Test", Platform.ANDROID)
    private val hls = MediaItem("w-1", "https://media.example.org/talk/master.m3u8", Kind.VIDEO, Format.HLS, title = "Keynote", durationMs = 60_000)
    private val hls2 = MediaItem("w-2", "https://media.example.org/talk/second.m3u8", Kind.VIDEO, Format.HLS, title = "Second", durationMs = 60_000)

    @Test
    fun pairSignControlAndUnpair() {
        val p = port ?: run { println("  (SimEndToEndTest skipped: CASTLE_SIM_PORT not set)"); return }
        val client = CrpClient("127.0.0.1", p)
        val info = client.info()
        assertTrue(info.pairing.required)

        // Wrong PIN, then the right one.
        val start = client.pairStart(sender)
        val wrong = assertFailsWith<CrpException.Remote> { client.pairConfirm(PairConfirmRequest.WithPin(sender, start.pairingId, "0000")) }
        assertEquals(CrpFailure.PIN_MISMATCH, wrong.failure)
        val paired = client.pairConfirm(PairConfirmRequest.WithPin(sender, start.pairingId, "1234"))
        assertEquals(info.receiver.id, paired.receiverId)
        client.credentials = CrpCredentials(paired.receiverId, paired.senderId, paired.secret)

        // Nothing loaded: play is a conflict.
        val s0 = client.status()
        val conflict = assertFailsWith<CrpException.Remote> { client.send(Command.Play(client.newCommandId())) }
        assertEquals(CrpFailure.CONFLICT, conflict.failure)

        // Load and follow the long-poll until playing.
        val loadId = client.newCommandId()
        val loaded = client.send(Command.Load(loadId, listOf(hls, hls2)))
        assertTrue(loaded.status.seq > s0.seq)
        var s = loaded.status
        val deadline = System.currentTimeMillis() + 5_000
        while (s.state != PlaybackState.PLAYING && System.currentTimeMillis() < deadline) s = client.status(since = s.seq, waitMs = 2_000)
        assertEquals(PlaybackState.PLAYING, s.state)
        assertEquals("w-1", s.itemId)

        // A retried command id returns the cached result.
        val again = client.send(Command.Load(loadId, listOf(hls, hls2)))
        assertEquals(loaded.status.seq, again.status.seq)

        // Long-poll answers after waitMs even with no change.
        val t0 = System.currentTimeMillis()
        client.status(since = Long.MAX_VALUE / 2, waitMs = 300)
        assertTrue(System.currentTimeMillis() - t0 >= 250)

        client.send(Command.Seek(client.newCommandId(), deltaMs = 10_000))
        client.send(Command.Pause(client.newCommandId())).also { assertEquals(PlaybackState.PAUSED, it.status.state) }
        client.send(Command.Next(client.newCommandId())).also { assertEquals("w-2", it.status.itemId) }
        client.send(Command.Next(client.newCommandId())).also { assertEquals(PlaybackState.ENDED, it.status.state) }
        client.send(Command.Stop(client.newCommandId())).also { assertEquals(PlaybackState.IDLE, it.status.state) }

        client.unpair()
        val after = assertFailsWith<CrpException.Remote> { client.status() }
        assertEquals(CrpFailure.UNAUTHORIZED, after.failure)
    }
}
