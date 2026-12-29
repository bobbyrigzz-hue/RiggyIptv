package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CushionTest {
    /** Plays for five minutes over a line that brings [pace] of what it needs, with [store] of it there at the beginning. How long it played each time. */
    private fun play(pace: Double, store: Double, old: Boolean = false): List<Double> {
        val c = Cushion()
        val runs = ArrayList<Double>()
        var have = store
        var t = 0.0
        var since = 0.0
        var plays = true
        while (t < 300) {
            t += 0.01
            have += 0.01 * pace
            if (plays) { have -= 0.01; if (have <= 0) { plays = false; runs += t - since } }
            else if (if (old) have >= 2.5 else c.enough((t * 1000).toLong(), (have * 1000).toLong())) { plays = true; since = t }
        }
        return runs
    }

    @Test fun aSlowLineStopsSeldom() {
        for (pace in listOf(0.9, 0.75, 0.5)) {
            val now = play(pace, 2.0)
            val before = play(pace, 2.0, old = true)
            println("$pace: ${now.size} stops, played for ${now.map { it.toInt() }} s; before: ${before.size}")
            assertTrue("$pace: ${now.size} stops, before ${before.size}", now.size <= before.size * 0.6 + 1)
        }
    }

    @Test fun itGathersMoreWhenItStopsAgainSoon() {
        val c = Cushion()
        assertTrue(!c.enough(0, 2_400) && c.enough(20, 2_500))
        assertTrue(!c.enough(10_000, 2_600) && c.enough(10_020, 4_000))
        assertTrue(!c.enough(30_000, 6_400) && c.enough(30_020, 6_500))
        assertEquals(6_500L, c.needs)
        // A minute and a half without a stop: as in the beginning.
        assertTrue(!c.enough(200_000, 2_400) && c.enough(200_020, 2_500))
    }

    @Test fun itDoesNotWaitForEver() {
        val c = Cushion()
        c.enough(0, 0); c.enough(5_000, 0); c.enough(10_000, 0); c.enough(15_000, 0)
        var t = 20_000L
        while (!c.enough(t, 2_600)) t += 10
        assertTrue("${t - 20_000}", t - 20_000 in 15_000..15_100)
    }
}
