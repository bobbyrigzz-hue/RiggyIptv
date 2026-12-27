package com.riggyiptv.app.core

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt

/** How many pictures a second a channel or a film has, from when each of them is due. */
class PaceMeter {
    private val steps = LongArray(SEEN)
    private var n = 0
    private var last = Long.MIN_VALUE

    fun begin() { n = 0; last = Long.MIN_VALUE }

    /** One more picture. Answers every couple of seconds, once it's sure; 0 until then. */
    fun add(timeUs: Long): Float {
        val step = timeUs - last
        val first = last == Long.MIN_VALUE
        last = timeUs
        if (first) return 0f
        // The time leapt: another stream, or a skip.
        if (step <= 0 || step > 200_000) { n = 0; return 0f }
        steps[n++] = step
        if (n < SEEN) return 0f
        n = 0
        return of(steps)
    }

    companion object {
        private const val SEEN = 40
        private val KNOWN = floatArrayOf(23.976f, 24f, 25f, 29.97f, 30f, 47.952f, 48f, 50f, 59.94f, 60f, 100f, 119.88f, 120f)

        /** Pictures that were left out make a step twice as long, so what most of them say counts. */
        fun of(steps: LongArray): Float {
            val middle = steps.sortedArray()[steps.size / 2]
            var sum = 0L
            var count = 0
            for (s in steps) if (abs(s - middle) <= max(1_500L, middle / 12)) { sum += s; count++ }
            if (count < steps.size * 2 / 3) return 0f
            val fps = 1_000_000f * count / sum
            val near = KNOWN.minBy { abs(it - fps) }
            return if (abs(near - fps) < near * 0.004f) near else 0f
        }
    }
}

/** What a TV can be switched to: a size, and how many pictures a second. */
data class TvMode(val id: Int, val width: Int, val height: Int, val hz: Float)

object Pace {
    /** Every picture is on the screen for as long as every other one. Within half a percent nobody sees it. */
    fun fits(fps: Float, hz: Float): Boolean = off(fps, hz) < 0.005f

    /** How far the TV's speed is from a multiple of the picture's, as a part of it. */
    private fun off(fps: Float, hz: Float): Float = abs(hz - (hz / fps).roundToInt().coerceAtLeast(1) * fps) / hz

    /**
     * What the TV should be switched to for [fps] pictures a second; null when it's fine as it is, or has nothing better.
     * The size never changes. The app's own pages move at the TV's speed too, so a slow one is only taken when there's no other.
     */
    fun choose(fps: Float, now: TvMode, all: List<TvMode>): TvMode? {
        if (fps <= 0f || now.hz <= 0f || fits(fps, now.hz)) return null
        val good = all.filter { it.width == now.width && it.height == now.height && fits(fps, it.hz) }
        return good.filter { !isSlow(it.hz) }.ifEmpty { good }.minWithOrNull(compareBy({ (off(fps, it.hz) * 1000).roundToInt() }, { it.hz }))
    }

    /** Too slow for the app's own pages. */
    fun isSlow(hz: Float) = hz < 47f

    /** Whether this TV has other speeds at its size, so there's anything to choose from. */
    fun hasChoice(now: TvMode, all: List<TvMode>) = all.any { it.width == now.width && it.height == now.height && abs(it.hz - now.hz) > 1f }
}
