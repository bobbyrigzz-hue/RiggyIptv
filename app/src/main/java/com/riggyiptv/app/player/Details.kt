package com.riggyiptv.app.player

import android.os.SystemClock
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.common.Format
import androidx.media3.common.MimeTypes
import com.riggyiptv.app.core.lipsText
import com.riggyiptv.app.ui.Riggy
import kotlinx.coroutines.delay
import java.util.Locale
import kotlin.math.log10
import kotlin.math.roundToInt

// What is being played: for those who like to know, and for finding out why something doesn't play well.

object Details {
    /** What people know a kind of picture or sound as. */
    fun called(mime: String?): String? = when (mime) {
        MimeTypes.VIDEO_H264 -> "H.264"; MimeTypes.VIDEO_H265 -> "HEVC"; MimeTypes.VIDEO_MPEG2 -> "MPEG-2"; MimeTypes.VIDEO_MP4V -> "MPEG-4"; MimeTypes.VIDEO_AV1 -> "AV1"
        MimeTypes.VIDEO_VP9 -> "VP9"; MimeTypes.VIDEO_VP8 -> "VP8"; MimeTypes.VIDEO_DOLBY_VISION -> "Dolby Vision"
        MimeTypes.AUDIO_AAC -> "AAC"; MimeTypes.AUDIO_AC3 -> "Dolby Digital"; MimeTypes.AUDIO_E_AC3, MimeTypes.AUDIO_E_AC3_JOC -> "Dolby Digital Plus"; MimeTypes.AUDIO_AC4 -> "Dolby AC-4"
        MimeTypes.AUDIO_TRUEHD -> "Dolby TrueHD"; MimeTypes.AUDIO_DTS, MimeTypes.AUDIO_DTS_HD, MimeTypes.AUDIO_DTS_EXPRESS, MimeTypes.AUDIO_DTS_X -> "DTS"
        MimeTypes.AUDIO_MPEG, MimeTypes.AUDIO_MPEG_L2, MimeTypes.AUDIO_MPEG_L1 -> "MPEG sound"; MimeTypes.AUDIO_OPUS -> "Opus"; MimeTypes.AUDIO_VORBIS -> "Vorbis"; MimeTypes.AUDIO_FLAC -> "FLAC"
        null -> null
        else -> mime.substringAfter('/').uppercase(Locale.US)
    }

    /** "1920 × 1080, 50 a second, H.264" */
    fun picture(f: Format, perSecond: Float): String = listOfNotNull(
        if (f.width > 0) "${f.width} × ${f.height}" else null,
        (if (f.frameRate > 0) f.frameRate else perSecond).takeIf { it > 1 }?.let { "${it.roundToInt()} pictures a second" },
        called(f.sampleMimeType)
    ).joinToString(", ")

    /** "Dolby Digital 5.1, 48 kHz" */
    fun sound(f: Format): String = listOfNotNull(
        listOfNotNull(called(f.sampleMimeType), when (f.channelCount) { 1 -> "mono"; 2 -> "stereo"; 6 -> "5.1"; 8 -> "7.1"; else -> null }).joinToString(" "),
        if (f.sampleRate > 0) (f.sampleRate / 1000f).let { if (it % 1f == 0f) "${it.toInt()} kHz" else String.format(Locale.US, "%.1f kHz", it) } else null
    ).joinToString(", ")

    fun megabits(bytes: Long, ms: Long): String = if (ms <= 0) "" else (bytes * 8.0 / ms / 1000).let { if (it < 0.05) "nothing just now" else if (it < 9.95) String.format(Locale.US, "%.1f Mbit/s", it) else "${it.roundToInt()} Mbit/s" }

    /** "4 dB louder" */
    fun evened(factor: Float): String = (20 * log10(factor)).roundToInt().let { if (it == 0) "as it is" else if (it > 0) "$it dB louder" else "${-it} dB quieter" }
}

@Composable
fun DetailsCard(pb: Playback, modifier: Modifier) {
    var rows by remember { mutableStateOf(emptyList<Pair<String, String>>()) }
    LaunchedEffect(pb.current?.ref?.key) {
        val came = ArrayDeque<Pair<Long, Long>>(); var shown = 0; var shownAt = 0L; var perSecond = 0f; var from: Any? = null
        while (true) {
            val now = SystemClock.elapsedRealtime()
            came.addLast(now to StreamHttp.arrived.get()); if (came.size > 11) came.removeFirst()
            val p = pb.onScreen
            if (p != null) {
                val c = p.videoDecoderCounters
                if (c !== from) { from = c; shown = 0; shownAt = 0L; perSecond = 0f }
                val n = c?.renderedOutputBufferCount ?: 0
                if (shownAt > 0 && n > shown && now > shownAt) { val f = (n - shown) * 1000f / (now - shownAt); perSecond = if (perSecond == 0f) f else perSecond + (f - perSecond) * 0.3f }
                shown = n; shownAt = now
                rows = buildList {
                    p.videoFormat?.let { add("Picture" to Details.picture(it, perSecond)) }
                    p.audioFormat?.let { add("Sound" to Details.sound(it) + (if (pb.evenSound) ", ${Details.evened(EvenSound.factor)}" else "") + Decoders.soundLaterMs.let { if (it == 0) "" else ", ${lipsText(it)}" }) }
                    add("Sent as" to pb.sentAs)
                    if (came.size > 2) add("Coming in at" to Details.megabits(came.last().second - came.first().second, came.last().first - came.first().first))
                    add("In store" to (p.totalBufferedDuration / 1000).let { if (it == 1L) "1 second" else "$it seconds" })
                    if (c != null) add("Left out" to c.droppedBufferCount.let { if (it == 1) "1 picture" else "$it pictures" })
                    if (pb.speed != 1f) add("Speed" to Playback.times(p.playbackParameters.speed))
                }
            }
            delay(1_000)
        }
    }
    if (rows.isEmpty()) return
    Column(modifier.background(Color(0xD90D0809), RoundedCornerShape(14.dp)).padding(horizontal = 16.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
        for ((name, value) in rows) Row {
            Text(name, color = Riggy.Dim, fontSize = 14.sp, modifier = Modifier.width(96.dp), maxLines = 1)
            Text(value, color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Medium, maxLines = 1)
        }
    }
}
