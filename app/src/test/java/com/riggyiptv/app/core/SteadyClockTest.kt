package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class SteadyClockTest {
    private val s = 1_000_000L
    private class Got(val track: Int, val raw: Long, val out: Long)

    /** Picture (track 1, 25 a second, with pictures out of order) and sound (track 2, 47 a second, [late] behind it in the stream), whose clock is [raw] at a moment of the source. */
    private fun play(seconds: Int, late: Long = 500_000L, clock: SteadyClock = SteadyClock(), raw: (Long) -> Long): List<Got> {
        val all = ArrayList<Triple<Long, Int, Long>>()                      // place in the stream, track, moment
        for (i in 0 until seconds * 25) all += Triple(i * 40_000L, 1, i * 40_000L + longArrayOf(0, 80_000, -40_000, -40_000)[i % 4])
        for (i in 0 until seconds * 47) all += Triple(i * s / 47 + late, 2, i * s / 47)
        return all.filter { it.third >= 0 }.sortedBy { it.first }.map { (_, t, at) -> val r = raw(at); Got(t, r, clock.at(t, true, r)) }
    }

    /** Each track goes forward without a gap or a step back, and picture and sound stay together. */
    private fun steady(l: List<Got>, what: String, slack: Long = 700_000L) {
        for (t in listOf(1, 2)) {
            var top = Long.MIN_VALUE
            for (g in l.filter { it.track == t }) {
                if (top != Long.MIN_VALUE) assertTrue("$what: track $t went from $top to ${g.out}", g.out > top - slack && g.out < top + slack)
                top = maxOf(top, g.out)
            }
        }
        val a = l.last { it.track == 1 }.out; val b = l.last { it.track == 2 }.out
        assertTrue("$what: picture and sound are ${abs(a - b)} apart", abs(a - b) < 1_200_000L)
    }

    @Test fun anOrdinaryChannelIsLeftAlone() {
        val c = SteadyClock()
        val l = play(120, clock = c) { it }
        assertTrue(l.all { it.out == it.raw })
        assertEquals(0, c.leaps)
    }

    @Test fun aSourceThatBeginsAgain() {
        for (late in listOf(0L, 300_000L, 700_000L, 1_500_000L)) {
            val c = SteadyClock()
            // A minute, over and over, as they are when a channel is a file that repeats.
            val l = play(400, late, c) { (it + 42 * s) % (60 * s) }
            steady(l, "a minute over and over, sound $late late", 1_700_000L)
            assertEquals("one leap a minute, late $late", 7, c.leaps)
            assertTrue("it lasts as long as it should", abs(l.last().out - l.first().out - 400 * s) < 3 * s)
        }
    }

    @Test fun aClockThatLeapsOn() {
        val c = SteadyClock()
        steady(play(60, clock = c) { if (it < 20 * s) it else if (it < 40 * s) it + 3600 * s else it + 90_000 * s }, "an hour on, and a day")
        assertEquals(2, c.leaps)
        val back = SteadyClock()
        // Out and back to where it was: the first stretch is too long ago to go on with.
        steady(play(60, clock = back) { if (it in 20 * s until 40 * s) it + 3600 * s else it }, "an hour on and back again")
    }

    @Test fun aGapInOneTrackIsAGap() {
        val c = SteadyClock()
        // No picture for eight seconds while the sound goes on: afterwards they are still together.
        val l = ArrayList<Got>()
        for (i in 0 until 60 * 47) {
            val t = i * s / 47
            l += Got(2, t, c.at(2, true, t))
            if (i % 2 == 0 && t !in 20 * s..28 * s) l += Got(1, t, c.at(1, true, t))
        }
        assertTrue(l.all { it.raw == it.out })
        assertEquals(0, c.leaps)
    }

    @Test fun picturesAndSoundThatNeverAgreed() {
        // Ten seconds apart from the first: what comes together belongs together, and it stays so.
        val c = SteadyClock()
        for (i in 0 until 3000) {
            val t = i * 40_000L
            val a = c.at(1, true, t); val b = c.at(2, true, t + 10 * s)
            assertEquals(t, a)
            assertTrue("$a and $b", abs(a - b) <= 40_000L)
        }
        assertEquals(1, c.leaps)
    }

    @Test fun aLeapBeforeTheFirstPicture() {
        // The sound begins a second before the source begins again, and the first whole picture is the first after that.
        val c = SteadyClock()
        for (i in 0 until 47) assertEquals(i * s / 47, c.at(2, true, i * s / 47))
        val first = c.at(1, true, -58 * s)
        assertTrue("the picture comes when the sound has got there: $first", first in s - 100_000L..s + 100_000L)
        for (i in 0 until 250) {
            val v = c.at(1, true, -58 * s + i * 40_000L)
            val a = c.at(2, true, -58 * s - 300_000L + i * 40_000L)
            assertTrue("$v and $a", v > 0 && a > 0 && abs(v - a) < 500_000L)
        }
        assertEquals(1, c.leaps)
    }

    @Test fun subtitlesFollowAndAnotherPlaceStartsAfresh() {
        val c = SteadyClock()
        for (i in 0 until 500) c.at(1, true, i * 40_000L)
        assertEquals(5 * s, c.at(3, false, 5 * s))
        val out = c.at(1, true, -40 * s)
        assertTrue(out in 20 * s..20 * s + 200_000L)
        assertEquals("they leap with the picture", -39 * s + (out + 40 * s), c.at(3, false, -39 * s))
        c.forget()
        assertEquals(700 * s, c.at(1, true, 700 * s))
        assertEquals(700 * s + 40_000L, c.at(1, true, 700 * s + 40_000L))
    }
}
