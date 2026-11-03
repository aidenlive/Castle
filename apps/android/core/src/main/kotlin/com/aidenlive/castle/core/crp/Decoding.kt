package com.aidenlive.castle.core.crp

import com.aidenlive.castle.core.json.JsonArray
import com.aidenlive.castle.core.json.JsonBool
import com.aidenlive.castle.core.json.JsonNull
import com.aidenlive.castle.core.json.JsonNumber
import com.aidenlive.castle.core.json.JsonObject
import com.aidenlive.castle.core.json.JsonString
import com.aidenlive.castle.core.json.JsonValue

/** A message failed the CRP v1 schema. [path] is a JSON-pointer-like location. */
class CrpDecodeException(val path: String, val reason: String) : Exception("$path: $reason")

/** Enumerations carried on the wire. Each knows its wire name; unknown names are rejected. */
interface WireEnum {
    val wire: String
}

internal inline fun <reified E> wireValueOf(name: String): E? where E : Enum<E>, E : WireEnum =
    enumValues<E>().firstOrNull { it.wire == name }

/** Shared patterns from the schema's `$defs`. */
internal object Patterns {
    val ID = Regex("^[A-Za-z0-9._:-]+$")
    val URL = Regex("^https?://")
    val APP_VERSION = Regex("^\\d+\\.\\d+\\.\\d+")
    val PIN = Regex("^[0-9]{4}$")
    val CODE = Regex("^[0-9A-HJKMNP-TV-Z]{10}$")
    val SECRET = Regex("^[A-Za-z0-9_-]{43}$")
}

internal fun codePoints(s: String) = s.codePointCount(0, s.length)

/** Cursor over a JSON object that records the path for error messages. */
internal class Obj(private val o: JsonObject, val path: String) {
    fun has(key: String) = o.has(key)

    private fun fail(key: String?, reason: String): Nothing =
        throw CrpDecodeException(if (key == null) path else "$path/$key", reason)

    private fun req(key: String): JsonValue = o[key] ?: fail(key, "is required")

    fun string(key: String, min: Int = 0, max: Int = Int.MAX_VALUE, pattern: Regex? = null): String {
        val v = req(key) as? JsonString ?: fail(key, "must be a string")
        return checkString(key, v.value, min, max, pattern)
    }

    fun stringOrNull(key: String, min: Int = 0, max: Int = Int.MAX_VALUE, pattern: Regex? = null): String? {
        val v = o[key] ?: return null
        val s = v as? JsonString ?: fail(key, "must be a string")
        return checkString(key, s.value, min, max, pattern)
    }

    /** Present-and-null and absent both read as null; a non-null value is validated. */
    fun nullableString(key: String, min: Int = 0, max: Int = Int.MAX_VALUE, pattern: Regex? = null): String? {
        val v = o[key] ?: return null
        if (v == JsonNull) return null
        val s = v as? JsonString ?: fail(key, "must be a string or null")
        return checkString(key, s.value, min, max, pattern)
    }

    private fun checkString(key: String, s: String, min: Int, max: Int, pattern: Regex?): String {
        val n = codePoints(s)
        if (n < min) fail(key, "is shorter than $min")
        if (n > max) fail(key, "is longer than $max")
        if (pattern != null && !pattern.containsMatchIn(s)) fail(key, "does not match ${pattern.pattern}")
        return s
    }

    fun id(key: String) = string(key, 1, 64, Patterns.ID)
    fun idOrNull(key: String) = stringOrNull(key, 1, 64, Patterns.ID)
    fun nullableId(key: String) = nullableString(key, 1, 64, Patterns.ID)
    fun url(key: String) = string(key, 0, 2048, Patterns.URL)
    fun urlOrNull(key: String) = stringOrNull(key, 0, 2048, Patterns.URL)

    fun long(key: String, min: Long = Long.MIN_VALUE, max: Long = Long.MAX_VALUE): Long =
        checkLong(key, req(key), min, max)

    fun longOrNull(key: String, min: Long = Long.MIN_VALUE, max: Long = Long.MAX_VALUE): Long? {
        val v = o[key] ?: return null
        return checkLong(key, v, min, max)
    }

    fun nullableLong(key: String, min: Long = Long.MIN_VALUE, max: Long = Long.MAX_VALUE): Long? {
        val v = o[key] ?: return null
        if (v == JsonNull) return null
        return checkLong(key, v, min, max)
    }

