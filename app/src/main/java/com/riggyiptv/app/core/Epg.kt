package com.riggyiptv.app.core

import org.xml.sax.Attributes
import org.xml.sax.SAXException
import org.xml.sax.helpers.DefaultHandler
import java.io.BufferedInputStream
import java.io.InputStream
import java.util.GregorianCalendar
import java.util.TimeZone
import java.util.zip.GZIPInputStream
import javax.xml.parsers.SAXParserFactory

/** Guide data kept in memory: programmes per XMLTV channel id (lower-case) and the channels' display names. */
data class EpgData(
    val programmes: Map<String, List<Programme>>,
    val channelNames: Map<String, List<String>>,
    val warning: String = ""
) {
    val programmeCount: Int get() = programmes.values.sumOf { it.size }
}

/** Opens a stream that may be gzip-compressed (common for .xml.gz guides) without relying on the file name. */
fun maybeGunzip(input: InputStream): InputStream {
    val b = if (input is BufferedInputStream) input else BufferedInputStream(input, 64 * 1024)
    b.mark(2)
    val first = b.read()
    val second = b.read()
    b.reset()
    return if (first == 0x1f && second == 0x8b) BufferedInputStream(GZIPInputStream(b, 64 * 1024), 64 * 1024) else b
}

object XmltvTime {
    /** Parses "20240101203000 +0100" (seconds, offset and the space are all optional). Returns 0 if invalid. */
    fun parse(text: String): Long {
        val s = text.trim()
        if (s.length < 12) return 0L
        val digits = s.takeWhile { it.isDigit() }
        if (digits.length < 12) return 0L
        val year = digits.substring(0, 4).toInt()
        val month = digits.substring(4, 6).toInt()
        val day = digits.substring(6, 8).toInt()
        val hour = digits.substring(8, 10).toInt()
        val minute = digits.substring(10, 12).toInt()
        val second = if (digits.length >= 14) digits.substring(12, 14).toInt() else 0
        val cal = GregorianCalendar(TimeZone.getTimeZone("UTC"))
        cal.clear()
        cal.set(year, month - 1, day, hour, minute, second)
        var ms = cal.timeInMillis
        val rest = s.substring(digits.length).trim()
        if (rest.length >= 5 && (rest[0] == '+' || rest[0] == '-')) {
            val hh = rest.substring(1, 3).toIntOrNull() ?: 0
            val mm = rest.substring(3, 5).toIntOrNull() ?: 0
            val offset = (hh * 60 + mm) * 60_000L
            ms = if (rest[0] == '+') ms - offset else ms + offset
        }
        return ms
    }
}

class XmltvParser(
    private val nowMs: Long,
    private val keepBeforeMs: Long = 3 * 3600_000L,
    private val keepAfterMs: Long = 36 * 3600_000L,
    private val maxProgrammes: Int = 120_000,
    private val isActive: () -> Boolean = { true }
) {
    private class Stop : SAXException("stopped")

    /**
     * Streams the XMLTV document. [wanted] decides, from a channel id and its display names, whether that
     * channel's programmes are kept; this keeps memory use low on TV sticks with large guides.
     */
    fun parse(input: InputStream, wanted: (id: String, names: List<String>) -> Boolean): EpgData {
        val programmes = HashMap<String, MutableList<Programme>>()
        val channelNames = HashMap<String, List<String>>()
        val wantedIds = HashSet<String>()
        val rejectedIds = HashSet<String>()
        var count = 0
        var warning = ""
        val from = nowMs - keepBeforeMs
        val to = nowMs + keepAfterMs

        val handler = object : DefaultHandler() {
            var inChannel = false
            var channelId = ""
            val names = ArrayList<String>()
            var progChannel = ""
            var progStart = 0L
            var progStop = 0L
            var keepProg = false
            var title: String? = null
            var desc: String? = null
            var capture: StringBuilder? = null
            var captureTag = ""

            fun isWanted(id: String): Boolean {
                if (id in wantedIds) return true
                if (id in rejectedIds) return false
                // Channel not declared (or declared after programmes): decide on id alone.
                val ok = wanted(id, emptyList())
                if (ok) wantedIds += id else rejectedIds += id
                return ok
            }

            override fun startElement(uri: String?, localName: String?, qName: String?, attributes: Attributes) {
                val tag = (localName?.takeIf { it.isNotEmpty() } ?: qName ?: "").lowercase()
                when (tag) {
                    "channel" -> {
                        inChannel = true
                        channelId = (attributes.getValue("id") ?: "").trim().lowercase()
                        names.clear()
                    }
                    "display-name" -> if (inChannel) { capture = StringBuilder(); captureTag = tag }
                    "programme" -> {
                        if (!isActive()) throw Stop()
                        progChannel = (attributes.getValue("channel") ?: "").trim().lowercase()
                        progStart = XmltvTime.parse(attributes.getValue("start") ?: "")
                        progStop = XmltvTime.parse(attributes.getValue("stop") ?: "")
                        if (progStop <= progStart) progStop = progStart + 30 * 60_000L
                        keepProg = progStart > 0 && progStop > from && progStart < to && isWanted(progChannel)
                        title = null; desc = null
                    }
                    "title" -> if (keepProg && title == null) { capture = StringBuilder(); captureTag = tag }
                    "desc" -> if (keepProg && desc == null) { capture = StringBuilder(); captureTag = tag }
                }
            }

            override fun characters(ch: CharArray, start: Int, length: Int) {
                capture?.let { if (it.length < 2000) it.append(ch, start, length) }
            }

            override fun endElement(uri: String?, localName: String?, qName: String?) {
                val tag = (localName?.takeIf { it.isNotEmpty() } ?: qName ?: "").lowercase()
                if (capture != null && tag == captureTag) {
                    val text = capture.toString().trim()
                    when (tag) {
                        "display-name" -> if (text.isNotEmpty()) names += text
                        "title" -> title = text
                        "desc" -> desc = text
                    }
                    capture = null
                }
                when (tag) {
                    "channel" -> {
                        inChannel = false
                        if (channelId.isNotEmpty()) {
                            val list = names.toList()
                            if (wanted(channelId, list)) { wantedIds += channelId; channelNames[channelId] = list }
                            else rejectedIds += channelId
                        }
                    }
                    "programme" -> {
                        val t = title
                        if (keepProg && !t.isNullOrBlank()) {
                            programmes.getOrPut(progChannel) { ArrayList() } += Programme(progChannel, progStart, progStop, t, desc.orEmpty())
                            count++
                            if (count >= maxProgrammes) {
                                warning = "The guide is very large; only the first $maxProgrammes programmes were loaded."
                                throw Stop()
                            }
                        }
                        keepProg = false
                    }
                }
            }
        }

        val factory = SAXParserFactory.newInstance()
        runCatching { factory.isNamespaceAware = false }
        // Guides come from the internet: refuse external entities and DTD loading.
        for ((feature, value) in listOf(
            "http://xml.org/sax/features/external-general-entities" to false,
            "http://xml.org/sax/features/external-parameter-entities" to false,
            "http://apache.org/xml/features/nonvalidating/load-external-dtd" to false
        )) runCatching { factory.setFeature(feature, value) }

        try {
            factory.newSAXParser().parse(maybeGunzip(input), handler)
        } catch (_: Stop) {
            if (!isActive()) throw java.util.concurrent.CancellationException("Guide loading cancelled")
        } catch (e: SAXException) {
            if (count == 0) throw UserFacingException("The guide file isn't valid XMLTV (${e.message?.take(80)}).")
            warning = "The guide file is damaged part-way through; $count programmes were loaded."
        }
        val sorted = HashMap<String, List<Programme>>(programmes.size)
        for ((k, v) in programmes) sorted[k] = v.sortedBy { it.start }
        return EpgData(sorted, channelNames, warning)
    }
}

