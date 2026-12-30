package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What comes next in a series. */
class FollowingTest {
    private fun ep(s: String, season: Int, n: Int, far: Int = 0, at: Long = 0, id: String = "$s$season$n", aside: Boolean = false) =
        WatchEntry(MediaRef("p", ContentKind.EPISODE, id), "E$n", "$s, S$season E$n", "", far * 1000L, if (far > 0) 100_000L else 0L, at, "p|SERIES|$s", aside)
    private fun film(id: String, far: Int, at: Long) = WatchEntry(MediaRef("p", ContentKind.MOVIE, id), id, positionMs = far * 1000L, durationMs = 100_000L, updatedAt = at)
    private fun channel(id: Int, at: Long) = WatchEntry(MediaRef("p", ContentKind.LIVE, "$id"), "C$id", updatedAt = at)
    private val relay = listOf(ep("Relay", 1, 1), ep("Relay", 1, 2), ep("Relay", 2, 1))
    private val key = "p|SERIES|Relay"
    /** The first of Relay is over, the second of Tide is half watched, and so is a film. */
    private val h = listOf(channel(1, 900), ep("Relay", 1, 1, 97, 800), film("dune", 40, 700), ep("Tide", 1, 2, 50, 600), ep("Tide", 1, 1, 30, 500), film("over", 98, 400), film("begun", 1, 300))
    private fun List<GoingOn>.names() = map { it.entry.title }

    @Test fun theNextOne() {
        assertEquals("what was begun, once for each series", listOf("dune", "E2"), Following.lines(h, emptyMap()).names())
        assertEquals("the next one after the one that's over isn't known yet", listOf("E1"), Following.toAsk(h, emptyMap(), 1000) { 5 }.map { it.title })
        assertTrue("a series that's gone isn't asked for", Following.toAsk(h, emptyMap(), 1000) { null }.isEmpty())
        val n = Following.answer(h[1], relay, null, 5, 1000)
        assertEquals(relay[1].ref.key, n.next?.ref?.key); assertFalse(n.isNew)
        val l = Following.lines(h, mapOf(key to n))
        assertEquals("it's in the place of the one that's over", listOf(relay[1].ref.key, h[2].ref.key, h[3].ref.key), l.map { it.entry.ref.key })
        assertEquals(listOf(GoingOn.Why.NEXT, GoingOn.Why.BEGUN, GoingOn.Why.BEGUN), l.map { it.why }); assertEquals(800L, l[0].entry.updatedAt)
        assertTrue("then there's nothing to ask", Following.toAsk(h, mapOf(key to n), 99_000_000_000) { 9 }.isEmpty())
        assertEquals("on with the next season", relay[2].ref.key, Following.answer(ep("Relay", 1, 2, 96), relay, n, 5, 1000).next?.ref?.key)
        assertEquals("one that isn't over goes on itself", GoingOn(h[3]), Following.onwards(h[3], mapOf(key to n)))
    }

    @Test fun aNewOne() {
        val last = ep("Relay", 2, 1, 99, 2000)
        var n = Following.answer(last, relay, null, 5, 2100); assertNull(n.next)
        val all = listOf(last) + h
        assertEquals("nothing more of it for now", listOf("dune", "E2"), Following.lines(all, mapOf(key to n)).names())
        assertTrue("not asked again for nothing", Following.toAsk(all, mapOf(key to n), 3000) { 5 }.isEmpty())
        assertEquals("the provider changed the series", listOf(last), Following.toAsk(all, mapOf(key to n), 3000) { 6 })
        assertTrue("it doesn't say when: not every minute", Following.toAsk(all, mapOf(key to n), 3000) { 0 }.isEmpty())
        assertEquals("but once a day", listOf(last), Following.toAsk(all, mapOf(key to n), 90_000_000) { 0 })
        n = Following.answer(last, relay, n, 6, 4000); assertNull("changed, but no more of it", n.next); assertEquals(6, n.changed)
        n = Following.answer(last, relay + ep("Relay", 2, 2), n, 7, 9000); assertTrue(n.isNew); assertEquals("E2", n.next?.title)
        val known = mapOf(key to n)
        val l = Following.lines(all, known); assertEquals(GoingOn.Why.NEW, l[0].why); assertEquals(9000L, l[0].entry.updatedAt); assertEquals(3, l.size)
        // Watched for a moment, then to its end
        val first = Following.lines(listOf(ep("Relay", 2, 2, 0, 9500)) + all, known)[0]; assertEquals("Relay22", first.entry.ref.id); assertEquals(GoingOn.Why.NEXT, first.why)
        assertTrue("one that was only looked at isn't there", Following.lines(listOf(ep("Else", 1, 1, 0, 9500)), emptyMap()).isEmpty())
        val over = ep("Relay", 2, 2, 99, 9600)
        assertTrue(Following.lines(listOf(over) + all, known).none { it.entry.parentId == key }); assertEquals(listOf(over), Following.toAsk(listOf(over) + all, known, 9700) { 7 })
        assertEquals("it's all kept", known, Codec.nextsFromJson(Codec.nextsToJson(known))); assertEquals(mapOf(key to NextUp("a")), Codec.nextsFromJson(Codec.nextsToJson(mapOf(key to NextUp("a")))))
    }

    @Test fun takenAway() {
        val n = mapOf(key to Following.answer(h[1], relay, null, 5, 1000))
        val away = h.map { if (it.ref.key == h[1].ref.key) it.copy(aside = true) else it }
        assertEquals(listOf("dune", "E2"), Following.lines(away, n).names()); assertTrue(Following.toAsk(away, emptyMap(), 1000) { 9 }.isEmpty())
        assertEquals("a film too", listOf("E2", "E2"), Following.lines(h.map { if (it.title == "dune") it.copy(aside = true) else it }, n).names())
        assertEquals(away, Codec.historyFromJson(Codec.historyToJson(away))); assertFalse(Codec.historyFromJson("""[{"ref":{"p":"p","k":"MOVIE","id":"1"},"title":"T"}]""")[0].aside)
    }

    @Test fun putInAnew() {
        val anew = listOf(ep("Relay", 1, 1, id = "901"), ep("Relay", 1, 2, id = "902"))
        assertEquals("found by season and number", "902", Following.answer(ep("Relay", 1, 1, 97), anew, null, 1, 1).next?.ref?.id)
        assertNull("not where it isn't", Following.answer(ep("Tide", 4, 4, 97), anew, null, 1, 1).next)
        assertEquals(Triple("Harbour, South", 2, 13), Following.which("Harbour, South, S2 E13")); for (s in listOf("", "The Show", "The Show, Sx E1", "The Show, S1", "2021, Sci-Fi")) assertNull(s, Following.which(s))
    }

    @Test fun zappingKeepsTheFilm() {
        val long = (0 until 100).map { channel(it, 10_000L - it) } + film("dune", 40, 1) + (0 until 300).map { film("f$it", 50, 0) }
        val kept = Following.trimmed(long)
        assertEquals("the last forty channels", 40, kept.count { it.ref.kind == ContentKind.LIVE }); assertEquals(240, kept.size); assertTrue(kept.any { it.title == "dune" })
    }

    @Test fun names() {
        for ((title, name) in listOf("EN - Signal Lost - S01E04 - Static" to "Static", "Signal Lost S1 E4" to "Episode 4", "Signal Lost - 4" to "Episode 4", "Static" to "Static", "Signal Lost: Static" to "Static", "signal lost" to "Episode 4", "4" to "Episode 4", "" to "Episode 4", "S01.E04.Static" to "Static"))
            assertEquals(title, name, Following.named(title, "Signal Lost", 4))
    }
}
