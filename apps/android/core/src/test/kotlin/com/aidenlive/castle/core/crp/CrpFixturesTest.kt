package com.aidenlive.castle.core.crp

import com.aidenlive.castle.core.Fixtures
import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonValue
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlin.test.fail

/** Decode every valid fixture and reject every invalid one (architecture.md, Testing strategy). */
class CrpFixturesTest {
    private val decoders: Map<String, (JsonValue) -> Any> = mapOf(
        "Info" to Info::decode,
        "PairStartRequest" to PairStartRequests::decode,
        "PairStartResponse" to PairStartResponse::decode,
        "PairConfirmRequest" to PairConfirmRequest::decode,
        "PairConfirmResponse" to PairConfirmResponse::decode,
        "MediaItem" to MediaItem::decode,
        "Status" to Status::decode,
        "Command" to Command::decode,
        "CommandResult" to CommandResult::decode,
        "ErrorBody" to ErrorBody::decode,
    )

    @Test
    fun everyFixtureTypeHasADecoder() {
        val types = Fixtures.cases.map { it.type }.toSet()
        assertEquals(emptySet(), types - decoders.keys, "fixture types without a decoder")
        assertTrue(Fixtures.cases.size >= 40, "expected the full fixture set, found ${Fixtures.cases.size}")
    }

    @Test
    fun validFixturesDecode() {
        val failures = Fixtures.cases.filter { it.valid }.mapNotNull { c ->
            try {
                decoders.getValue(c.type)(c.message)
                null
            } catch (e: Exception) {
                "${c.type}: ${c.name} -> ${e.message}"
            }
        }
        if (failures.isNotEmpty()) fail("valid fixtures rejected:\n" + failures.joinToString("\n"))
    }

    @Test
    fun invalidFixturesAreRejected() {
        val accepted = Fixtures.cases.filter { !it.valid }.mapNotNull { c ->
            try {
                decoders.getValue(c.type)(c.message)
                "${c.type}: ${c.name}"
            } catch (_: CrpDecodeException) {
                null
            }
        }
        if (accepted.isNotEmpty()) fail("invalid fixtures accepted:\n" + accepted.joinToString("\n"))
    }

    /** A decoded command re-encodes to exactly the fixture's JSON tree (schema-shaped encode). */
    @Test
    fun commandsReencodeToTheFixtureShape() {
        for (c in Fixtures.cases.filter { it.valid && it.type == "Command" }) {
            val cmd = Command.decode(c.message)
            assertEquals(c.message, cmd.toJson(), c.name)
            assertEquals(cmd, Command.decode(CrpJson.parse(cmd.encode())), c.name)
        }
    }

    @Test
    fun mediaItemsRoundTrip() {
        for (c in Fixtures.cases.filter { it.valid && it.type == "MediaItem" }) {
            val item = MediaItem.decode(c.message)
            assertEquals(item, MediaItem.decode(CrpJson.parse(CrpJson.write(item.toJson()))), c.name)
        }
    }

    @Test
    fun statusRoundTrips() {
        for (c in Fixtures.cases.filter { it.valid && it.type == "Status" }) {
            val s = Status.decode(c.message)
            assertEquals(s, Status.decode(s.toJson()), c.name)
        }
    }

    @Test
    fun infoFieldsAreRead() {
        val c = Fixtures.cases.first { it.name == "info from a Roku receiver" }
        val info = Info.decode(c.message)
        assertEquals("rk-YJ00AB123456", info.receiver.id)
        assertEquals(Platform.ROKU, info.receiver.platform)
        assertEquals(listOf(Kind.VIDEO, Kind.AUDIO, Kind.IMAGE), info.capabilities.kinds)
        assertEquals(2160, info.capabilities.maxVideoHeight)
        assertEquals(listOf(PairingMethod.PIN, PairingMethod.CODE), info.pairing.methods)
        assertEquals(1793750400000, info.serverTime)
    }

    @Test
    fun errorStatusCarriesThePlaybackError() {
        val s = Status.decode(Fixtures.cases.first { it.name == "error status" }.message)
        assertEquals(PlaybackState.ERROR, s.state)
        assertEquals(PlaybackErrorCode.HTTP_403, s.error?.code)
        assertEquals("w-9", s.error?.itemId)
    }

    @Test
    fun builtCommandsMatchTheSchema() {
        val item = MediaItem("a1", "http://192.168.1.20:47631/m/abc/clip.mp4", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, title = "Clip")
        val cmds = listOf(
            Command.Load("c1", listOf(item), startIndex = 0, autoplay = true), Command.Play("c2"), Command.Pause("c3"),
            Command.Stop("c4"), Command.Seek("c5", positionMs = 1000), Command.Seek("c6", deltaMs = -10_000),
            Command.Next("c7"), Command.Previous("c8"), Command.Jump("c9", "a1"),
            Command.QueueAdd("c10", listOf(item), QueuePosition.NEXT), Command.QueueRemove("c11", listOf("a1")),
            Command.QueueMove("c12", "a1", 0), Command.SetRepeat("c13", RepeatMode.ONE), Command.SetTextTrack("c14", null),
            Command.SetAudioTrack("c15", "en"), Command.SetVolume("c16", 0.5),
        )
        for (c in cmds) assertEquals(c, Command.decode(CrpJson.parse(c.encode())), c.type)
        assertEquals("""{"id":"c14","type":"setTextTrack","trackId":null}""", String(Command.SetTextTrack("c14", null).encode()))
        assertEquals("""{"id":"c16","type":"setVolume","level":0.5}""", String(Command.SetVolume("c16", 0.5).encode()))
        assertFailsWith<IllegalArgumentException> { Command.Seek("x", positionMs = 1, deltaMs = 1) }
        assertFailsWith<IllegalArgumentException> { Command.SetVolume("x", 1.5) }
    }

    @Test
    fun unknownFieldsAreIgnoredButUnknownEnumsAreNot() {
        val ok = CrpJson.parse("""{"seq":1,"state":"paused","positionMs":0,"queue":[],"repeat":"off","updatedAt":1,"newThing":[1,2]}""")
        assertEquals(PlaybackState.PAUSED, Status.decode(ok).state)
        val bad = CrpJson.parse("""{"seq":1,"state":"paused","positionMs":0,"queue":[],"repeat":"sometimes","updatedAt":1}""")
        assertFailsWith<CrpDecodeException> { Status.decode(bad) }
    }

    @Test
    fun mediaItemLimitsAreEnforced() {
        fun item(extra: String) = CrpJson.parse("""{"id":"a","url":"https://h/x.m3u8","kind":"video","format":"hls","title":"T"$extra}""")
        MediaItem.decode(item(""))
        assertFailsWith<CrpDecodeException> { MediaItem.decode(item(""","imageDurationMs":999""")) }
        assertFailsWith<CrpDecodeException> { MediaItem.decode(item(""","title2":1,"durationMs":-1""")) }
        assertFailsWith<CrpDecodeException> { MediaItem.decode(CrpJson.parse("""{"id":"a","url":"https://h/x.m3u8","kind":"video","format":"hls","title":""}""")) }
        val longId = "x".repeat(65)
        assertFailsWith<CrpDecodeException> { MediaItem.decode(CrpJson.parse("""{"id":"$longId","url":"https://h/x.m3u8","kind":"video","format":"hls","title":"T"}""")) }
        val longUrl = "https://h/" + "a".repeat(2040)
        assertFailsWith<CrpDecodeException> { MediaItem.decode(CrpJson.parse("""{"id":"a","url":"$longUrl","kind":"video","format":"hls","title":"T"}""")) }
    }
}
