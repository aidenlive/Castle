package com.aidenlive.castle.core.crp

import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonArray
import com.aidenlive.castle.core.json.JsonBool
import com.aidenlive.castle.core.json.JsonNull
import com.aidenlive.castle.core.json.JsonNumber
import com.aidenlive.castle.core.json.JsonObject
import com.aidenlive.castle.core.json.JsonString
import com.aidenlive.castle.core.json.JsonValue

// Models mirror packages/contracts/schema/crp-v1.schema.json `$defs`, field for field.
// Unknown object fields are ignored (v1 may grow); unknown enum values are rejected.

enum class Platform(override val wire: String) : WireEnum {
    ANDROID("android"), IOS("ios"), IPADOS("ipados"), ROKU("roku"), WEB("web"), DESKTOP("desktop"), OTHER("other")
}

enum class Kind(override val wire: String) : WireEnum { VIDEO("video"), AUDIO("audio"), IMAGE("image") }

enum class Format(override val wire: String) : WireEnum { HLS("hls"), DASH("dash"), PROGRESSIVE("progressive") }

enum class Container(override val wire: String) : WireEnum {
    MP4("mp4"), MOV("mov"), MKV("mkv"), WEBM("webm"), TS("ts"), MP3("mp3"), AAC("aac"), FLAC("flac"),
    WAV("wav"), JPEG("jpeg"), PNG("png"), GIF("gif"), HEIC("heic")
}

enum class TextTrackFormat(override val wire: String) : WireEnum { WEBVTT("webvtt"), SRT("srt"), TTML("ttml") }

enum class PlaybackState(override val wire: String) : WireEnum {
    IDLE("idle"), LOADING("loading"), BUFFERING("buffering"), PLAYING("playing"), PAUSED("paused"), ENDED("ended"), ERROR("error")
}

enum class RepeatMode(override val wire: String) : WireEnum { OFF("off"), ONE("one"), ALL("all") }

enum class ErrorCode(override val wire: String) : WireEnum {
    BAD_REQUEST("bad_request"), UNSUPPORTED_COMMAND("unsupported_command"), UNAUTHORIZED("unauthorized"),
    PIN_MISMATCH("pin_mismatch"), NOT_FOUND("not_found"), CONFLICT("conflict"), PAIRING_EXPIRED("pairing_expired"),
    PAYLOAD_TOO_LARGE("payload_too_large"), UNSUPPORTED_MEDIA("unsupported_media"), PAIRING_LOCKED("pairing_locked"),
    RATE_LIMITED("rate_limited"), INTERNAL("internal")
}

enum class PlaybackErrorCode(override val wire: String) : WireEnum {
    NETWORK("network"), HTTP_403("http_403"), HTTP_404("http_404"), TIMEOUT("timeout"),
    UNSUPPORTED_FORMAT("unsupported_format"), DECODE("decode"), DRM("drm"), UNKNOWN("unknown")
}

enum class Origin(override val wire: String) : WireEnum { LOCAL("local"), WEB("web"), NETWORK("network") }

enum class PairingMethod(override val wire: String) : WireEnum { PIN("pin"), CODE("code") }

enum class QueuePosition(override val wire: String) : WireEnum { END("end"), NEXT("next") }

private fun str(s: String?) = s?.let { JsonString(it) }
private fun num(n: Long?) = n?.let { JsonNumber.of(it) }
private fun num(n: Int?) = n?.let { JsonNumber.of(it) }
private fun enumArr(list: List<WireEnum>) = JsonArray(list.map { JsonString(it.wire) })
private fun strArr(list: List<String>) = JsonArray(list.map { JsonString(it) })

/** Decode helpers shared by every message type. */
object Crp {
    fun info(json: String) = Info.decode(CrpJson.parse(json))
    fun status(json: String) = Status.decode(CrpJson.parse(json))
}

// ---------------------------------------------------------------- TextTrack

data class TextTrack(
    val id: String,
    val url: String,
    val language: String,
    val label: String? = null,
    val format: TextTrackFormat,
) {
    fun toJson() = JsonObject.of(
        "id" to JsonString(id), "url" to JsonString(url), "language" to JsonString(language),
        "label" to str(label), "format" to JsonString(format.wire),
    )

    companion object {
        internal fun read(o: Obj) = TextTrack(
            id = o.id("id"),
            url = o.url("url"),
            language = o.string("language", 2, 35),
            label = o.stringOrNull("label", 0, 100),
            format = o.enum("format"),
        )
    }
}

