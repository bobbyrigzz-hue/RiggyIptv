package com.riggyiptv.app.core

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.Base64
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.sin
import kotlin.random.Random

class DolbyTest {
    private val pieces = mapOf(
        "AC-3, 48 kHz" to "C3fjgwBAL4QpAk0Tx/JEhS+fOk0J89hvs6VLrfUqaky/spBB+EIA3FmisDmCoNEoZIB2TCexxbG6sKZfmrnSMkA1OwWshan6XCTXlIbSmSAIr9BDO+kEjAFoWAUm7JANyVruhKKu0LX/6Vu2RkgHH0Z5LKjvihVc91O8UyAA15c=",
        "AC-3, 44.1 kHz" to "C3cP/UFAL4QpAsCJx/OFeE/ccHzlPDSqqTmQgrvntYy/tPAks+icEa/Jw8CfuS//9Q3MQAETO/+LjV/4kNYANEIAy1DQDTs79ncbF2dcBsRW/wFQ4MQBPyjUhfpoSGzSDfI1P6o21QCWeQ524PHnadycsvcQLm1VQB3wunDn56cQA47MsOf2K2vA75c=",
        "AC-3, 32 kHz" to "C3cWB4BAL4QpA4CFk/PcKnESvlNODYrKIjjfWe0qdcy/uRDsA7dP0mEdA8eGDvZXTp9j5vLQhnYoJrlEAFftI7+We7wKPeiH5arFvlBr5D2ZBEhIwFAOwIuBBjoYH3I4edFrtNkXPmHs1IOwk2RiQAV9UXPVV2SDwp0vtl9tN2MGc0SZEawJkHUA7A29gO6j0+sMkL01sEeza+hKz6BF2g3UxABXxPj7R2lgajmgGu/y9C6wWpQ4mjER1yqAAHmS",
        "E-AC-3" to "C3cAPzKHwAAABhgBJonj+SJCl8+dJoT57DfZ0qXW+pU1IQbwhAG4s0VgcwVBolE8jsjCexxbG6sKZfmrnXLUNT2C1kLU/S4Sa8pDaDOIRP9BDO+kEjAFoWAUnCxjcytd0JRV2ha//St2zLaOO0Z5LKjvihVc91O8Ds4AAAAAttc="
    )
    private fun whole(d: ByteArray) = Dolby.whole(ByteBuffer.wrap(d), d.size)

    @Test fun aDamagedPieceIsNoticed() {
        val dice = Random(9)
        for ((name, text) in pieces) {
            val d = Base64.getDecoder().decode(text)
            assertEquals(name, true, whole(d))
            assertEquals("$name twice", true, whole(d + d))
            assertEquals("$name with a little after it", true, whole(d + ByteArray(3)))
            var missed = 0
            repeat(300) {
                val x = d.copyOf()
                val i = 2 + dice.nextInt(d.size - 2)
                x[i] = (x[i].toInt() xor (1 + dice.nextInt(255))).toByte()
                if (whole(x) != false) missed++
                val y = d + d
                if (whole(y.copyOfRange(0, 40) + y.copyOfRange(100, y.size)) != false) missed++
            }
            assertTrue("$name: $missed weren't noticed", missed <= 1)
            assertEquals("$name cut short", false, whole(d.copyOf(d.size - 5)))
        }
        assertNull(whole(ByteArray(90) { 7 }))
        assertNull(whole(byteArrayOf(0x0B)))
    }

    @Test fun aChannelWhoseSumsAreAllWrongIsPlayed() {
        val usual = Dolby()
        repeat(500) { assertEquals(it % 9 != 5, usual.plays(it % 9 != 5)) }
        val lying = Dolby()
        repeat(500) { assertTrue(lying.plays(false)) }
        assertTrue(lying.plays(null))
        val hit = Dolby()
        hit.plays(true)
        val out = (0 until 200).count { !hit.plays(false) }
        assertTrue("$out weren't played", out in 9..24)
        repeat(12) { assertTrue(hit.plays(true)) }
        assertFalse(hit.plays(false))
    }

    @Test fun aHoleIsFilledSoftly() {
        val rate = 48_000.0
        for (channels in listOf(1, 2, 6)) {
            val mending = Mending()
            val all = ArrayList<Short>()
            for (i in 0 until 60) {
                val p = ByteBuffer.allocateDirect(1536 * channels * 2).order(ByteOrder.nativeOrder())
                if (i % 10 == 6 || i == 27) mending.fill(p, 1536 * channels * 2) else {
                    val s = p.asShortBuffer()
                    for (k in 0 until 1536) for (c in 0 until channels) s.put(k * channels + c, (sin(2 * PI * 440 * (i * 1536 + k) / rate) * 12_000).toInt().toShort())
                    mending.heard(p, 1536 * channels * 2, channels)
                }
                val s = p.asShortBuffer()
                for (k in 0 until 1536) all += s.get(k * channels)
            }
            // The tone itself moves by 691 from one sample to the next at the most; a click is a jump.
            val most = (1 until all.size).maxOf { abs(all[it] - all[it - 1]) }
            assertTrue("$channels: a jump of $most", most < 1_500)
            assertTrue(all.maxOf { abs(it.toInt()) } <= 12_000)
        }
    }

    @Test fun aHoleBeforeAnythingWasHeardIsSilent() {
        val p = ByteBuffer.allocateDirect(1536 * 4).order(ByteOrder.nativeOrder())
        Mending().fill(p, 1536 * 4)
        val s = p.asShortBuffer()
        assertTrue((0 until 3072).all { s.get(it).toInt() == 0 })
    }
}
