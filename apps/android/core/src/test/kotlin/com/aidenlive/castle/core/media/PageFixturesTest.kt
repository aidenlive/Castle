package com.aidenlive.castle.core.media

import com.aidenlive.castle.core.Fixtures
import com.aidenlive.castle.core.json.CrpJson
import com.aidenlive.castle.core.json.JsonArray
import com.aidenlive.castle.core.json.JsonBool
import com.aidenlive.castle.core.json.JsonNull
import com.aidenlive.castle.core.json.JsonObject
import com.aidenlive.castle.core.json.JsonString
import org.junit.Test
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

/** Every case in packages/contracts/fixtures/pages/cases.json (the cross-platform contract). */
class PageFixturesTest {
    private val dir = File(Fixtures.dir, "pages")
    private val cases = CrpJson.parse(File(dir, "cases.json").readText()) as JsonObject

    private fun JsonObject.s(k: String) = (this[k] as JsonString).value
    private fun list(k: String) = (cases[k] as JsonArray).items.map { it as JsonObject }

    private fun describe(r: Resolution): String = when (r) {
        is Resolution.Found -> "media " + r.finds.map { listOf(it.url, it.format.wire, it.container?.wire, it.kind.wire) }
        is Resolution.NeedsBrowser -> "needsBrowser"
        is Resolution.ProtectedSite -> "protectedSite ${r.site.name}"
        else -> r.toString()
    }

    @Test
    fun everyPageCase() {
        val failures = ArrayList<String>()
        val pages = list("pages")
        for (c in pages) {
            val name = c.s("name")
            val html = File(dir, c.s("file")).readText()
            val r = UrlResolver.fromHtml(c.s("url"), html)
            val expect = c["expect"] as JsonObject
            val ok = when {
                expect.has("media") -> {
                    val want = (expect["media"] as JsonArray).items.map {
                        val o = it as JsonObject
                        listOf(o.s("url"), o.s("format"), (o["container"] as? JsonString)?.value, o.s("kind"))
                    }
                    r is Resolution.Found && r.finds.map { listOf(it.url, it.format.wire, it.container?.wire, it.kind.wire) } == want
                }
                expect.has("needsBrowser") -> r is Resolution.NeedsBrowser
                expect.has("protectedSite") -> r is Resolution.ProtectedSite && r.site.name == expect.s("protectedSite")
                else -> false
            }
            if (!ok) failures += "$name: expected ${CrpJson.write(expect)}, got ${describe(r)}"
        }
        if (failures.isNotEmpty()) fail(failures.joinToString("\n"))
        assertTrue(pages.size >= 20, "page cases: ${pages.size}")
    }

    @Test
    fun everyManifestCase() {
        val failures = ArrayList<String>()
        for (c in list("manifests")) {
            val text = File(dir, c.s("file")).readText()
            val want = ((c["expect"] as JsonObject)["drm"] as JsonBool).value
            if (ManifestInspector.isProtected(text) != want) failures += "${c.s("name")}: expected drm=$want"
        }
        if (failures.isNotEmpty()) fail(failures.joinToString("\n"))
    }

    @Test
    fun everyProtectedHostCase() {
        for (c in list("protectedHosts")) {
            val want = (c["site"] as? JsonString)?.value
            assertEquals(want, ProtectedSites.match(c.s("url"))?.name, c.s("url"))
            if (c["site"] !is JsonNull && want != null) {
                val r = UrlResolver.fromUrl(c.s("url"))
                assertTrue(r is Resolution.ProtectedSite && r.message.startsWith("$want plays only in its own app."), c.s("url"))
            }
        }
    }

    @Test
    fun everyFixtureFileHasACase() {
        val referenced = (list("pages") + list("manifests")).map { it.s("file") }.toSet()
        val files = dir.walkTopDown().filter { it.isFile && (it.extension in setOf("html", "m3u8", "mpd")) }.map { it.relativeTo(dir).path.replace(File.separatorChar, '/') }.toSet()
        assertEquals(files, referenced)
    }
}