// ---------------------------------------------------------------- MediaItem

data class MediaItem(
    val id: String,
    val url: String,
    val kind: Kind,
    val format: Format,
    val container: Container? = null,
    val mimeType: String? = null,
    val title: String,
    val subtitle: String? = null,
    val artworkUrl: String? = null,
    val durationMs: Long? = null,
    val live: Boolean = false,
    val imageDurationMs: Int? = null,
    val headers: Map<String, String> = emptyMap(),
    val textTracks: List<TextTrack> = emptyList(),
    val origin: Origin? = null,
) {
    /** Field order follows the schema, so encoded bodies are stable across platforms. */
    fun toJson(): JsonObject = JsonObject.of(
        "id" to JsonString(id),
        "url" to JsonString(url),
        "kind" to JsonString(kind.wire),
        "format" to JsonString(format.wire),
        "container" to container?.let { JsonString(it.wire) },
        "mimeType" to str(mimeType),
        "title" to JsonString(title),
        "subtitle" to str(subtitle),
        "artworkUrl" to str(artworkUrl),
        "durationMs" to num(durationMs),
        "live" to if (live) JsonBool(true) else null,
        "imageDurationMs" to num(imageDurationMs),
        "headers" to if (headers.isEmpty()) null else JsonObject(LinkedHashMap(headers.mapValues { JsonString(it.value) })),
        "textTracks" to if (textTracks.isEmpty()) null else JsonArray(textTracks.map { it.toJson() }),
        "origin" to origin?.let { JsonString(it.wire) },
    )

    /** Throws [CrpDecodeException] when this item would not pass the schema. */
    fun validate(): MediaItem = read(Obj(toJson(), "")).let { this }

    companion object {
        val ALLOWED_HEADERS = setOf("Referer", "User-Agent", "Origin", "Cookie")

        fun decode(v: JsonValue) = read(rootObject(v, "MediaItem"))

        internal fun read(o: Obj): MediaItem {
            val format: Format = o.enum("format")
            val container: Container? = o.enumOrNull("container")
            if (format == Format.PROGRESSIVE && container == null) {
                throw CrpDecodeException("${o.path}/container", "is required when format is progressive")
            }
            val headers = LinkedHashMap<String, String>()
            o.objOrNull("headers")?.let { h ->
                for (k in h.keys()) {
                    if (k !in ALLOWED_HEADERS) throw CrpDecodeException("${h.path}/$k", "header is not allowed")
                    headers[k] = h.string(k, 0, 4096)
                }
            }
            return MediaItem(
                id = o.id("id"),
                url = o.url("url"),
                kind = o.enum("kind"),
                format = format,
                container = container,
                mimeType = o.stringOrNull("mimeType", 0, 127),
                title = o.string("title", 1, 200),
                subtitle = o.stringOrNull("subtitle", 0, 200),
                artworkUrl = o.urlOrNull("artworkUrl"),
                durationMs = o.nullableLong("durationMs", 0),
                live = o.boolOrNull("live") ?: false,
                imageDurationMs = o.longOrNull("imageDurationMs", 1000, 600_000)?.toInt(),
                headers = headers,
                textTracks = o.arrayOrNull("textTracks", 0, 32)?.objects()?.map { TextTrack.read(it) } ?: emptyList(),
                origin = o.enumOrNull("origin"),
            )
        }
    }
}

// ---------------------------------------------------------------- Capabilities / Info

