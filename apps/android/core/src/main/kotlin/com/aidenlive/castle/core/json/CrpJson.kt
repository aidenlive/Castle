package com.aidenlive.castle.core.json

import java.math.BigDecimal

/**
 * A small, strict JSON tree. Objects keep insertion order so that encoded
 * bodies are byte-stable (request signing hashes the exact bytes sent).
 */
sealed interface JsonValue

data class JsonObject(val fields: LinkedHashMap<String, JsonValue>) : JsonValue {
    operator fun get(key: String): JsonValue? = fields[key]
    fun has(key: String): Boolean = fields.containsKey(key)
    val keys: Set<String> get() = fields.keys

    companion object {
        fun of(vararg pairs: Pair<String, JsonValue?>): JsonObject {
            val map = LinkedHashMap<String, JsonValue>()
            for ((k, v) in pairs) if (v != null) map[k] = v
            return JsonObject(map)
        }
    }
}

data class JsonArray(val items: List<JsonValue>) : JsonValue

data class JsonString(val value: String) : JsonValue

/** Keeps the literal text so integers and decimals round-trip exactly. */
data class JsonNumber(val text: String) : JsonValue {
    val decimal: BigDecimal get() = BigDecimal(text)

    /** The value as a Long when it is integral and in range, otherwise null. */
    fun longOrNull(): Long? {
        val d = decimal
        return try {
            if (d.signum() == 0) 0L else d.stripTrailingZeros().let { if (it.scale() <= 0) it.longValueExact() else null }
        } catch (_: ArithmeticException) {
            null
        }
    }

    companion object {
        fun of(v: Long) = JsonNumber(v.toString())
        fun of(v: Int) = JsonNumber(v.toString())
        fun of(v: Double): JsonNumber {
            require(v.isFinite()) { "JSON cannot carry $v" }
            val bd = BigDecimal.valueOf(v).stripTrailingZeros()
            return JsonNumber(if (bd.scale() <= 0) bd.toBigInteger().toString() else bd.toPlainString())
        }
    }
}

data class JsonBool(val value: Boolean) : JsonValue

data object JsonNull : JsonValue

class JsonSyntaxException(message: String, val offset: Int) : Exception("$message at offset $offset")

/** Strict RFC 8259 reader and a compact writer. */
object CrpJson {
    private const val MAX_DEPTH = 64

    fun parse(text: String): JsonValue {
        val p = Parser(text)
        p.skipWs()
        val v = p.value(0)
        p.skipWs()
        if (!p.atEnd()) throw JsonSyntaxException("Unexpected trailing content", p.pos)
        return v
    }

    fun parse(bytes: ByteArray): JsonValue = parse(decodeUtf8Strict(bytes))

    fun write(value: JsonValue): String = StringBuilder().also { writeTo(it, value) }.toString()

    fun writeBytes(value: JsonValue): ByteArray = write(value).toByteArray(Charsets.UTF_8)

    private fun decodeUtf8Strict(bytes: ByteArray): String {
        val decoder = Charsets.UTF_8.newDecoder()
            .onMalformedInput(java.nio.charset.CodingErrorAction.REPORT)
            .onUnmappableCharacter(java.nio.charset.CodingErrorAction.REPORT)
        return try {
            decoder.decode(java.nio.ByteBuffer.wrap(bytes)).toString()
        } catch (e: java.nio.charset.CharacterCodingException) {
            throw JsonSyntaxException("Body is not valid UTF-8", 0)
        }
    }

    private fun writeTo(sb: StringBuilder, v: JsonValue) {
        when (v) {
            is JsonObject -> {
                sb.append('{')
                var first = true
                for ((k, child) in v.fields) {
                    if (!first) sb.append(',')
                    first = false
                    writeString(sb, k)
                    sb.append(':')
                    writeTo(sb, child)
                }
                sb.append('}')
            }
            is JsonArray -> {
                sb.append('[')
                v.items.forEachIndexed { i, child ->
                    if (i > 0) sb.append(',')
                    writeTo(sb, child)
                }
                sb.append(']')
            }
            is JsonString -> writeString(sb, v.value)
            is JsonNumber -> sb.append(v.text)
            is JsonBool -> sb.append(if (v.value) "true" else "false")
            JsonNull -> sb.append("null")
        }
    }

    /** Escapes only what JSON requires; non-ASCII is written as UTF-8, like JSON.stringify. */
    private fun writeString(sb: StringBuilder, s: String) {
        sb.append('"')
        for (c in s) {
            when (c) {
                '"' -> sb.append("\\\"")
                '\\' -> sb.append("\\\\")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                '\b' -> sb.append("\\b")
                '\u000C' -> sb.append("\\f")
                else -> if (c < ' ') sb.append(String.format(java.util.Locale.ROOT, "\\u%04x", c.code)) else sb.append(c)
            }
        }
        sb.append('"')
    }

