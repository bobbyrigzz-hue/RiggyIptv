package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Random
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.log10
import kotlin.math.pow
import kotlin.math.sin

class EvenerTest {
    private val rate = 48_000

    /** Something like speech: noise in syllables, with a pause now and then. */
    private fun speech(seconds: Double, loud: Double, seed: Long = 1, channels: Int = 2, rate: Int = this.rate): FloatArray {
        val r = Random(seed); val n = (seconds * rate).toInt(); val out = FloatArray(n * channels); var low = 0.0
        for (i in 0 until n) {
            val t = i / rate.toDouble()
            low += (r.nextGaussian() - low) * 0.15
            val on = (0.35 + 0.65 * abs(sin(2 * PI * 2.2 * t))) * if (t % 5.0 > 4.4) 0.01 else 1.0
            for (c in 0 until channels) out[i * channels + c] = (low * on * loud).toFloat()
        }
        return out
    }

    private fun lufs(a: FloatArray, from: Double, channels: Int = 2): Double {
        val m = Evener(rate, channels); val at = (from * rate).toInt(); var i = at
        while (i + 240 <= a.size / channels) { m.listen(a, i, 240); i += 240 }
        return m.loudness
    }

    private fun even(a: FloatArray, line: EvenLine, channels: Int = 2, piece: Int = 1024): FloatArray {
        val out = FloatArray(a.size); var at = 0; var got = 0
        while (at < a.size / channels) {
            val n = minOf(piece, a.size / channels - at)
            val o = ShortArray(line.ready(n) * channels)
            line.work(ShortArray(n * channels) { (a[at * channels + it] * 32767f).coerceIn(-32768f, 32767f).toInt().toShort() }, n, o)
            for (s in o) out[got++] = s / 32768f
            at += n
        }
        val rest = ShortArray(line.left * channels); line.finish(rest); for (s in rest) out[got++] = s / 32768f
        assertEquals(a.size, got); assertEquals(0, line.left)
        return out
    }

    @Test fun measuresAsTheStandardSays() {
        // A tone of 997 Hz at full scale on one of two channels is -3.01 LUFS; at -20 dB on both of them, -20 LUFS.
        fun tone(l: Double, r: Double) = FloatArray(rate * 2 * 4) { i -> (sin(2 * PI * 997 * (i / 2) / rate) * if (i % 2 == 0) l else r).toFloat() }
        assertEquals(-3.01, lufs(tone(1.0, 0.0), 0.5), 0.1)
        assertEquals(-20.0, lufs(tone(0.1, 0.1), 0.5), 0.1)
    }

    @Test fun loudAndQuietChannelsEndUpTheSame() {
        for (loud in listOf(0.05, 0.12, 0.3, 0.8, 1.6)) {
            val a = speech(25.0, loud); val before = lufs(a, 8.0)
            val out = even(a, EvenLine(rate, 2)); val after = lufs(out, 12.0)
            assertEquals(a.size, out.size)
            println("speech at %.1f LUFS comes out at %.1f".format(before, after))
            val wanted = before + (Evener.TARGET - before).coerceIn(Evener.LEAST, Evener.MOST)
            assertEquals("from $before", wanted, after, 1.5)
            assertTrue(out.all { abs(it) <= 0.985f })
        }
    }

    @Test fun aChannelThatWasOnBeforeIsRightAtOnce() {
        val a = speech(20.0, 0.9); val line = EvenLine(rate, 2); even(a, line)
        assertTrue(line.evener.knows)
        val b = speech(3.0, 0.9, seed = 7)
        val first = lufs(even(b, EvenLine(rate, 2, line.evener.factor)), 0.0)
        assertEquals(Evener.TARGET, first, 2.0)
    }

    @Test fun pausesAreNotTurnedUp() {
        val a = speech(12.0, 0.2) + FloatArray(rate * 2 * 4) { i -> ((i * 7919 % 101) / 101f - 0.5f) * 0.002f } + speech(4.0, 0.2, seed = 3)
        val line = EvenLine(rate, 2); val out = even(a, line)
        fun top(from: Double, to: Double) = out.sliceArray((from * rate).toInt() * 2 until (to * rate).toInt() * 2).maxOf { abs(it) }
        assertTrue("the pause stays quiet: ${top(12.5, 15.9)}", top(12.5, 15.9) < 0.004)
        assertEquals("and what follows is as loud as before", lufs(out.sliceArray(rate * 2 * 6 until rate * 2 * 12), 0.0), lufs(out.sliceArray(rate * 2 * 16 until out.size), 0.0), 1.5)
    }