    private fun checkLong(key: String, v: JsonValue, min: Long, max: Long): Long {
        val n = (v as? JsonNumber)?.longOrNull() ?: fail(key, "must be an integer")
        if (n < min) fail(key, "must be at least $min")
        if (n > max) fail(key, "must be at most $max")
        return n
    }

    fun double(key: String, min: Double, max: Double): Double = checkDouble(key, req(key), min, max)

    fun doubleOrNull(key: String, min: Double, max: Double): Double? {
        val v = o[key] ?: return null
        return checkDouble(key, v, min, max)
    }

    private fun checkDouble(key: String, v: JsonValue, min: Double, max: Double): Double {
        val n = (v as? JsonNumber)?.decimal?.toDouble() ?: fail(key, "must be a number")
        if (n < min || n > max) fail(key, "must be between $min and $max")
        return n
    }

    fun bool(key: String): Boolean = (req(key) as? JsonBool)?.value ?: fail(key, "must be a boolean")

    fun boolOrNull(key: String): Boolean? {
        val v = o[key] ?: return null
        return (v as? JsonBool)?.value ?: fail(key, "must be a boolean")
    }

    fun obj(key: String): Obj = Obj(req(key) as? JsonObject ?: fail(key, "must be an object"), "$path/$key")

    fun objOrNull(key: String): Obj? {
        val v = o[key] ?: return null
        return Obj(v as? JsonObject ?: fail(key, "must be an object"), "$path/$key")
    }

    /** For `oneOf: [X, null]` fields. */
    fun nullableObj(key: String): Obj? {
        val v = o[key] ?: return null
        if (v == JsonNull) return null
        return Obj(v as? JsonObject ?: fail(key, "must be an object or null"), "$path/$key")
    }

    fun array(key: String, minItems: Int = 0, maxItems: Int = Int.MAX_VALUE): Arr = checkArray(key, req(key), minItems, maxItems)

    fun arrayOrNull(key: String, minItems: Int = 0, maxItems: Int = Int.MAX_VALUE): Arr? {
        val v = o[key] ?: return null
        return checkArray(key, v, minItems, maxItems)
    }

    private fun checkArray(key: String, v: JsonValue, minItems: Int, maxItems: Int): Arr {
        val a = v as? JsonArray ?: fail(key, "must be an array")
        if (a.items.size < minItems) fail(key, "must have at least $minItems items")
        if (a.items.size > maxItems) fail(key, "must have at most $maxItems items")
        return Arr(a, "$path/$key")
    }

    inline fun <reified E> enum(key: String): E where E : Enum<E>, E : WireEnum {
        val s = string(key)
        return wireValueOf<E>(s) ?: throw CrpDecodeException("$path/$key", "unknown value \"$s\"")
    }

    inline fun <reified E> enumOrNull(key: String): E? where E : Enum<E>, E : WireEnum {
        val s = stringOrNull(key) ?: return null
        return wireValueOf<E>(s) ?: throw CrpDecodeException("$path/$key", "unknown value \"$s\"")
    }

    fun constString(key: String, expected: String) {
        if (string(key) != expected) fail(key, "must be \"$expected\"")
    }

    fun rawObject(key: String): JsonObject? = o[key] as? JsonObject
    fun keys(): Set<String> = o.keys

    fun failHere(reason: String): Nothing = fail(null, reason)
}

internal class Arr(private val a: JsonArray, val path: String) {
    val size get() = a.items.size

    fun <T> map(block: (JsonValue, String) -> T): List<T> = a.items.mapIndexed { i, v -> block(v, "$path/$i") }

    fun objects(): List<Obj> = map { v, p -> Obj(v as? JsonObject ?: throw CrpDecodeException(p, "must be an object"), p) }

    fun strings(): List<String> = map { v, p -> (v as? JsonString)?.value ?: throw CrpDecodeException(p, "must be a string") }

    inline fun <reified E> enums(unique: Boolean = true): List<E> where E : Enum<E>, E : WireEnum {
        val list = map { v, p ->
            val s = (v as? JsonString)?.value ?: throw CrpDecodeException(p, "must be a string")
            wireValueOf<E>(s) ?: throw CrpDecodeException(p, "unknown value \"$s\"")
        }
        if (unique && list.toSet().size != list.size) throw CrpDecodeException(path, "items must be unique")
        return list
    }

    fun uniqueStrings(): List<String> {
        val list = strings()
        if (list.toSet().size != list.size) throw CrpDecodeException(path, "items must be unique")
        return list
    }
}

internal fun rootObject(v: JsonValue, type: String): Obj =
    Obj(v as? JsonObject ?: throw CrpDecodeException("", "$type must be a JSON object"), "")
