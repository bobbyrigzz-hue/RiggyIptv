package com.riggyiptv.app.core

import java.nio.ByteBuffer

/**
 * Whether a piece of Dolby Digital sound (AC-3 or E-AC-3) came whole. Each carries a sum over everything in it.
 *
 * It has to be asked: a decoder that's given a damaged piece makes something of it all the same, and that can be a beep ten
 * times as loud as what's on.
 */
class Dolby {
    /** Some send a wrong sum with every piece. It counts once one was right, and not any more when hardly any is. */
    var counts = false
        private set
    private var wrong = 0.0

    /** Whether to play this piece, for what its sum says; null when it says nothing. */
    fun plays(whole: Boolean?): Boolean {
        if (whole == null) return true
        if (whole) counts = true
        wrong += ((if (whole) 0.0 else 1.0) - wrong) * 0.08
        if (wrong > 0.7) counts = false
        return (whole || !counts).also { if (!it) left++ }
    }

    companion object {
        /** How many weren't played since the app was opened; the tests look at it. */
        @Volatile var left = 0
            private set

        /** Every piece in the first [count] bytes; null if there's nothing that can be told. */
        @JvmStatic
        fun whole(p: ByteBuffer, count: Int): Boolean? {
            fun at(i: Int) = p.get(i).toInt() and 0xFF
            var from = 0
            var any = false
            while (from + 7 < count) {
                if (at(from) != 0x0B || at(from + 1) != 0x77) return if (any) count - from < 16 else null
                val size = size(at(from + 2), at(from + 3), at(from + 4), at(from + 5))
                if (size == 0 || from + size > count) return false
                var sum = 0
                for (i in from + 2 until from + size) sum = (sum shl 8 and 0xFFFF) xor TABLE[(sum shr 8) xor at(i)]
                if (sum != 0) return false
                any = true
                from += size
            }
            return if (any) true else null
        }

        /** How long the piece is, by what its third to sixth byte say; 0 if they make no sense. */
        private fun size(b2: Int, b3: Int, b4: Int, b5: Int): Int {
            val kind = b5 shr 3
            if (kind > 10) return if (kind <= 16) ((b2 and 7 shl 8 or b3) + 1) * 2 else 0
            val rate = b4 shr 6
            val code = b4 and 63
            if (rate == 3 || code >= 38) return 0
            val k = KILOBITS[code / 2]
            return 2 * when (rate) { 0 -> 2 * k; 1 -> k * 960 / 441 + (code and 1); else -> 3 * k }
        }

        private val KILOBITS = intArrayOf(32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 448, 512, 576, 640)
        private val TABLE = IntArray(256) { n -> var v = n shl 8; repeat(8) { v = if (v and 0x8000 != 0) (v shl 1 xor 0x8005) and 0xFFFF else v shl 1 }; v }
    }
}

/**
 * What takes the place of a piece of sound that isn't played: what was heard last, played backwards so that it begins where that
 * ended, and dying away. What comes after it begins softly. In pairs, sixes or whatever there are of samples, sixteen bits each.
 */
class Mending {
    private var last = ShortArray(0)
    private var channels = 0
    private var rises = false

    /** This was played: it's kept for what may come. After a hole its beginning is made soft. */
    fun heard(p: ByteBuffer, bytes: Int, channels: Int) {
        if (channels <= 0) return
        val s = p.asShortBuffer()
        val n = bytes / 2
        if (rises) {
            rises = false
            val frames = minOf(RISING, n / channels)
            for (i in 0 until frames) for (c in 0 until channels) { val k = i * channels + c; s.put(k, (s.get(k) * i / frames).toShort()) }
        }
        this.channels = channels
        val keep = minOf(n, DYING * channels)
        if (last.size != keep) last = ShortArray(keep)
        for (i in 0 until keep) last[i] = s.get(n - keep + i)
    }

    /** Fills [bytes] of [p]. */
    fun fill(p: ByteBuffer, bytes: Int) {
        val s = p.asShortBuffer()
        val c = channels.coerceAtLeast(1)
        val frames = bytes / 2 / c
        val have = last.size / c
        val m = minOf(frames, have - 1, DYING)
        for (i in 0 until frames) {
            val g = if (i < m) Math.cos(Math.PI / 2 * i / m).let { it * it } else 0.0
            for (k in 0 until c) s.put(i * c + k, if (g > 0) (last[(have - 2 - i) * c + k] * g).toInt().toShort() else 0)
        }
        // The next hole isn't filled with this one's filling.
        last = ShortArray(0)
        rises = true
    }

    private companion object { const val DYING = 1_920; const val RISING = 240 }
}
