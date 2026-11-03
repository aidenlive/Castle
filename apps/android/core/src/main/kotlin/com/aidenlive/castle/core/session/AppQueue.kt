package com.aidenlive.castle.core.session

import com.aidenlive.castle.core.crp.ErrorCode
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.QueuePosition
import com.aidenlive.castle.core.crp.RepeatMode

/** A queue operation was refused, with the CRP error code a receiver would use. */
class QueueException(val code: ErrorCode, message: String) : Exception(message)

/**
 * The sender-held queue for adapters with no native queue (DLNA). Semantics match CRP
 * commands (crp-v1.md #6) and the reference receiver, so the UI behaves the same on every
 * receiver. Pure state: the adapter acts on the returned [Step].
 */
class AppQueue {
    sealed interface Step {
        /** Load and start this item from the beginning. */
        data class Start(val item: MediaItem, val index: Int) : Step

        /** The queue ran out (repeat off). */
        data object Ended : Step

        /** The queue is now empty: stop the renderer. */
        data object Stop : Step

        /** Nothing for the renderer to do. */
        data object None : Step
    }

    var items: List<MediaItem> = emptyList()
        private set
    var index: Int? = null
        private set
    var repeat: RepeatMode = RepeatMode.OFF

    val current: MediaItem? get() = index?.let { items.getOrNull(it) }
    val isEmpty: Boolean get() = items.isEmpty()

    fun load(newItems: List<MediaItem>, startIndex: Int = 0): Step.Start {
        if (newItems.isEmpty()) throw QueueException(ErrorCode.BAD_REQUEST, "Nothing to play.")
        if (startIndex !in newItems.indices) throw QueueException(ErrorCode.BAD_REQUEST, "startIndex is past the end of items.")
        requireUniqueIds(newItems, emptyList())
        items = newItems.toList()
        return startAt(startIndex)
    }

    /** User pressed next. Past the end: repeat all wraps, otherwise the queue ends. */
    fun next(): Step = advance(userInitiated = true)

    /** The current item finished playing on its own. */
    fun onItemEnded(): Step = advance(userInitiated = false)

    /** Restarts the current item when past 5 s or at the first item; otherwise goes back one. */
    fun previous(positionMs: Long): Step {
        if (items.isEmpty()) throw QueueException(ErrorCode.CONFLICT, "The queue is empty.")
        val i = index
        return if (i == null || positionMs > RESTART_THRESHOLD_MS || i == 0) startAt(i ?: 0) else startAt(i - 1)
    }

    fun jump(itemId: String): Step.Start {
        val i = items.indexOfFirst { it.id == itemId }
        if (i < 0) throw QueueException(ErrorCode.NOT_FOUND, "No queue item $itemId.")
        return startAt(i)
    }

    /** Adds without interrupting; starts playback if nothing is playing ([idleOrEnded]). */
    fun add(newItems: List<MediaItem>, position: QueuePosition = QueuePosition.END, idleOrEnded: Boolean): Step {
        if (newItems.isEmpty()) throw QueueException(ErrorCode.BAD_REQUEST, "Nothing to add.")
        requireUniqueIds(newItems, items)
        val i = index
        val at = if (position == QueuePosition.NEXT && i != null) i + 1 else items.size
        items = items.subList(0, at) + newItems + items.subList(at, items.size)
        return if (idleOrEnded) startAt(at) else Step.None
    }

    /** Removing the current item advances to the item now at its place. */
    fun remove(itemIds: List<String>): Step {
        for (id in itemIds) if (items.none { it.id == id }) throw QueueException(ErrorCode.NOT_FOUND, "No queue item $id.")
        val currentId = current?.id
        val oldIndex = index
        items = items.filter { it.id !in itemIds }
        if (items.isEmpty()) {
            index = null
            return Step.Stop
        }
        return if (currentId != null && currentId in itemIds) {
            startAt(minOf(oldIndex ?: 0, items.size - 1))
        } else {
            index = currentId?.let { id -> items.indexOfFirst { it.id == id } }?.takeIf { it >= 0 }
            Step.None
        }
    }

    fun move(itemId: String, toIndex: Int) {
        val from = items.indexOfFirst { it.id == itemId }
        if (from < 0) throw QueueException(ErrorCode.NOT_FOUND, "No queue item $itemId.")
        if (toIndex < 0) throw QueueException(ErrorCode.BAD_REQUEST, "toIndex must be ≥ 0.")
        val currentId = current?.id
        val list = items.toMutableList()
        val item = list.removeAt(from)
        list.add(minOf(toIndex, list.size), item)
        items = list
        index = currentId?.let { id -> items.indexOfFirst { it.id == id } }
    }

    fun clear() {
        items = emptyList()
        index = null
    }

    private fun advance(userInitiated: Boolean): Step {
        if (items.isEmpty()) throw QueueException(ErrorCode.CONFLICT, "The queue is empty.")
        val i = index
        if (repeat == RepeatMode.ONE && !userInitiated && i != null) return startAt(i)
        val next = (i ?: -1) + 1
        return when {
            next < items.size -> startAt(next)
            repeat == RepeatMode.ALL -> startAt(0)
            else -> Step.Ended
        }
    }

    private fun startAt(i: Int): Step.Start {
        index = i
        return Step.Start(items[i], i)
    }

    private fun requireUniqueIds(newItems: List<MediaItem>, existing: List<MediaItem>) {
        val seen = existing.mapTo(HashSet()) { it.id }
        for (it in newItems) if (!seen.add(it.id)) throw QueueException(ErrorCode.CONFLICT, "Item ${it.id} is already in the queue.")
    }

    companion object {
        const val RESTART_THRESHOLD_MS = 5_000L
    }
}