    private class Parser(val s: String) {
        var pos = 0

        fun atEnd() = pos >= s.length

        fun skipWs() {
            while (pos < s.length) {
                when (s[pos]) {
                    ' ', '\t', '\n', '\r' -> pos++
                    else -> return
                }
            }
        }

        fun fail(msg: String): Nothing = throw JsonSyntaxException(msg, pos)

        fun value(depth: Int): JsonValue {
            if (depth > MAX_DEPTH) fail("Nesting too deep")
            if (atEnd()) fail("Unexpected end of input")
            return when (val c = s[pos]) {
                '{' -> obj(depth)
                '[' -> arr(depth)
                '"' -> JsonString(str())
                't' -> literal("true", JsonBool(true))
                'f' -> literal("false", JsonBool(false))
                'n' -> literal("null", JsonNull)
                else -> if (c == '-' || c in '0'..'9') num() else fail("Unexpected character '$c'")
            }
        }

        private fun literal(word: String, v: JsonValue): JsonValue {
            if (!s.startsWith(word, pos)) fail("Invalid literal")
            pos += word.length
            return v
        }

        private fun obj(depth: Int): JsonObject {
            pos++ // {
            val map = LinkedHashMap<String, JsonValue>()
            skipWs()
            if (pos < s.length && s[pos] == '}') { pos++; return JsonObject(map) }
            while (true) {
                skipWs()
                if (atEnd() || s[pos] != '"') fail("Expected a string key")
                val key = str()
                if (map.containsKey(key)) fail("Duplicate key \"$key\"")
                skipWs()
                if (atEnd() || s[pos] != ':') fail("Expected ':'")
                pos++
                skipWs()
                map[key] = value(depth + 1)
                skipWs()
                if (atEnd()) fail("Unterminated object")
                when (s[pos]) {
                    ',' -> pos++
                    '}' -> { pos++; return JsonObject(map) }
                    else -> fail("Expected ',' or '}'")
                }
            }
        }

        private fun arr(depth: Int): JsonArray {
            pos++ // [
            val list = ArrayList<JsonValue>()
            skipWs()
            if (pos < s.length && s[pos] == ']') { pos++; return JsonArray(list) }
            while (true) {
                skipWs()
                list.add(value(depth + 1))
                skipWs()
                if (atEnd()) fail("Unterminated array")
                when (s[pos]) {
                    ',' -> pos++
                    ']' -> { pos++; return JsonArray(list) }
                    else -> fail("Expected ',' or ']'")
                }
            }
        }

        private fun str(): String {
            pos++ // opening quote
            val sb = StringBuilder()
            while (true) {
                if (atEnd()) fail("Unterminated string")
                val c = s[pos++]
                when {
                    c == '"' -> return sb.toString()
                    c == '\\' -> {
                        if (atEnd()) fail("Unterminated escape")
                        when (val e = s[pos++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (pos + 4 > s.length) fail("Short unicode escape")
                                val hex = s.substring(pos, pos + 4)
                                if (!hex.all { it in '0'..'9' || it in 'a'..'f' || it in 'A'..'F' }) fail("Bad unicode escape")
                                sb.append(hex.toInt(16).toChar())
                                pos += 4
                            }
                            else -> fail("Invalid escape '\\$e'")
                        }
                    }
                    c < ' ' -> fail("Control character in string")
                    else -> sb.append(c)
                }
            }
        }

        private fun num(): JsonNumber {
            val start = pos
            if (s[pos] == '-') pos++
            if (atEnd()) fail("Bad number")
            if (s[pos] == '0') {
                pos++
            } else if (s[pos] in '1'..'9') {
                while (pos < s.length && s[pos] in '0'..'9') pos++
            } else fail("Bad number")
            if (pos < s.length && s[pos] == '.') {
                pos++
                val d = pos
                while (pos < s.length && s[pos] in '0'..'9') pos++
                if (pos == d) fail("Bad fraction")
            }
            if (pos < s.length && (s[pos] == 'e' || s[pos] == 'E')) {
                pos++
                if (pos < s.length && (s[pos] == '+' || s[pos] == '-')) pos++
                val d = pos
                while (pos < s.length && s[pos] in '0'..'9') pos++
                if (pos == d) fail("Bad exponent")
            }
            return JsonNumber(s.substring(start, pos))
        }
    }
}
