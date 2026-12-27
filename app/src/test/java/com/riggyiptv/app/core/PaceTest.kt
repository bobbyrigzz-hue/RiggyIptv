package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

class PaceTest {
    private fun measured(fps: Double, tick: Long = 11, leftOut: Double = 0.0, seconds: Int = 12): List<Float> {
        val m = PaceMeter(); val r = Random(7); val out = ArrayList<Float>()
        for (i in 0 until (fps * seconds).toInt()) {
            if (r.nextDouble() < leftOut) continue
            val t = 5_000_000L + (i * 1_000_000.0 / fps).toLong() / tick * tick
            m.add(t).let { if (it > 0) out += it }
        }
        return out
    }

    @Test fun knowsTheUsualOnes() {
        for (fps in listOf(23.976, 24.0, 25.0, 29.97, 30.0, 50.0, 59.94, 60.0)) {
            val all = measured(fps)
            assertTrue("$fps: $all", all.size >= 3 && all.all { it == fps.toFloat() })
        }
        // Times written in whole thousandths, as in films (.mkv).
        for (fps in listOf(23.976, 25.0, 29.97, 50.0)) for (x in measured(fps, tick = 1000)) assertEquals(fps, x.toDouble(), fps * 0.0045)
        // Some pictures are left out.
        assertTrue(measured(50.0, leftOut = 0.1).all { it == 50f }); assertTrue(measured(25.0, leftOut = 0.1).isNotEmpty())
    }

    @Test fun saysNothingWhenItIsNotSure() {
        assertTrue(measured(13.0).isEmpty()); assertTrue(measured(4.0).isEmpty())
        val m = PaceMeter(); val r = Random(3); var t = 0L
        repeat(1000) { t += r.nextLong(5_000, 90_000); assertEquals(0f, m.add(t)) }
        // Begins again after a skip.
        val s = PaceMeter(); t = 0
        repeat(40) { t += 40_000; assertEquals(0f, s.add(t)) }
        t += 5_000_000; assertEquals(0f, s.add(t))
        repeat(39) { t += 20_000; assertEquals(0f, s.add(t)) }
        t += 20_000; assertEquals(50f, s.add(t))
    }

    private val hd = TvMode(1, 1920, 1080, 60f)
    private val tv = listOf(hd, TvMode(2, 1920, 1080, 59.94f), TvMode(3, 1920, 1080, 50f), TvMode(4, 1920, 1080, 25f), TvMode(5, 1920, 1080, 24f), TvMode(6, 1920, 1080, 23.976f),
        TvMode(7, 3840, 2160, 50f), TvMode(8, 3840, 2160, 60f), TvMode(9, 1280, 720, 50f))

    @Test fun choosesTheRightSpeed() {
        assertEquals(3, Pace.choose(25f, hd, tv)?.id); assertEquals(3, Pace.choose(50f, hd, tv)?.id)
        // What it has is as good.
        assertNull(Pace.choose(30f, hd, tv)); assertNull(Pace.choose(29.97f, hd, tv)); assertNull(Pace.choose(59.94f, hd, tv)); assertNull(Pace.choose(60f, hd, tv))
        // Films: slow, because there's nothing else.
        assertEquals(6, Pace.choose(23.976f, hd, tv)?.id); assertEquals(5, Pace.choose(24f, hd, tv)?.id); assertTrue(Pace.isSlow(24f)); assertFalse(Pace.isSlow(47.952f))
        assertEquals(120f, Pace.choose(24f, hd, tv + TvMode(10, 1920, 1080, 120f))?.hz)
        assertEquals(47.952f, Pace.choose(23.976f, hd, tv + TvMode(10, 1920, 1080, 120f) + TvMode(11, 1920, 1080, 47.952f))?.hz)
        // Back from 50.
        assertEquals(1, Pace.choose(30f, tv[2], tv)?.id); assertEquals(2, Pace.choose(29.97f, tv[2], tv)?.id); assertNull(Pace.choose(25f, tv[2], tv))
        // Never another size.
        assertNull(Pace.choose(25f, TvMode(1, 1280, 720, 60f), listOf(TvMode(1, 1280, 720, 60f)) + tv.drop(1).filter { it.width != 1280 }))
        assertEquals(7, Pace.choose(25f, tv[7], tv)?.id)
        assertNull(Pace.choose(0f, hd, tv)); assertNull(Pace.choose(25f, hd, listOf(hd)))
        assertTrue(Pace.hasChoice(hd, tv)); assertFalse(Pace.hasChoice(hd, listOf(hd, tv[1], tv[6].copy(width = 1))))
    }
}