data class Capabilities(
    val kinds: List<Kind>,
    val formats: List<Format>,
    val containers: List<Container>,
    val videoCodecs: List<String>? = null,
    val audioCodecs: List<String>? = null,
    val textTrackFormats: List<TextTrackFormat>? = null,
    val maxVideoHeight: Int? = null,
    val queue: Boolean,
    val seek: Boolean,
    val volume: Boolean,
    val requestHeaders: Boolean? = null,
) {
    fun toJson() = JsonObject.of(
        "kinds" to enumArr(kinds), "formats" to enumArr(formats), "containers" to enumArr(containers),
        "videoCodecs" to videoCodecs?.let { strArr(it) }, "audioCodecs" to audioCodecs?.let { strArr(it) },
        "textTrackFormats" to textTrackFormats?.let { enumArr(it) }, "maxVideoHeight" to num(maxVideoHeight),
        "queue" to JsonBool(queue), "seek" to JsonBool(seek), "volume" to JsonBool(volume),
        "requestHeaders" to requestHeaders?.let { JsonBool(it) },
    )

    companion object {
        internal fun read(o: Obj) = Capabilities(
            kinds = o.array("kinds").enums(),
            formats = o.array("formats").enums(),
            containers = o.array("containers").enums(),
            videoCodecs = o.arrayOrNull("videoCodecs")?.uniqueStrings(),
            audioCodecs = o.arrayOrNull("audioCodecs")?.uniqueStrings(),
            textTrackFormats = o.arrayOrNull("textTrackFormats")?.enums(),
            maxVideoHeight = o.longOrNull("maxVideoHeight", 0, Int.MAX_VALUE.toLong())?.toInt(),
            queue = o.bool("queue"),
            seek = o.bool("seek"),
            volume = o.bool("volume"),
            requestHeaders = o.boolOrNull("requestHeaders"),
        )

        fun decode(v: JsonValue) = read(rootObject(v, "Capabilities"))
    }
}

data class ReceiverIdentity(
    val id: String,
    val name: String,
    val platform: Platform,
    val model: String? = null,
    val appVersion: String,
)

data class PairingInfo(val required: Boolean, val methods: List<PairingMethod>)

data class Info(
    val protocol: String = "crp",
    val versions: List<Int>,
    val receiver: ReceiverIdentity,
    val capabilities: Capabilities,
    val pairing: PairingInfo,
    val serverTime: Long,
    /** Changes on every receiver start (optional). */
    val bootId: String? = null,
) {
    companion object {
        fun decode(v: JsonValue): Info {
            val o = rootObject(v, "Info")
            o.constString("protocol", "crp")
            val versions = o.array("versions", minItems = 1).map { jv, p ->
                val n = (jv as? JsonNumber)?.longOrNull() ?: throw CrpDecodeException(p, "must be an integer")
                if (n < 1 || n > Int.MAX_VALUE) throw CrpDecodeException(p, "must be at least 1")
                n.toInt()
            }
            if (1 !in versions) throw CrpDecodeException("/versions", "must contain 1")
            val r = o.obj("receiver")
            val p = o.obj("pairing")
            return Info(
                versions = versions,
                receiver = ReceiverIdentity(
                    id = r.id("id"),
                    name = r.string("name", 1, 100),
                    platform = r.enum("platform"),
                    model = r.stringOrNull("model", 0, 100),
                    appVersion = r.string("appVersion", pattern = Patterns.APP_VERSION),
                ),
                capabilities = Capabilities.read(o.obj("capabilities")),
                pairing = PairingInfo(required = p.bool("required"), methods = p.array("methods").enums()),
                serverTime = o.long("serverTime", 0),
                bootId = o.stringOrNull("bootId", 1, 64),
            )
        }
    }
}

// ---------------------------------------------------------------- Pairing

data class SenderIdentity(val senderId: String, val senderName: String, val platform: Platform) {
    internal fun fields() = arrayOf(
        "senderId" to JsonString(senderId), "senderName" to JsonString(senderName), "platform" to JsonString(platform.wire),
    )

    fun toJson() = JsonObject.of(*fields())

    companion object {
        internal fun read(o: Obj) = SenderIdentity(
            senderId = o.id("senderId"),
            senderName = o.string("senderName", 1, 100),
            platform = o.enum("platform"),
        )

        /** Trims a device name to the schema's 1–100 code points. */
        fun safeName(name: String): String {
            val t = name.trim().ifEmpty { "Android phone" }
            return if (codePoints(t) <= 100) t else t.substring(0, t.offsetByCodePoints(0, 100))
        }
    }
}

/** `PairStartRequest` is exactly a `SenderIdentity`. */
typealias PairStartRequest = SenderIdentity

object PairStartRequests {
    fun decode(v: JsonValue) = SenderIdentity.read(rootObject(v, "PairStartRequest"))
}

