package com.riggyiptv.app.player

import android.content.Context
import android.os.Handler
import android.os.SystemClock
import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.decoder.ffmpeg.FfmpegLibrary
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.LoadControl
import androidx.media3.exoplayer.Renderer
import androidx.media3.exoplayer.audio.AudioCapabilities
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.audio.ForwardingAudioSink
import androidx.media3.exoplayer.mediacodec.MediaCodecInfo
import androidx.media3.exoplayer.mediacodec.MediaCodecSelector
import androidx.media3.exoplayer.upstream.DefaultAllocator
import androidx.media3.exoplayer.video.MediaCodecVideoRenderer
import androidx.media3.exoplayer.video.VideoRendererEventListener
import com.riggyiptv.app.core.Cushion
import java.util.ArrayList

// How much the player reads ahead, and what it decodes with.

/**
 * Starts quickly, then reads well ahead so short network hiccups are never noticed, as far as the device's
 * memory goes: what is read is kept in the app's own memory, together with the lists and the guide.
 */
class Reading private constructor(private val bytes: Int, film: Boolean) : DefaultLoadControl(
    DefaultAllocator(true, C.DEFAULT_BUFFER_SEGMENT_SIZE), 30_000, 60_000, 1_000, 2_500, bytes, false,
    // The last seconds of a film are kept, so skipping back a little needs no new connection. A channel can't be
    // skipped back, and in 4K what was kept left no room for what comes next: it stopped every half a minute.
    if (film) 10_000 else 0, true
) {
    /** What is kept counts as read. However much that is, there is always something to play next. */
    override fun shouldContinueLoading(parameters: LoadControl.Parameters): Boolean =
        super.shouldContinueLoading(parameters) || (parameters.bufferedDurationUs < 4_000_000L && allocator.totalBytesAllocated < bytes / 2 * 3)

    /** After it had to stop it gathers more, the more often that happens (see [Cushion]); as far as there's room for it. */
    override fun shouldStartPlayback(parameters: LoadControl.Parameters): Boolean {
        if (!parameters.rebuffering) return super.shouldStartPlayback(parameters)
        val seconds = parameters.bufferedDurationUs / 1_000L / parameters.playbackSpeed.coerceAtLeast(0.1f)
        return cushion.enough(SystemClock.elapsedRealtime(), seconds.toLong()) || (allocator.totalBytesAllocated >= bytes && seconds > 1_000)
    }
    private val cushion = Cushion()
    /** So many milliseconds are more than it can be waiting for. */
    val plenty: Long get() = cushion.needs + 1_500L

    companion object {
        private const val MB = 1024 * 1024
        fun with(film: Boolean) = Reading((Runtime.getRuntime().maxMemory() / 6).coerceIn(24L * MB, 64L * MB).toInt(), film)
    }
}

/**
 * The TV's own decoders. When one of them fails, the next is tried; but never one that works the picture out on the
 * processor when the TV has its own for it. In 4K that takes everything the TV has: the app stands still, and dies.
 */
class Decoders(context: Context, private val plainSound: Boolean = false, private val evenSound: Boolean = false) : DefaultRenderersFactory(context) {
    init {
        setEnableDecoderFallback(true)
        // Sound that the TV has no decoder for is worked out by the app: Dolby, DTS, and the MPEG sound of older channels.
        setExtensionRendererMode(EXTENSION_RENDERER_MODE_ON)
        setMediaCodecSelector { mime, secure, tunnelled -> if (mime in mute) emptyList() else MediaCodecSelector.DEFAULT.getDecoderInfos(mime, secure, tunnelled) }
    }

    /**
     * Dolby and DTS go to the TV or the receiver as they are, when those say that they know them. Some say so and stay silent:
     * for them there's [plainSound], where it's always worked out on this side. So it is for making it equally loud ([evenSound]).
     */
    override fun buildAudioSink(context: Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink? =
        sink(context, enableFloatOutput, enableAudioTrackPlaybackParams)?.let(::Lips)

    @Suppress("DEPRECATION")
    private fun sink(context: Context, enableFloatOutput: Boolean, enableAudioTrackPlaybackParams: Boolean): AudioSink? =
        if (!plainSound && !evenSound) super.buildAudioSink(context, enableFloatOutput, enableAudioTrackPlaybackParams)
        else DefaultAudioSink.Builder().setAudioCapabilities(AudioCapabilities.DEFAULT_AUDIO_CAPABILITIES)
            .setEnableFloatOutput(enableFloatOutput).setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
            .apply { if (evenSound) setAudioProcessors(arrayOf(EvenSound())) }.build()

    /** The picture follows the clock of the sound. When that says a little more or less than it is, lips and words move apart, or together. */
    private class Lips(sink: AudioSink) : ForwardingAudioSink(sink) {
        override fun getCurrentPositionUs(sourceEnded: Boolean): Long {
            val t = super.getCurrentPositionUs(sourceEnded)
            return if (t == AudioSink.CURRENT_POSITION_NOT_SET) t else t + soundLaterMs * 1_000L
        }
    }

    override fun buildVideoRenderers(
        context: Context, extensionRendererMode: Int, mediaCodecSelector: MediaCodecSelector, enableDecoderFallback: Boolean,
        eventHandler: Handler, eventListener: VideoRendererEventListener, allowedVideoJoiningTimeMs: Long, out: ArrayList<Renderer>
    ) {
        out += object : MediaCodecVideoRenderer(
            context, codecAdapterFactory, mediaCodecSelector, allowedVideoJoiningTimeMs, enableDecoderFallback, eventHandler, eventListener, MAX_DROPPED_VIDEO_FRAME_COUNT_TO_NOTIFY
        ) {
            override fun getDecoderInfos(mediaCodecSelector: MediaCodecSelector, format: Format, requiresSecureDecoder: Boolean): List<MediaCodecInfo> =
                own(super.getDecoderInfos(mediaCodecSelector, format, requiresSecureDecoder), format)
        }
    }

    private fun own(all: List<MediaCodecInfo>, f: Format): List<MediaCodecInfo> {
        val hard = all.filter { it.hardwareAccelerated }
        if (hard.isEmpty() || hard.size == all.size) return all
        val large = f.width > 1920 || f.height > 1088
        return if (large || hard.any { d -> runCatching { d.isFormatSupported(f) }.getOrDefault(false) }) hard else all
    }

    companion object {
        /** By how much what's playing is to have its sound later than its picture; sooner when it's less than 0. */
        @Volatile var soundLaterMs = 0
        /** Kinds of sound that the TV has a decoder for which doesn't work. */
        private val mute: MutableSet<String> = java.util.Collections.newSetFromMap(java.util.concurrent.ConcurrentHashMap())
        /** From now on the app works this kind of sound out itself. False when it can't, or already does. */
        fun doWithout(mime: String): Boolean = FfmpegLibrary.supportsFormat(mime) && mute.add(mime)
        /** Which decoders the app has with it; nothing if they can't be used on this TV. */
        fun version(): String? = runCatching { FfmpegLibrary.getVersion() }.getOrNull()
    }
}
