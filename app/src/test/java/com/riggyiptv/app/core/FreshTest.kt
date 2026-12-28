package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FreshTest {
    private class X(val id: Int, val at: Int, val group: String = "Films")

    @Test fun `the last ones come first`() {
        val r = java.util.Random(5)
        val all = List(5_000) { X(it, 1_600_000_000 + r.nextInt(900)) }
        val got = Fresh.newest(all, added = { it.at })
        // As a plain sort does it, which keeps the provider's order for those that came together.
        assertEquals(all.sortedByDescending { it.at }.take(200).map { it.id }, got.map { it.id })
        assertEquals(200, got.size)
    }

    @Test fun `some don't say when`() {
        val all = List(100) { X(it, if (it % 2 == 0) 0 else 1_700_000_000 + it) }
        assertEquals((99 downTo 1 step 2).toList(), Fresh.newest(all, added = { it.at }).map { it.id })
        assertTrue(Fresh.newest(List(100) { X(it, 0) }, added = { it.at }).isEmpty())
        // All at once: that's when the list was made, and says nothing.
        assertTrue(Fresh.newest(List(100) { X(it, 1_700_000_000) }, added = { it.at }).isEmpty())
        assertTrue(Fresh.newest(List(20) { X(it, 1_700_000_000 + it) }, added = { it.at }).isEmpty())
        assertTrue(Fresh.newest(emptyList<X>(), added = { it.at }).isEmpty())
    }

    @Test fun `what isn't for everyone is left out`() {
        for (g in listOf("XXX", "FOR ADULTS", "VOD | Adult", "18+", "UK | 18 +", "+18 Movies", "🆇🆇🆇 | HD", "Porn", "|EN| ᴬᴰᵁᴸᵀ")) assertTrue(g, Fresh.isForAdults(g))
        for (g in listOf("Films 2018", "Kids", "118+ films", "Top 180", "VIP | SPORT", "Action", "DE | Action 2018", "Netflix", "")) assertFalse(g, Fresh.isForAdults(g))
        val all = List(100) { X(it, 1_700_000_000 + it, if (it > 50) "XXX" else "Films") }
        assertEquals(50, Fresh.newest(all, added = { it.at }) { !Fresh.isForAdults(it.group) }.first().id)
    }

    @Test fun `what was begun is found in its order`() {
        val all = List(1_000) { X(it, 0) }
        assertEquals(listOf(700, 3, 999), Fresh.pick(listOf("700", "gone", "3", "999"), all) { it.id.toString() }.map { it.id })
        assertTrue(Fresh.pick(emptyList(), all) { it.id.toString() }.isEmpty())
        assertTrue(Fresh.pick(listOf("x"), all) { it.id.toString() }.isEmpty())
    }

    @Test fun `times however they're written`() {
        fun movie(added: String) = XtreamParser.parseMovie(JsonValue.parse("""{"stream_id":1,"name":"A","added":$added}"""), "p", emptyMap())!!.added
        assertEquals(1_700_000_000, movie("\"1700000000\""))
        assertEquals(1_700_000_000, movie("1700000000"))
        for (x in listOf("\"\"", "null", "\"2024-01-01 10:00:00\"", "0", "-5", "99999999999999", "\"soon\"", "12", "[]")) assertEquals(x, 0, movie(x))
        assertEquals(1_699_000_000, XtreamParser.parseSeries(JsonValue.parse("""{"series_id":"7","name":"S","last_modified":"1699000000"}"""), "p", emptyMap())!!.added)
        // And they're among what's read of a list.
        val got = ArrayList<Int>()
        ListReader("""[{"stream_id":1,"name":"A","added":"1700000001"},{"series_id":2,"last_modified":1700000002}]""".byteInputStream(), XtreamParser.LISTED).read { v -> got += (v["added"].int() + v["last_modified"].int()) }
        assertEquals(listOf(1_700_000_001, 1_700_000_002), got)
    }
}
