package com.aidenlive.castle.data.links

import com.aidenlive.castle.core.links.LinkLibrary
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Test
import java.io.File
import java.nio.file.Files
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** links.json on disk (ADR 0014): atomic writes, reload, corrupt files set aside. Plain JVM. */
class LinksRepositoryTest {
    private val dir: File = Files.createTempDirectory("links").toFile()
    private val file = File(dir, LinksRepository.FILE_NAME)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var now = 1_000_000L

    private fun repo() = LinksRepository(file, scope, clock = { now }, io = Dispatchers.Default)

    @After
    fun tearDown() {
        scope.cancel()
        dir.deleteRecursively()
    }

    @Test
    fun changesAreWrittenAndReadBack() = runBlocking {
        val r = repo()
        r.visit("https://a.example/one", "One")
        now += 60_000
        r.visit("https://b.example/two")
        r.favorite("https://b.example/two", "Two")
        r.rename("https://b.example/two", "Mine")
        r.setRemember(false)
        r.idle()
        assertTrue(file.exists())
        assertFalse(File(dir, "links.json.tmp").exists())

        val again = repo()
        again.idle()
        val lib = again.library.value
        assertEquals(listOf("https://b.example/two", "https://a.example/one"), lib.recents.map { it.url })
        assertEquals("Mine", lib.favorites.single().title)
        assertEquals("Two", lib.favorites.single().pageTitle)
        assertFalse(lib.remember)
    }

    @Test
    fun theSameOpeningCountsOnce() = runBlocking {
        val r = repo()
        r.visit("https://a.example/page")
        now += 2_000
        r.visit("https://a.example/page#top", "The page")
        r.idle()
        val one = r.library.value.recents.single()
        assertEquals(1, one.visits)
        assertEquals("The page", one.title)
        now += LinksRepository.REPEAT_MS
        r.visit("https://a.example/page")
        r.idle()
        assertEquals(2, r.library.value.recents.single().visits)
    }

    @Test
    fun aCorruptFileIsSetAsideAndTheListsStartEmpty() = runBlocking {
        file.writeText("{\"version\":1,\"recents\":")
        val r = repo()
        r.idle()
        assertTrue(r.loaded.value)
        assertEquals(LinkLibrary(), r.library.value)
        assertEquals("{\"version\":1,\"recents\":", File(dir, "links.json.bad").readText())
        assertFalse(file.exists())
        r.visit("https://a.example/")
        r.idle()
        assertEquals("https://a.example", LinkLibrary.decode(file.readText()).recents.single().url)
    }

    @Test
    fun anUnknownVersionIsSetAside() = runBlocking {
        file.writeText("{\"version\":9}")
        val r = repo()
        r.idle()
        assertEquals(LinkLibrary(), r.library.value)
        assertTrue(File(dir, "links.json.bad").exists())
    }

    @Test
    fun toggleFavoriteSavesThenRemoves() = runBlocking {
        val r = repo()
        r.toggleFavorite("https://a.example/x", "X")
        r.idle()
        assertTrue(r.library.value.isFavorite("https://a.example/x"))
        r.toggleFavorite("https://a.example/x")
        r.idle()
        assertFalse(r.library.value.isFavorite("https://a.example/x"))
    }
}