data class PairStartResponse(val pairingId: String, val expiresInMs: Long, val pinLength: Int = 4) {
    companion object {
        fun decode(v: JsonValue): PairStartResponse {
            val o = rootObject(v, "PairStartResponse")
            val len = o.long("pinLength")
            if (len != 4L) throw CrpDecodeException("/pinLength", "must be 4")
            return PairStartResponse(o.id("pairingId"), o.long("expiresInMs", 1), 4)
        }
    }
}

sealed interface PairConfirmRequest {
    val sender: SenderIdentity
    fun toJson(): JsonObject

    data class WithPin(override val sender: SenderIdentity, val pairingId: String, val pin: String) : PairConfirmRequest {
        init {
            require(Patterns.PIN.matches(pin)) { "PIN must be 4 digits" }
        }

        override fun toJson() = JsonObject.of(*sender.fields(), "pairingId" to JsonString(pairingId), "pin" to JsonString(pin))
    }

    data class WithCode(override val sender: SenderIdentity, val code: String) : PairConfirmRequest {
        init {
            require(Patterns.CODE.matches(code)) { "Code must be 10 Crockford base32 characters" }
        }

        override fun toJson() = JsonObject.of(*sender.fields(), "code" to JsonString(code))
    }

    companion object {
        fun decode(v: JsonValue): PairConfirmRequest {
            val o = rootObject(v, "PairConfirmRequest")
            val sender = SenderIdentity.read(o)
            val hasPin = o.has("pin")
            val hasCode = o.has("code")
            return when {
                hasPin && hasCode -> o.failHere("must carry either pin or code, not both")
                hasCode -> WithCode(sender, o.string("code", pattern = Patterns.CODE))
                hasPin || o.has("pairingId") -> WithPin(sender, o.id("pairingId"), o.string("pin", pattern = Patterns.PIN))
                else -> o.failHere("must carry pairingId and pin, or code")
            }
        }
    }
}

data class PairConfirmResponse(val receiverId: String, val senderId: String, val secret: String) {
    companion object {
        fun decode(v: JsonValue): PairConfirmResponse {
            val o = rootObject(v, "PairConfirmResponse")
            return PairConfirmResponse(o.id("receiverId"), o.id("senderId"), o.string("secret", pattern = Patterns.SECRET))
        }
    }
}

// ---------------------------------------------------------------- Status

data class PlaybackError(val code: PlaybackErrorCode, val message: String, val itemId: String? = null) {
    fun toJson() = JsonObject.of("code" to JsonString(code.wire), "message" to JsonString(message), "itemId" to str(itemId))

    companion object {
        internal fun read(o: Obj) = PlaybackError(o.enum("code"), o.string("message", 0, 500), o.idOrNull("itemId"))
    }
}

data class Status(
    val seq: Long,
    val state: PlaybackState,
    val positionMs: Long,
    val durationMs: Long? = null,
    val bufferedMs: Long? = null,
    val live: Boolean? = null,
    val index: Int? = null,
    val itemId: String? = null,
    val queue: List<MediaItem>,
    val repeat: RepeatMode,
    val textTrackId: String? = null,
    val audioTrackId: String? = null,
    val volume: Double? = null,
    val controller: String? = null,
    val error: PlaybackError? = null,
    val updatedAt: Long,
    /** Changes on every receiver start; `seq` restarts with it (optional). */
    val bootId: String? = null,
) {
    val currentItem: MediaItem? get() = itemId?.let { id -> queue.firstOrNull { it.id == id } } ?: index?.let { queue.getOrNull(it) }

    fun toJson(): JsonObject = JsonObject.of(
        "seq" to JsonNumber.of(seq), "state" to JsonString(state.wire), "positionMs" to JsonNumber.of(positionMs),
        "durationMs" to (num(durationMs) ?: JsonNull), "bufferedMs" to num(bufferedMs), "live" to live?.let { JsonBool(it) },
        "index" to (num(index) ?: JsonNull), "itemId" to (str(itemId) ?: JsonNull),
        "queue" to JsonArray(queue.map { it.toJson() }), "repeat" to JsonString(repeat.wire),
        "textTrackId" to (str(textTrackId) ?: JsonNull), "audioTrackId" to (str(audioTrackId) ?: JsonNull),
        "volume" to volume?.let { JsonNumber.of(it) }, "controller" to (str(controller) ?: JsonNull),
        "error" to (error?.toJson() ?: JsonNull), "updatedAt" to JsonNumber.of(updatedAt),
        "bootId" to str(bootId),
    )

    companion object {
        fun decode(v: JsonValue) = read(rootObject(v, "Status"))

        internal fun read(o: Obj): Status {
            val state: PlaybackState = o.enum("state")
            val error = o.nullableObj("error")?.let { PlaybackError.read(it) }
            if (state == PlaybackState.ERROR && error == null) {
                throw CrpDecodeException("${o.path}/error", "is required when state is error")
            }
            return Status(
                seq = o.long("seq", 0),
                state = state,
                positionMs = o.long("positionMs", 0),
                durationMs = o.nullableLong("durationMs", 0),
                bufferedMs = o.nullableLong("bufferedMs", 0),
                live = o.boolOrNull("live"),
                index = o.nullableLong("index", 0, Int.MAX_VALUE.toLong())?.toInt(),
                itemId = o.nullableId("itemId"),
                queue = o.array("queue", 0, 200).objects().map { MediaItem.read(it) },
                repeat = o.enum("repeat"),
                textTrackId = o.nullableId("textTrackId"),
                audioTrackId = o.nullableId("audioTrackId"),
                volume = o.doubleOrNull("volume", 0.0, 1.0),
                controller = o.nullableId("controller"),
                error = error,
                updatedAt = o.long("updatedAt", 0),
                bootId = o.stringOrNull("bootId", 1, 64),
            )
        }
    }
}

