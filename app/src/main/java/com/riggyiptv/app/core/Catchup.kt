package com.riggyiptv.app.core

import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/** Catch-up (timeshift) rules and URL building for Xtream Codes and M3U playlists. */
object Catchup {
    const val DAY_MS = 86_400_000L
    /** The provider says how many days it keeps. This is only there for nonsense. */
    const val MOST_DAYS = 90

    /**
     * A day the provider has recordings of but no programmes for, in hours. [from] is when the day begins; only what is
     * kept and has been is in it, the last first.
     */
    fun hours(channelId: String, from: Long, days: Int, now: Long): List<Programme> {
        val hour = 3_600_000L
        val oldest = now - days * DAY_MS
        return (23 downTo 0).map { from + it * hour }.filter { it + hour <= now && it >= oldest }.map { Programme(channelId, it, it + hour, "Recording") }
    }

    /** "2024-01-01 20:00:00" (provider clock) -> "2024-01-01:20-00". Returns "" if unrecognised. */
    fun xtreamStartFromServer(s: String): String {
        val t = s.trim()
        if (t.length < 16) return ""
        for ((i, c) in "0000-00-00 00:00".withIndex()) if (when (c) { '0' -> t[i] !in '0'..'9'; ' ' -> t[i] != ' ' && t[i] != 'T'; else -> t[i] != c }) return ""
        return "${t.substring(0, 10)}:${t.substring(11, 13)}-${t.substring(14, 16)}"
    }

    /** Formats a time for an Xtream timeshift URL in the provider's time zone (device zone if unknown). */
    fun xtreamStartFor(epochMs: Long, timeZoneId: String): String {
        val tz = if (timeZoneId.isBlank()) TimeZone.getDefault() else TimeZone.getTimeZone(timeZoneId)
        return SimpleDateFormat("yyyy-MM-dd:HH-mm", Locale.US).apply { timeZone = tz }.format(Date(epochMs))
    }

    // ---------- skipping inside a recording ----------
    // Providers send recordings without byte positions, so skipping asks for the recording again from a
    // later minute. A recording's id is "<stream>|<start>|<minutes>[|<start in the provider's zone>]" for
    // Xtream, and "<stream>|<start ms>|<stop ms>" for M3U playlists.

    /** Length of the recording a catch-up id stands for, in ms (0 = unknown). */
    fun lengthMs(id: String, m3u: Boolean): Long {
        val parts = id.split('|')
        if (m3u) {
            if (parts.size < 3) return 0L
            val a = parts[parts.size - 2].toLongOrNull() ?: return 0L
            val b = parts[parts.size - 1].toLongOrNull() ?: return 0L
            return (b - a).coerceAtLeast(0L)
        }
        return if (parts.size >= 3) (parts[2].toLongOrNull() ?: 0L) * 60_000L else 0L
    }

