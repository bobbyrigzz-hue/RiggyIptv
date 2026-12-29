package com.riggyiptv.app.core

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.tan

/**
 * Makes loud and quiet channels equally loud.
 *
 * It measures how loud the sound has been lately, the way broadcasters do (ITU-R BS.1770, in which a hum counts for less than
 * a voice), and turns it up or down so slowly that nobody hears it happen: down within a second or two when something much
 * louder begins, up over several. Pauses don't count, or each would be followed by a shout.
 *
 * Give it a few thousandths of a second at a time; it answers with the factor that these are to be played with.
 */
class Evener(private val rate: Int, private val channels: Int, remembered: Float? = null) {
    /** For each channel: the four values that its two filters remember. */
    private val z = DoubleArray(channels * 4)
    private val b = DoubleArray(3); private val a = DoubleArray(2); private val c = DoubleArray(2)
    /** Speakers behind you count for a little more, and the one for the bass for nothing. A single channel comes out of both speakers. */
    private val weight = DoubleArray(channels) { if (channels >= 6) when (it) { 3 -> 0.0; in 4..7 -> 1.41; else -> 1.0 } else if (channels == 1) 2.0 else 1.0 }

    private val block = rate / 10
    private var sum = 0.0; private var filled = 0
    /** The average, and how many tenths of a second are in it. */
    private var energy = 0.0; private var heard = 0
    /** What was taken for a pause: how much of it one after the other, and how loud that was. */
    private var skipped = 0; private var quiet = 0.0
    private var db = 0.0

    init {
        // The two filters of the standard, for any sample rate.
        var k = tan(PI * 1681.974450955533 / rate)
        val vh = 10.0.pow(3.999843853973347 / 20); val vb = vh.pow(0.4996667741545416); var q = 0.7071752369554196
        val n = 1 + k / q + k * k
        b[0] = (vh + vb * k / q + k * k) / n; b[1] = 2 * (k * k - vh) / n; b[2] = (vh - vb * k / q + k * k) / n
        a[0] = 2 * (k * k - 1) / n; a[1] = (1 - k / q + k * k) / n
        k = tan(PI * 38.13547087602444 / rate); q = 0.5003270373238773
        val m = 1 + k / q + k * k
        c[0] = 2 * (k * k - 1) / m; c[1] = (1 - k / q + k * k) / m
        // It was here before: it goes on as if it had been listening all the time.
        if (remembered != null && remembered > 0f) { db = decibels(remembered).coerceIn(LEAST, MOST); energy = power(TARGET - db); heard = 20 }
    }

    /** What the sound is played with now. To be remembered, for when this channel is on again. */
    val factor: Float get() = 10.0.pow(db / 20).toFloat()
    /** Whether it has heard enough to be worth remembering. */
    val knows: Boolean get() = heard >= 20
    /** How loud it has been, in LUFS. */
    val loudness: Double get() = if (heard == 0) -70.0 else level(energy)

    fun listen(s: FloatArray, from: Int, frames: Int): Float {
        for (ch in 0 until channels) {
            val w = weight[ch]
            if (w == 0.0) continue
            val o = ch * 4
            var z0 = z[o]; var z1 = z[o + 1]; var z2 = z[o + 2]; var z3 = z[o + 3]
            var e = 0.0
            var i = (from * channels) + ch
            for (f in 0 until frames) {
                val x = s[i].toDouble()
                val y = b[0] * x + z0
                z0 = b[1] * x - a[0] * y + z1
                z1 = b[2] * x - a[1] * y
                val v = y + z2
                z2 = -2 * y - c[0] * v + z3
                z3 = y - c[1] * v
                e += v * v
                i += channels
            }
            // So small that it would only take the processor's time.
            z[o] = tidy(z0); z[o + 1] = tidy(z1); z[o + 2] = tidy(z2); z[o + 3] = tidy(z3)
            sum += e * w
        }
        filled += frames
        if (filled >= block) { count(sum / filled); sum = 0.0; filled = 0 }
        move(frames / rate.toDouble())
        return factor
    }

