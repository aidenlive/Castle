package com.aidenlive.castle.core.links

import com.aidenlive.castle.core.media.UrlResolver
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Rules beyond the shared fixtures: the caps, the file format and normaliser edge cases. */
class LinkLibraryTest {
    @Test
    fun keptQueryParametersKeepTheirTextAndOrder() {
        assertEquals("https://a.example/s?q=a+b&z=1&a=%2F", LinkNormalizer.normalize("https://a.example/s?q=a+b&utm_campaign=x&z=1&a=%2F"))
        assertEquals("https://a.example/s?flag&b=", LinkNormalizer.normalize("https://a.example/s?flag&SI=1&b="))
        assertEquals("https://a.example/s?x=1", LinkNormalizer.normalize("https://a.example/s?&x=1&&utm%5Fsource=2"))
        assertEquals("https://a.example/s", LinkNormalizer.normalize("https://a.example/s?"))
    }

    @Test
    fun normaliserFollowsTheUrlParser() {
        assertEquals("https://a.example/b/c", LinkNormalizer.normalize("https://a.example/x/../b/./c"))
        assertEquals("https://a.example/a%20b", LinkNormalizer.normalize("https://a.example/a b"))
        assertEquals("https://a.example/p", LinkNormalizer.normalize("https://user:pw@A.example/p"))
        assertEquals("https://a.example/p", LinkNormalizer.normalize("https:\\\\a.example\\p"))
        assertEquals("http://[::1]:8080/x", LinkNormalizer.normalize("http://[::1]:8080/x"))
        assertEquals("https://xn--bcher-kva.example/x", LinkNormalizer.normalize("https://bücher.example/x"))
        assertEquals("https://a.example/x", LinkNormalizer.normalize("https://a.example:/x"))
        assertNull(LinkNormalizer.normalize("https://a.example:99999/x"))
        assertEquals("https://x", LinkNormalizer.normalize("https:///x")) // as the URL parser does
        assertNull(LinkNormalizer.normalize("https://"))
        assertNull(LinkNormalizer.normalize("https://a b.example/"))
        assertNull(LinkNormalizer.normalize("javascript:alert(1)"))
        assertNull(LinkNormalizer.normalize("mailto:a@b.example"))
    }

    @Test
    fun pageTitleIsOgTitleElseTitle() {
        assertEquals("Evening news", UrlResolver.pageTitle("<head><meta property=\"og:title\" content=\"Evening news\"><title>Site</title></head>"))
        assertEquals("Tom & Jerry live", UrlResolver.pageTitle("<title>\n  Tom &amp; Jerry\n live </title>"))
        assertEquals("Site", UrlResolver.pageTitle("<meta property=\"og:title\" content=\" \"><title>Site</title>"))
        assertNull(UrlResolver.pageTitle("<p>no title</p>"))
    }

    @Test
    fun hostDropsWwwAndPort() {
        assertEquals("c.example", LinkNormalizer.host("https://www.c.example/three"))
        assertEquals("c.example", LinkNormalizer.host("https://WWW.c.example:8443/three?x#y"))
        assertEquals("www2.c.example", LinkNormalizer.host("https://www2.c.example"))
    }

    @Test
    fun favouritesStopAt500() {
        var lib = LinkLibrary()
        for (i in 1..510) lib = lib.favorite("https://f.example/$i", null, i.toLong())
        assertEquals(LinkLibrary.MAX_FAVORITES, lib.favorites.size)
        assertEquals("https://f.example/500", lib.favorites.last().url)
        assertFalse(lib.isFavorite("https://f.example/501"))
    }

    @Test
    fun renameCutsAt200AndEmptyRestoresTheSavedTitle() {
        var lib = LinkLibrary().favorite("https://a.example/x", "Page", 1)
        lib = lib.rename("https://a.example/x", "n".repeat(250))
        assertEquals(200, lib.favorites.single().title.length)
        lib = lib.rename("https://a.example/x", "")
        assertEquals("Page", lib.favorites.single().title)
        assertEquals("Page", lib.favorites.single().pageTitle)
    }

    @Test
    fun retitleChangesOnlyTheTitle() {
        var lib = LinkLibrary().visit("https://a.example/x", null, 1)
        assertEquals("a.example", lib.recents.single().title)
        lib = lib.retitle("https://a.example/x#frag", "  Page  ").retitle("https://a.example/x", " ").retitle("https://b.example/", "B")
        assertEquals(RecentLink("https://a.example/x", "Page", 1, 1), lib.recents.single())
    }

    @Test
    fun rememberSurvivesTheFile() {
        val lib = LinkLibrary().visit("https://a.example/", "A", 5).setRemember(false)
        val back = LinkLibrary.decode(lib.encode())
        assertEquals(lib, back)
        assertFalse(back.remember)
        assertEquals("https://a.example", back.recents.single().url)
    }

    @Test
    fun fileShapeIsVersion1() {
        val text = LinkLibrary().visit("https://a.example/one", "One", 7).favorite("https://a.example/one", null, 8).encode()
        assertEquals(
            """{"version":1,"remember":true,"recents":[{"url":"https://a.example/one","title":"One","visits":1,"lastVisitedAt":7}],""" +
                """"favorites":[{"url":"https://a.example/one","title":"One","pageTitle":"One","addedAt":8}]}""",
            text,
        )
    }

    @Test
    fun corruptOrUnknownFilesAreRefused() {
        for (bad in listOf("", "{", "[]", "{\"version\":2,\"recents\":[],\"favorites\":[]}", "{\"recents\":[]}", "{\"version\":1,\"recents\":{}}", "{\"version\":1,\"recents\":[1]}")) {
            assertFailsWith<LinkLibrary.FormatException>(bad) { LinkLibrary.decode(bad) }
        }
    }

    @Test
    fun decodingRenormalisesDedupesAndCaps() {
        val recents = (1..120).joinToString(",") { """{"url":"https://n.example/$it","title":"","visits":2,"lastVisitedAt":$it}""" }
        val text = """{"version":1,"recents":[{"url":"ftp://x/y","title":"x"},{"url":"HTTPS://N.example/1#a","title":"First"},$recents],"favorites":[{"url":"https://a.example/","title":"  "}]}"""
        val lib = LinkLibrary.decode(text)
        assertTrue(lib.remember)
        assertEquals(100, lib.recents.size)
        assertEquals("First", lib.recents.first().title)
        assertEquals("n.example", lib.recents[1].title)
        assertEquals("a.example", lib.favorites.single().title)
    }
}
