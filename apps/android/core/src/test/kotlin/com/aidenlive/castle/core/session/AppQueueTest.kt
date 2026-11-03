package com.aidenlive.castle.core.session

import com.aidenlive.castle.core.crp.Container
import com.aidenlive.castle.core.crp.ErrorCode
import com.aidenlive.castle.core.crp.Format
import com.aidenlive.castle.core.crp.Kind
import com.aidenlive.castle.core.crp.MediaItem
import com.aidenlive.castle.core.crp.QueuePosition
import com.aidenlive.castle.core.crp.RepeatMode
import org.junit.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertNull

class AppQueueTest {
    private fun item(id: String) = MediaItem(id, "http://h/$id.mp4", Kind.VIDEO, Format.PROGRESSIVE, Container.MP4, title = id)
    private fun ids(q: AppQueue) = q.items.map { it.id }
    private fun started(s: AppQueue.Step) = (s as AppQueue.Step.Start).item.id

    @Test
    fun loadStartsAtTheGivenIndex() {
        val q = AppQueue()
        assertEquals("b", started(q.load(listOf(item("a"), item("b"), item("c")), 1)))
        assertEquals(1, q.index)
    }

    @Test
    fun nextRunsOutUnlessRepeatAll() {
        val q = AppQueue()
        q.load(listOf(item("a"), item("b")))
        assertEquals("b", started(q.next()))
        assertEquals(AppQueue.Step.Ended, q.next())
        q.repeat = RepeatMode.ALL
        assertEquals("a", started(q.next()))
    }

    @Test
    fun repeatOneRepeatsOnlyOnNaturalEnd() {
        val q = AppQueue()
        q.load(listOf(item("a"), item("b")))
        q.repeat = RepeatMode.ONE
        assertEquals("a", started(q.onItemEnded()))
        assertEquals("b", started(q.next()))
    }

    @Test
    fun previousRestartsPastFiveSeconds() {
        val q = AppQueue()
        q.load(listOf(item("a"), item("b")), 1)
        assertEquals("b", started(q.previous(6_000)))
        assertEquals("a", started(q.previous(2_000)))
        assertEquals("a", started(q.previous(0)))
    }

    @Test
    fun jumpAndUnknownIds() {
        val q = AppQueue()
        q.load(listOf(item("a"), item("b")))
        assertEquals("b", started(q.jump("b")))
        assertEquals(ErrorCode.NOT_FOUND, assertFailsWith<QueueException> { q.jump("z") }.code)
    }

    @Test
    fun addNextAndEndWithoutInterrupting() {
        val q = AppQueue()
        q.load(listOf(item("a"), item("b")))
        assertEquals(AppQueue.Step.None, q.add(listOf(item("n")), QueuePosition.NEXT, idleOrEnded = false))
        assertEquals(AppQueue.Step.None, q.add(listOf(item("e")), QueuePosition.END, idleOrEnded = false))
        assertEquals(listOf("a", "n", "b", "e"), ids(q))
        assertEquals("a", q.current?.id)
        assertEquals(ErrorCode.CONFLICT, assertFailsWith<QueueException> { q.add(listOf(item("a")), idleOrEnded = false) }.code)
    }

    @Test
    fun addAfterEndedStartsTheNewItem() {
        val q = AppQueue()
        q.load(listOf(item("a")))
        assertEquals(AppQueue.Step.Ended, q.next())
        assertEquals("b", started(q.add(listOf(item("b")), idleOrEnded = true)))
    }

    @Test
    fun removingTheCurrentItemAdvances() {
        val q = AppQueue()
        q.load(listOf(item("a"), item("b"), item("c")), 1)
        assertEquals("c", started(q.remove(listOf("b"))))
        assertEquals(AppQueue.Step.None, q.remove(listOf("a")))
        assertEquals(0, q.index)
        assertEquals(AppQueue.Step.Stop, q.remove(listOf("c")))
        assertNull(q.index)
    }

    @Test
    fun removingTheLastCurrentItemPlaysTheNewLast() {
        val q = AppQueue()
        q.load(listOf(item("a"), item("b")), 1)
        assertEquals("a", started(q.remove(listOf("b"))))
    }

    @Test
    fun moveKeepsTheCurrentItem() {
        val q = AppQueue()
        q.load(listOf(item("a"), item("b"), item("c")), 0)
        q.move("c", 0)
        assertEquals(listOf("c", "a", "b"), ids(q))
        assertEquals(1, q.index)
        q.move("c", 99)
        assertEquals(listOf("a", "b", "c"), ids(q))
        assertEquals(0, q.index)
    }

    @Test
    fun emptyQueueIsAConflict() {
        val q = AppQueue()
        assertEquals(ErrorCode.CONFLICT, assertFailsWith<QueueException> { q.next() }.code)
        assertEquals(ErrorCode.CONFLICT, assertFailsWith<QueueException> { q.previous(0) }.code)
        assertIs<QueueException>(assertFailsWith<QueueException> { q.load(emptyList()) })
    }
}
