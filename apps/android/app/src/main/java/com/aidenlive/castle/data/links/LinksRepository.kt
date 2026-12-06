package com.aidenlive.castle.data.links

import com.aidenlive.castle.core.links.LinkLibrary
import com.aidenlive.castle.core.links.LinkNormalizer
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/**
 * Recent links and favourites (ADR 0014), kept on the phone in `links.json` (app storage,
 * included in the device's own backup). The rules live in `core` ([LinkLibrary]); this keeps
 * one library in memory, applies changes in the order they are asked for on one IO worker,
 * and writes each change atomically (temporary file, fsync, rename).
 *
 * A file that can't be read as a v1 library is kept beside it as `links.json.bad` and the
 * lists start empty. "Clear browser data" does not touch these lists.
 *
 * Plain JVM (java.io + coroutines), so it is tested without Android.
 */
class LinksRepository(
    private val file: File,
    scope: CoroutineScope,
    private val clock: () -> Long = System::currentTimeMillis,
    io: CoroutineDispatcher = Dispatchers.IO,
) {
    private val _library = MutableStateFlow(LinkLibrary())

    /** The lists as they are now; empty until the file has been read. */
    val library: StateFlow<LinkLibrary> = _library.asStateFlow()

    private val _loaded = MutableStateFlow(false)
    val loaded: StateFlow<Boolean> = _loaded.asStateFlow()

    private val ops = Channel<Op>(Channel.UNLIMITED)

    private sealed interface Op {
        class Change(val f: (LinkLibrary) -> LinkLibrary) : Op
        class Barrier(val done: CompletableDeferred<Unit>) : Op
    }

    init {
        scope.launch(io) {
            _library.value = load()
            _loaded.value = true
            for (op in ops) {
                when (op) {
                    is Op.Change -> {
                        val before = _library.value
                        val after = op.f(before)
                        if (after != before) {
                            _library.value = after
                            try {
                                write(after)
                            } catch (_: IOException) {
                                // Kept in memory; the next change writes the whole library again.
                            }
                        }
                    }
                    is Op.Barrier -> op.done.complete(Unit)
                }
            }
        }
    }

    private fun change(f: (LinkLibrary) -> LinkLibrary) {
        ops.trySend(Op.Change(f))
    }

    /** Suspends until every change asked for so far is applied and written. */
    suspend fun idle() {
        val done = CompletableDeferred<Unit>()
        ops.send(Op.Barrier(done))
        done.await()
    }

    /**
     * A link entered the link flow (pasted, typed, shared in, a Find video page, a tap in these
     * lists). The same link recorded again within [REPEAT_MS] (a page that reports its start
     * twice, the picker handing a page to Find video) only updates the title, so one opening
     * counts once.
     */
    fun visit(url: String, title: String? = null) {
        val at = clock()
        change { lib ->
            val n = LinkNormalizer.normalize(url) ?: return@change lib
            if (!lib.remember) return@change lib
            val top = lib.recents.firstOrNull()
            if (top != null && top.url == n && at - top.lastVisitedAt in 0L until REPEAT_MS) lib.retitle(n, title) else lib.visit(n, title, at)
        }
    }

    /** The page's title, learned after the visit was recorded. */
    fun retitle(url: String, title: String?) = change { it.retitle(url, title) }

    fun setRemember(on: Boolean) = change { it.setRemember(on) }
    fun removeRecent(url: String) = change { it.removeRecent(url) }
    fun clearRecents() = change { it.clearRecents() }
    fun favorite(url: String, title: String? = null) {
        val at = clock()
        change { it.favorite(url, title, at) }
    }
    fun unfavorite(url: String) = change { it.unfavorite(url) }

    /** Saves the link, or removes it when it is already saved. */
    fun toggleFavorite(url: String, title: String? = null) {
        val at = clock()
        change { if (it.isFavorite(url)) it.unfavorite(url) else it.favorite(url, title, at) }
    }

    fun rename(url: String, name: String) = change { it.rename(url, name) }
    fun move(url: String, to: Int) = change { it.move(url, to) }

    private fun load(): LinkLibrary {
        if (!file.exists()) return LinkLibrary()
        return try {
            LinkLibrary.decode(file.readBytes())
        } catch (_: LinkLibrary.FormatException) {
            setAside()
            LinkLibrary()
        } catch (_: IOException) {
            setAside()
            LinkLibrary()
        }
    }

    /** Keeps an unreadable file as `links.json.bad` (replacing an older one) for a bug report. */
    private fun setAside() {
        try {
            Files.move(file.toPath(), File(file.parentFile, file.name + ".bad").toPath(), StandardCopyOption.REPLACE_EXISTING)
        } catch (_: IOException) {
            file.delete()
        }
    }

    private fun write(lib: LinkLibrary) {
        file.parentFile?.mkdirs()
        val tmp = File(file.parentFile, file.name + ".tmp")
        FileOutputStream(tmp).use { out ->
            out.write(lib.encode().toByteArray(Charsets.UTF_8))
            out.flush()
            out.fd.sync()
        }
        try {
            Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        } catch (_: java.nio.file.AtomicMoveNotSupportedException) {
            Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    }

    companion object {
        const val FILE_NAME = "links.json"

        /** Within this, the same link at the top of Recent is the same opening. */
        const val REPEAT_MS = 60_000L
    }
}
