package com.aidenlive.castle.core.json

import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

class CrpJsonTest {
    @Test
    fun parsesAndWritesCompactly() {
        val text = """{ "a" : [1, -2.5, 3e2, true, false, null], "b": {"c": "d\n\u00e9\"\\"} }"""
        val v = CrpJson.parse(text)
        assertEquals("""{"a":[1,-2.5,3e2,true,false,null],"b":{"c":"d\né\"\\"}}""", CrpJson.write(v))
    }

    @Test
    fun keepsInsertionOrder() {
        assertEquals("""{"z":1,"a":2}""", CrpJson.write(CrpJson.parse("""{"z":1,"a":2}""")))
    }

    @Test
    fun rejectsNonStrictInput() {
        val bad = listOf(
            "", "{", "[1,]", "{\"a\":1,}", "01", "1.", ".5", "+1", "{'a':1}", "{\"a\" 1}", "[1] [2]",
            "\"tab\there\"", "{\"a\":1,\"a\":2}", "NaN", "\"\\x\"", "tru", "\"\\u12\"",
        )
        for (b in bad) assertFailsWith<JsonSyntaxException>(b) { CrpJson.parse(b) }
    }

    @Test
    fun rejectsInvalidUtf8() {
        assertFailsWith<JsonSyntaxException> { CrpJson.parse(byteArrayOf('"'.code.toByte(), 0xC3.toByte(), '"'.code.toByte())) }
    }

    @Test
    fun rejectsDeepNesting() {
        assertFailsWith<JsonSyntaxException> { CrpJson.parse("[".repeat(100) + "]".repeat(100)) }
    }

    @Test
    fun numbersExposeIntegers() {
        assertEquals(42L, JsonNumber("42").longOrNull())
        assertEquals(1000L, JsonNumber("1e3").longOrNull())
        assertEquals(5L, JsonNumber("5.0").longOrNull())
        assertNull(JsonNumber("1.5").longOrNull())
        assertNull(JsonNumber("99999999999999999999").longOrNull())
        assertEquals("0.5", JsonNumber.of(0.5).text)
        assertEquals("1", JsonNumber.of(1.0).text)
    }

    @Test
    fun escapesControlCharacters() {
        assertEquals("\"\\u0001\"", CrpJson.write(JsonString("\u0001")))
    }
}