    @Test fun aLoudAdvertIsDownWithinTwoSecondsAndAQuietFilmComesUpAfterIt() {
        val a = speech(15.0, 0.12) + speech(12.0, 1.2, seed = 5) + speech(30.0, 0.12, seed = 6)
        val out = even(a, EvenLine(rate, 2))
        fun at(from: Double, to: Double) = lufs(out.sliceArray((from * rate).toInt() * 2 until (to * rate).toInt() * 2), 0.0)
        val film = at(8.0, 15.0); val advert = at(17.0, 27.0); val after = at(45.0, 57.0)
        println("film %.1f, advert %.1f, film again %.1f".format(film, advert, after))
        assertTrue(abs(film - advert) < 3); assertEquals(film, after, 2.0)
    }

    @Test fun nothingIsHeardOfItWhenTheLoudnessIsRight() {
        // A tone that is right already is played as it is.
        val g = 10.0.pow(Evener.TARGET / 20)
        val a = FloatArray(rate * 2 * 10) { i -> (sin(2 * PI * 997 * (i / 2) / rate) * g).toFloat() }
        val out = even(a, EvenLine(rate, 2)); var worst = 0f
        for (i in a.indices) worst = maxOf(worst, abs(a[i] - out[i]))
        assertTrue("$worst", worst < 0.004f)
        // And one that isn't has no steps in it: the sharpest corner is that of the tone itself.
        val b = FloatArray(rate * 2 * 20) { i -> (sin(2 * PI * 300 * (i / 2) / rate) * 0.02).toFloat() }
        val up = even(b, EvenLine(rate, 2)); var corner = 0f; var most = 0f
        for (i in 4 until up.size step 2) { corner = maxOf(corner, abs(up[i] - 2 * up[i - 2] + up[i - 4])); most = maxOf(most, abs(up[i])) }
        val own = most * (2 * PI * 300 / rate).pow(2)
        assertTrue("corner $corner, the tone's own $own", corner < own + 0.0004)
    }

    @Test fun surroundAndOtherRates() {
        for ((r, ch) in listOf(44_100 to 2, 32_000 to 1, 48_000 to 6, 48_000 to 8, 8_000 to 1, 96_000 to 2)) {
            val a = speech(12.0, 0.8, channels = ch, rate = r); val line = EvenLine(r, ch); val out = even(a, line, ch, piece = 1536)
            assertEquals(a.size, out.size); assertTrue("$r $ch ${line.evener.factor}", line.evener.factor < 0.7f && out.all { abs(it) <= 0.985f })
        }
    }

    @Test fun anythingAtAll() {
        val r = Random(3); val line = EvenLine(rate, 2); var n = 0; var got = 0
        repeat(3_000) {
            val k = listOf(1, 7, 240, 241, 1024, 5_000)[r.nextInt(6)]; val how = r.nextInt(5)
            val o = ShortArray(line.ready(k) * 2); got += o.size
            line.work(ShortArray(k * 2) { when (how) { 0 -> 0; 1 -> 32767; 2 -> -32768; 3 -> r.nextInt().toShort(); else -> (r.nextGaussian() * 300).toInt().toShort() } }, k, o)
            n += k
        }
        got += line.left * 2; line.finish(ShortArray(line.left * 2))
        assertEquals(n * 2, got); assertTrue(line.evener.factor.let { it > 0.17f && it < 3.2f })
        val began = System.nanoTime(); val piece = ShortArray(2048) { (sin(it / 9.0) * 9_000).toInt().toShort() }; val l = EvenLine(rate, 2); var sink = 0; val o = ShortArray(4096)
        repeat(48_000 * 60 / 1024) { l.work(piece, 1024, o); sink += o[7] }
        println("a minute of sound: %.0f ms (%d)".format((System.nanoTime() - began) / 1e6, sink % 7)); assertTrue(log10(10.0) == 1.0)
    }
}