    /** "2024-01-01:20-00" moved on by some minutes (the provider's own clock, so no time zones). */
    fun moveStart(s: String, minutes: Int): String {
        val f = SimpleDateFormat("yyyy-MM-dd:HH-mm", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
        val d = try { f.parse(s) } catch (_: Exception) { null } ?: return s
        return f.format(Date(d.time + minutes * 60_000L))
    }

    /** The Xtream id for the same recording from [minutes] later. */
    fun later(id: String, minutes: Int): String {
        val parts = id.split('|').toMutableList()
        val total = parts.getOrNull(2)?.toIntOrNull() ?: return id
        if (minutes <= 0) return id
        parts[1] = moveStart(parts[1], minutes)
        parts[2] = (total - minutes).coerceAtLeast(1).toString()
        if (parts.size > 3) parts[3] = moveStart(parts[3], minutes)
        return parts.joinToString("|")
    }

    fun durationMinutes(p: Programme): Int = ((p.stop - p.start + 59_999L) / 60_000L).toInt().coerceAtLeast(1)

    /**
     * Can [p] be watched on a channel keeping [days] of catch-up? Programmes must have started and be
     * inside the window. When the provider marks recordings ([trustArchiveFlag]), finished programmes
     * must be marked; programmes on now can always be watched from the start.
     */
    fun isWatchable(p: Programme, days: Int, now: Long, trustArchiveFlag: Boolean): Boolean {
        if (days <= 0 || p.start > now) return false
        if (p.start < now - days * DAY_MS) return false
        if (trustArchiveFlag && p.stop <= now) return p.hasArchive
        return true
    }

    private val xtreamLive = Regex("""^(https?://[^/]+(?:/[^/]+)*?)/(?:live/)?([^/]+)/([^/]+)/(\d+)(?:\.\w+)?(\?.*)?$""", RegexOption.IGNORE_CASE)
    private val placeholder = Regex("""\$?\{([A-Za-z]+)(?::(\d+))?\}""")

    /** Builds an M3U catch-up URL from the channel URL and its catchup / catchup-source attributes. */
    fun m3uUrl(channelUrl: String, type: String, source: String, start: Long, stop: Long, now: Long): String {
        val t = type.trim().lowercase()
        val startSec = start / 1000
        val stopSec = stop / 1000
        val nowSec = now / 1000
        val durSec = (stopSec - startSec).coerceAtLeast(60)

        fun fill(template: String): String = placeholder.replace(template) { m ->
            val div = m.groupValues[2].toLongOrNull()?.coerceAtLeast(1) ?: 1L
            fun utc(pattern: String) = SimpleDateFormat(pattern, Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date(start))
            when (m.groupValues[1]) {
                "utc", "start" -> startSec.toString()
                "utcend", "end" -> stopSec.toString()
                "lutc", "now", "timestamp" -> nowSec.toString()
                "duration" -> (durSec / div).toString()
                "offset" -> ((nowSec - startSec) / div).toString()
                "Y" -> utc("yyyy")
                "m" -> utc("MM")
                "d" -> utc("dd")
                "H" -> utc("HH")
                "M" -> utc("mm")
                "S" -> utc("ss")
                else -> m.value
            }
        }

        if (t == "xc") {
            val m = xtreamLive.find(channelUrl)
            if (m != null) {
                val (host, user, pass, id) = m.destructured
                val startStr = SimpleDateFormat("yyyy-MM-dd:HH-mm", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date(start))
                return "$host/timeshift/$user/$pass/${(durSec + 59) / 60}/$startStr/$id.ts"
            }
        }
        if (t == "flussonic" || t == "flussonic-hls" || t == "flussonic-ts" || t == "fs") {
            val base = channelUrl.substringBefore('?')
            val query = channelUrl.substringAfter('?', "").let { if (it.isEmpty()) "" else "?$it" }
            val dir = base.substringBeforeLast('/')
            val file = base.substringAfterLast('/')
            return if (file.endsWith(".m3u8")) {
                "$dir/${file.removeSuffix(".m3u8").ifBlank { "index" }}-$startSec-$durSec.m3u8$query"
            } else {
                "$dir/timeshift_abs-$startSec.ts$query"
            }
        }
        if (source.isNotBlank()) {
            val filled = fill(source)
            return if (t == "append" || !(filled.startsWith("http://", true) || filled.startsWith("https://", true))) channelUrl + filled else filled
        }
        // "shift" / "timeshift" / unknown with no template: the common utc/lutc query style.
        val sep = if ('?' in channelUrl) "&" else "?"
        return "$channelUrl${sep}utc=$startSec&lutc=$nowSec"
    }
}

/** Xtream sends programme titles and descriptions base64-encoded; some panels send plain text. */
object Base64Text {
    private val table = IntArray(128) { -1 }.also { t ->
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".forEachIndexed { i, c -> t[c.code] = i }
        t['-'.code] = 62
        t['_'.code] = 63
    }

    fun decode(input: String): ByteArray? {
        val s = input.trim().replace("\n", "").replace("\r", "").trimEnd('=')
        if (s.isEmpty() || s.length % 4 == 1) return null
        val out = java.io.ByteArrayOutputStream(s.length * 3 / 4)
        var buffer = 0
        var bits = 0
        for (c in s) {
            val v = if (c.code < 128) table[c.code] else -1
            if (v < 0) return null
            buffer = (buffer shl 6) or v
            bits += 6
            if (bits >= 8) {
                bits -= 8
                out.write((buffer shr bits) and 0xFF)
            }
        }
        return out.toByteArray()
    }

    /** Decodes [s] if it's valid base64 of readable UTF-8 text; otherwise returns it unchanged. */
    fun decodeIfEncoded(s: String): String {
        if (s.isBlank() || ' ' in s.trim()) return s
        val bytes = decode(s) ?: return s
        val text = try {
            Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(ByteBuffer.wrap(bytes)).toString()
        } catch (_: Exception) {
            return s
        }
        if (text.isEmpty() || text.any { it.code < 32 && it != '\n' && it != '\r' && it != '\t' }) return s
        return text
    }
}