    /** A tenth of a second more. */
    private fun count(e: Double) {
        val l = level(e)
        if (l < SILENCE) return
        // Much quieter than before is a pause. When it stays like that for five seconds, it's how loud things are now.
        if (heard >= 4 && l < level(energy) - PAUSE) {
            skipped++
            quiet += (e - quiet) / skipped
            if (skipped >= 50) { energy = quiet; heard = 12; skipped = 0; quiet = 0.0 }
            return
        }
        skipped = 0; quiet = 0.0
        heard++
        energy += (e - energy) / min(heard, 50)
    }

    private fun move(seconds: Double) {
        if (heard < 3) return
        val to = (TARGET - level(energy)).coerceIn(LEAST, MOST)
        val far = to - db
        // At the start nobody has heard yet how loud it was before.
        val step = seconds * if (heard < 10) 40.0 else if (far > 0) 1.5 else if (far < -6) 14.0 else 5.0
        db += if (abs(far) <= step) far else if (far > 0) step else -step
    }

    companion object {
        /** How loud everything is to be, and by how much it's turned up or down at most. */
        const val TARGET = -20.0
        const val MOST = 10.0
        const val LEAST = -15.0
        private const val SILENCE = -55.0
        private const val PAUSE = 11.0

        private fun level(e: Double) = if (e < 1e-10) -100.0 else -0.691 + 10 * log10(e)
        private fun power(l: Double) = 10.0.pow((l + 0.691) / 10)
        private fun decibels(f: Float) = 20 * log10(f.toDouble())
        private fun tidy(v: Double) = if (abs(v) < 1e-15 || v.isNaN() || v.isInfinite()) 0.0 else v
    }
}

/**
 * [Evener] at work on what a player plays: 16 bits a sample, one channel after the other. What would get louder than there is
 * room for is held back just before it comes. Everything comes out again, a hundredth of a second later at most.
 */
class EvenLine(private val rate: Int, private val channels: Int, remembered: Float? = null) {
    val evener = Evener(rate, channels, remembered)
    private val step = max(1, rate / 200)
    private var held = FloatArray(step * channels * 8); private var frames = 0
    private var loud = 1f
    private var room = 1f

    /** How many frames [work] gives for so many more. */
    fun ready(more: Int): Int = max(0, (frames + more) / step - 1) * step

    /** Puts [more] frames in, and what's ready into [out]. */
    fun work(input: ShortArray, more: Int, out: ShortArray) {
        val had = frames * channels
        val need = had + more * channels
        if (held.size < need) held = held.copyOf(max(need, held.size * 2))
        for (i in had until need) held[i] = input[i - had] / 32768f
        frames += more
        give(ready(0), out)
    }

    /** Nothing more comes: all that's [left]. */
    fun finish(out: ShortArray) = give(frames, out)
    val left: Int get() = frames

    private fun peak(from: Int): Float {
        var top = 0f
        for (i in from * channels until min(from + step, frames) * channels) { val v = abs(held[i]); if (v > top) top = v }
        return top
    }

    private fun give(n: Int, out: ShortArray) {
        var at = 0
        while (at < n) {
            val k = min(step, n - at)
            val to = evener.listen(held, at, k)
            val top = max(peak(at), if (at + k < frames) peak(at + k) else 0f) * max(to, loud)
            // It's down before the loud part begins, and comes back slowly.
            val now = min(min(1f, room * BACK), if (top > CEILING) CEILING / top else 1f)
            for (i in 0 until k) {
                val p = i / k.toFloat()
                val g = (loud + (to - loud) * p) * (room + (now - room) * p)
                for (j in (at + i) * channels until (at + i + 1) * channels) out[j] = (held[j] * g * 32768f).coerceIn(-32768f, 32767f).toInt().toShort()
            }
            loud = to; room = now
            at += k
        }
        if (n > 0) { held.copyInto(held, 0, n * channels, frames * channels); frames -= n }
    }

    private companion object { const val CEILING = 0.98f; const val BACK = 1.004f }
}