// ---------------------------------------------------------------- Commands

/** One CRP command. `id` is chosen by the sender and deduplicates retries for 60 s. */
sealed class Command {
    abstract val id: String
    abstract val type: String
    protected open fun extra(): Array<Pair<String, JsonValue?>> = emptyArray()

    fun toJson(): JsonObject = JsonObject.of("id" to JsonString(id), "type" to JsonString(type), *extra())

    fun encode(): ByteArray = CrpJson.writeBytes(toJson())

    data class Load(
        override val id: String,
        val items: List<MediaItem>,
        val startIndex: Int? = null,
        val startPositionMs: Long? = null,
        val autoplay: Boolean? = null,
    ) : Command() {
        init {
            require(items.size in 1..200) { "load carries 1–200 items" }
            require(startIndex == null || startIndex >= 0) { "startIndex must be ≥ 0" }
        }

        override val type get() = "load"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>(
            "items" to JsonArray(items.map { it.toJson() }), "startIndex" to num(startIndex),
            "startPositionMs" to num(startPositionMs), "autoplay" to autoplay?.let { JsonBool(it) },
        )
    }

    data class Play(override val id: String) : Command() { override val type get() = "play" }
    data class Pause(override val id: String) : Command() { override val type get() = "pause" }
    data class Stop(override val id: String) : Command() { override val type get() = "stop" }
    data class Next(override val id: String) : Command() { override val type get() = "next" }
    data class Previous(override val id: String) : Command() { override val type get() = "previous" }

    /** Exactly one of [positionMs] (absolute) or [deltaMs] (relative). */
    data class Seek(override val id: String, val positionMs: Long? = null, val deltaMs: Long? = null) : Command() {
        init {
            require((positionMs == null) != (deltaMs == null)) { "seek takes positionMs or deltaMs, not both" }
            require(positionMs == null || positionMs >= 0) { "positionMs must be ≥ 0" }
        }

        override val type get() = "seek"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>("positionMs" to num(positionMs), "deltaMs" to num(deltaMs))
    }

    data class Jump(override val id: String, val itemId: String) : Command() {
        override val type get() = "jump"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>("itemId" to JsonString(itemId))
    }

    data class QueueAdd(override val id: String, val items: List<MediaItem>, val position: QueuePosition? = null) : Command() {
        init { require(items.size in 1..200) }
        override val type get() = "queueAdd"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>(
            "items" to JsonArray(items.map { it.toJson() }), "position" to position?.let { JsonString(it.wire) },
        )
    }

    data class QueueRemove(override val id: String, val itemIds: List<String>) : Command() {
        init { require(itemIds.isNotEmpty()) }
        override val type get() = "queueRemove"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>("itemIds" to strArr(itemIds))
    }

