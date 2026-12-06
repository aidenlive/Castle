package com.aidenlive.castle.core.links

import com.aidenlive.castle.core.Fixtures
import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonArray
import com.aidenlive.castle.core.json.JsonBool
import com.aidenlive.castle.core.json.JsonNull
import com.aidenlive.castle.core.json.JsonNumber
import com.aidenlive.castle.core.json.JsonObject
import com.aidenlive.castle.core.json.JsonString
import com.aidenlive.castle.core.json.JsonValue
import org.junit.Test
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

/** Every case in packages/contracts/fixtures/links/ (ADR 0014), the same cases iOS runs. */
class LinkFixturesTest {
    private val dir = File(Fixtures.dir, "links")
    private fun cases(name: String) = ((CrpJson.parse(File(dir, name).readBytes()) as JsonObject)["cases"] as JsonArray).items.map { it as JsonObject }

    private fun JsonObject.s(k: String): String? = (this[k] as? JsonString)?.value
    private fun JsonObject.n(k: String): Long? = (this[k] as? JsonNumber)?.longOrNull()

    @Test
    fun everyNormalizeCase() {
        val failures = ArrayList<String>()
        val all = cases("normalize.json")
        for (c in all) {
            val input = c.s("input")
            val want = when (val o = c["output"]) {
                is JsonString -> o.value
                JsonNull, null -> null
                else -> error("bad output in fixture")
            }
            val got = LinkNormalizer.normalize(input)
            if (got != want) failures += "${CrpJson.write(c["input"]!!)}: expected $want, got $got"
        }
        if (failures.isNotEmpty()) fail(failures.joinToString("\n"))
        assertTrue(all.size >= 13, "normalize cases: ${all.size}")
    }

    private fun apply(lib: LinkLibrary, o: JsonObject): LinkLibrary = when (val op = o.s("op")) {
        "visit" -> lib.visit(o.s("url")!!, o.s("title"), o.n("at")!!)
        "setRemember" -> lib.setRemember((o["on"] as JsonBool).value)
        "removeRecent" -> lib.removeRecent(o.s("url")!!)
        "clearRecents" -> lib.clearRecents()
        "favorite" -> lib.favorite(o.s("url")!!, o.s("title"), o.n("at")!!)
        "unfavorite" -> lib.unfavorite(o.s("url")!!)
        "rename" -> lib.rename(o.s("url")!!, o.s("name")!!)
        "move" -> lib.move(o.s("url")!!, o.n("to")!!.toInt())
        else -> error("unknown op $op")
    }

    private fun field(entry: Any, k: String): Any? = when (entry) {
        is RecentLink -> when (k) {
            "url" -> entry.url; "title" -> entry.title; "visits" -> entry.visits.toLong(); "lastVisitedAt" -> entry.lastVisitedAt
            else -> error("unknown recent field $k")
        }
        is FavoriteLink -> when (k) {
            "url" -> entry.url; "title" -> entry.title; "pageTitle" -> entry.pageTitle; "addedAt" -> entry.addedAt
            else -> error("unknown favourite field $k")
        }
        else -> error("unknown entry")
    }

    private fun want(v: JsonValue, k: String): Any? = when (v) {
        is JsonString -> if (k == "url") LinkNormalizer.normalize(v.value) else v.value
        is JsonNumber -> v.longOrNull()
        else -> error("unexpected expect value $v")
    }

    private fun compare(label: String, actual: List<Any>, wanted: JsonArray, problems: MutableList<String>) {
        if (actual.size != wanted.items.size) {
            problems += "$label: ${actual.size} entries ${actual.map { field(it, "url") }}, expected ${wanted.items.size}"
            return
        }
        wanted.items.forEachIndexed { i, w ->
            for ((k, v) in (w as JsonObject).fields) {
                val got = field(actual[i], k)
                val exp = want(v, k)
                if (got != exp) problems += "$label[$i].$k: expected $exp, got $got"
            }
        }
    }

    @Test
    fun everyOperationsCase() {
        val failures = ArrayList<String>()
        val all = cases("operations.json")
        for (c in all) {
            val name = c.s("name")
            var lib = LinkLibrary()
            for (op in (c["ops"] as JsonArray).items) lib = apply(lib, op as JsonObject)
            val e = c["expect"] as JsonObject
            val problems = ArrayList<String>()
            (e["recents"] as? JsonArray)?.let { compare("recents", lib.recents, it, problems) }
            (e["favorites"] as? JsonArray)?.let { compare("favorites", lib.favorites, it, problems) }
            e.n("recentsCount")?.let { if (lib.recents.size.toLong() != it) problems += "recentsCount: expected $it, got ${lib.recents.size}" }
            e.s("recentsFirst")?.let { if (lib.recents.firstOrNull()?.url != it) problems += "recentsFirst: expected $it, got ${lib.recents.firstOrNull()?.url}" }
            e.s("recentsLast")?.let { if (lib.recents.lastOrNull()?.url != it) problems += "recentsLast: expected $it, got ${lib.recents.lastOrNull()?.url}" }
            (e["isFavorite"] as? JsonObject)?.fields?.forEach { (u, v) ->
                if (lib.isFavorite(u) != (v as JsonBool).value) problems += "isFavorite($u): expected ${v.value}"
            }
            // Every case must survive the file: links.json round-trips to the same library.
            val reread = LinkLibrary.decode(lib.encode())
            if (reread != lib) problems += "links.json round trip changed the library"
            if (problems.isNotEmpty()) failures += "$name:\n  " + problems.joinToString("\n  ")
        }
        if (failures.isNotEmpty()) fail(failures.joinToString("\n"))
        assertTrue(all.size >= 18, "operations cases: ${all.size}")
    }
}
