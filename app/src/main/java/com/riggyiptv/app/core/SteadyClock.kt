package com.riggyiptv.app.core

import kotlin.math.abs
import kotlin.math.max

/**
 * Keeps a stream's clock going forward. The provider's own source can begin again while a channel is watched, or give way to
 * another one, and the times in the stream then leap: back to nought, or on by hours. What follows would be passed over as
 * long gone, or waited for. Here every leap is taken out, for picture and sound alike, so that the channel just goes on.
 * All times are in microseconds.
 */
class SteadyClock {
    /** A stretch of the stream with one clock, and how far that clock is put right. */
    private class Stretch(val shift: Long) { var raw = 0L; var used = 0L; var fresh = true }
    private class Line(var on: Stretch) { var top = Long.MIN_VALUE }

    private val lines = HashMap<Int, Line>()
    private var now = Stretch(0L)
    private var before: Stretch? = null
    private var samples = 0L
    var leaps = 0; private set

    /** A new place in the stream: nothing that came before says anything about what follows. */
    fun forget() { lines.clear(); now = Stretch(0L); before = null }

    /** When something from [track] is to be shown. [steady] tracks always have something: picture and sound, not subtitles. */
    fun at(track: Int, steady: Boolean, raw: Long): Long {
        if (!steady) return raw + now.shift
        samples++
        val line = lines.getOrPut(track) { Line(now) }
        if (!near(line.on, raw)) line.on = when {
            near(now, raw) -> now
            // The other track has gone on already, and this one is still where it was; long ago that no longer counts.
            before?.let { samples - it.used < RECENT && near(it, raw) } == true -> before!!
            // The first picture may come after the leap: then it belongs with the sound that is just coming.
            else -> { leaps++; before = now; Stretch((if (line.top != Long.MIN_VALUE) line.top else lines.values.maxOf { it.top }) + STEP - raw).also { now = it } }
        }
        val s = line.on
        s.raw = raw; s.used = samples; s.fresh = false
        return (raw + s.shift).also { line.top = max(line.top, it) }
    }

    private fun near(s: Stretch, raw: Long) = s.fresh || abs(raw - s.raw) <= LEAP

    private companion object {
        /** Picture and sound of one moment can stand this far apart in a stream, and a few lost seconds are only that. */
        const val LEAP = 3_000_000L
        const val STEP = 40_000L
        /** About five seconds of picture and sound. */
        const val RECENT = 400L
    }
}