    data class QueueMove(override val id: String, val itemId: String, val toIndex: Int) : Command() {
        init { require(toIndex >= 0) }
        override val type get() = "queueMove"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>("itemId" to JsonString(itemId), "toIndex" to JsonNumber.of(toIndex))
    }

    data class SetRepeat(override val id: String, val mode: RepeatMode) : Command() {
        override val type get() = "setRepeat"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>("mode" to JsonString(mode.wire))
    }

    /** `trackId == null` hides subtitles; the key is always sent. */
    data class SetTextTrack(override val id: String, val trackId: String?) : Command() {
        override val type get() = "setTextTrack"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>("trackId" to (trackId?.let { JsonString(it) } ?: JsonNull))
    }

    data class SetAudioTrack(override val id: String, val trackId: String) : Command() {
        override val type get() = "setAudioTrack"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>("trackId" to JsonString(trackId))
    }

    data class SetVolume(override val id: String, val level: Double) : Command() {
        init { require(level in 0.0..1.0) { "level must be 0–1" } }
        override val type get() = "setVolume"
        override fun extra() = arrayOf<Pair<String, JsonValue?>>("level" to JsonNumber.of(level))
    }

    companion object {
        fun decode(v: JsonValue): Command {
            val o = rootObject(v, "Command")
            val id = o.id("id")
            fun items() = o.array("items", 1, 200).objects().map { MediaItem.read(it) }
            return when (val type = o.string("type")) {
                "load" -> Load(
                    id, items(), o.longOrNull("startIndex", 0)?.toInt(), o.longOrNull("startPositionMs", 0), o.boolOrNull("autoplay"),
                )
                "play" -> Play(id)
                "pause" -> Pause(id)
                "stop" -> Stop(id)
                "next" -> Next(id)
                "previous" -> Previous(id)
                "seek" -> {
                    val hasPos = o.has("positionMs")
                    val hasDelta = o.has("deltaMs")
                    if (hasPos == hasDelta) throw CrpDecodeException("", "seek needs exactly one of positionMs or deltaMs")
                    if (hasPos) Seek(id, positionMs = o.long("positionMs", 0)) else Seek(id, deltaMs = o.long("deltaMs"))
                }
                "jump" -> Jump(id, o.id("itemId"))
                "queueAdd" -> QueueAdd(id, items(), o.enumOrNull("position"))
                "queueRemove" -> QueueRemove(id, o.array("itemIds", 1).map { jv, p ->
                    val s = (jv as? JsonString)?.value ?: throw CrpDecodeException(p, "must be a string")
                    if (codePoints(s) !in 1..64 || !Patterns.ID.matches(s)) throw CrpDecodeException(p, "is not a valid id")
                    s
                })
                "queueMove" -> QueueMove(id, o.id("itemId"), o.long("toIndex", 0, Int.MAX_VALUE.toLong()).toInt())
                "setRepeat" -> SetRepeat(id, o.enum("mode"))
                "setTextTrack" -> {
                    if (!o.has("trackId")) throw CrpDecodeException("/trackId", "is required")
                    SetTextTrack(id, o.nullableId("trackId"))
                }
                "setAudioTrack" -> SetAudioTrack(id, o.id("trackId"))
                "setVolume" -> SetVolume(id, o.double("level", 0.0, 1.0))
                else -> throw CrpDecodeException("/type", "unknown command type \"$type\"")
            }
        }
    }
}

data class CommandResult(val id: String, val status: Status) {
    companion object {
        fun decode(v: JsonValue): CommandResult {
            val o = rootObject(v, "CommandResult")
            if (!o.bool("ok")) throw CrpDecodeException("/ok", "must be true")
            return CommandResult(o.id("id"), Status.read(o.obj("status")))
        }
    }
}

data class ErrorBody(val code: ErrorCode, val message: String, val field: String? = null) {
    fun toJson() = JsonObject.of(
        "error" to JsonObject.of("code" to JsonString(code.wire), "message" to JsonString(message), "field" to str(field)),
    )

    companion object {
        fun decode(v: JsonValue): ErrorBody {
            val e = rootObject(v, "ErrorBody").obj("error")
            return ErrorBody(e.enum("code"), e.string("message", 0, 500), e.stringOrNull("field", 0, 200))
        }
    }
}
