package com.riggyiptv.app.player

import androidx.media3.common.C
import androidx.media3.common.audio.AudioProcessor.AudioFormat
import androidx.media3.common.audio.AudioProcessor.UnhandledAudioFormatException
import androidx.media3.common.audio.BaseAudioProcessor
import com.riggyiptv.app.core.EvenLine
import java.nio.ByteBuffer

/**
 * Loud and quiet channels at the same loudness (see [EvenLine]), between the decoder and the TV. How far a channel was turned
 * up or down is remembered, so that it's right at once when it's on again. All of this is on the player's own thread.
 */
class EvenSound : BaseAudioProcessor() {
    private var line: EvenLine? = null
    private var whose = ""
    private var form = AudioFormat.NOT_SET
    private var into = ShortArray(0)
    private var out = ShortArray(0)

    override fun onConfigure(inputAudioFormat: AudioFormat): AudioFormat {
        if (inputAudioFormat.encoding != C.ENCODING_PCM_16BIT) throw UnhandledAudioFormatException(inputAudioFormat)
        return inputAudioFormat
    }

    override fun queueInput(inputBuffer: ByteBuffer) {
        val l = line ?: return
        val channels = inputAudioFormat.channelCount
        val n = inputBuffer.remaining() / 2 / channels
        if (into.size < n * channels) into = ShortArray(n * channels)
        inputBuffer.asShortBuffer().get(into, 0, n * channels)
        inputBuffer.position(inputBuffer.limit())
        val ready = l.ready(n) * channels
        if (out.size < ready) out = ShortArray(ready)
        l.work(into, n, out)
        factor = l.evener.factor
        hand(ready)
    }

    override fun onQueueEndOfStream() {
        val l = line ?: return
        val n = l.left * inputAudioFormat.channelCount
        if (n == 0) return
        if (out.size < n) out = ShortArray(n)
        l.finish(out)
        hand(n)
    }

    private fun hand(n: Int) {
        val b = replaceOutputBuffer(n * 2)
        b.asShortBuffer().put(out, 0, n)
        b.position(n * 2)
        b.flip()
    }

    /** Before the first piece, after a skip, and for the next channel. */
    override fun onFlush() {
        val now = playing
        val same = now == whose && form == inputAudioFormat
        val heard = line?.evener
        keep()
        form = inputAudioFormat
        if (form == AudioFormat.NOT_SET) { line = null; return }
        whose = now
        // After a skip in a film it's as loud as before.
        line = EvenLine(form.sampleRate, form.channelCount, if (same && heard?.knows == true) heard.factor else kept[now])
    }

    override fun onReset() { keep(); line = null; whose = ""; form = AudioFormat.NOT_SET; into = ShortArray(0); out = ShortArray(0) }

    private fun keep() { line?.evener?.let { if (it.knows && whose.isNotEmpty()) synchronized(kept) { kept[whose] = it.factor } } }

    companion object {
        /** What is being played. Set before its first piece comes. */
        @Volatile var playing = ""
        private val kept = object : LinkedHashMap<String, Float>(64, 0.75f, true) {
            override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Float>?) = size > 400
        }
        /** How far what's on now is turned up or down, for those who want to know. */
        @Volatile var factor = 1f; private set
    }
}