object EpgMatcher {
    private val prefixRegex = Regex("""^\s*(\|[a-z0-9 ]{1,6}\||\[[a-z0-9 ]{1,6}\]|[a-z]{2,3}\s*[:|]|[a-z]{2,3}\s+-\s+)\s*""")
    private val qualityRegex = Regex("""\b(fhd|uhd|hd|sd|4k|hevc|h265|1080p|720p|backup|raw)\b""")
    private val nonAlnum = Regex("[^a-z0-9]+")

    /** "UK: BBC One HD" -> "bbcone", so playlist and guide names can be compared. */
    fun normalize(name: String): String {
        var s = name.lowercase().trim()
        s = prefixRegex.replace(s, "")
        s = s.replace("&", "and").replace("+", "plus")
        s = qualityRegex.replace(s, " ")
        return nonAlnum.replace(s, "")
    }

    /** Predicate for [XmltvParser.parse]: keeps guide channels that match a playlist channel by id or name. */
    fun wantedPredicate(channels: List<Channel>): (String, List<String>) -> Boolean {
        val ids = channels.mapNotNullTo(HashSet()) { it.epgId.trim().lowercase().ifEmpty { null } }
        val names = channels.mapNotNullTo(HashSet()) { normalize(it.name).ifEmpty { null } }
        return { id, displayNames -> id in ids || displayNames.any { normalize(it) in names } }
    }

    /** Maps each playlist channel key to an XMLTV channel id that has programmes. */
    fun match(channels: List<Channel>, epg: EpgData): Map<String, String> {
        val byName = HashMap<String, String>()
        for ((id, names) in epg.channelNames) {
            if (id !in epg.programmes) continue
            for (n in names) normalize(n).takeIf { it.isNotEmpty() }?.let { byName.putIfAbsent(it, id) }
        }
        val out = HashMap<String, String>()
        for (ch in channels) {
            val id = ch.epgId.trim().lowercase()
            val hit = when {
                id.isNotEmpty() && id in epg.programmes -> id
                else -> byName[normalize(ch.name)]
            }
            if (hit != null) out[ch.ref.key] = hit
        }
        return out
    }

    /** Current and next programme at [now]. */
    fun nowNext(list: List<Programme>?, now: Long): Pair<Programme?, Programme?> {
        if (list.isNullOrEmpty()) return null to null
        var lo = 0
        var hi = list.size - 1
        var idx = list.size
        while (lo <= hi) { // first programme with stop > now
            val mid = (lo + hi) ushr 1
            if (list[mid].stop > now) { idx = mid; hi = mid - 1 } else lo = mid + 1
        }
        if (idx >= list.size) return null to null
        val cur = list[idx].takeIf { it.isOnAt(now) }
        val next = if (cur != null) list.getOrNull(idx + 1) else list[idx]
        return cur to next
    }

    fun inWindow(list: List<Programme>?, from: Long, to: Long): List<Programme> =
        list?.filter { it.stop > from && it.start < to }.orEmpty()

    fun minutesBetween(a: Long, b: Long) = ((b - a) / 60_000L).toInt()
}
