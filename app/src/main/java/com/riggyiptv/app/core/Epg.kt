package com.riggyiptv.app.core

import org.xml.sax.Attributes
import org.xml.sax.SAXException
import org.xml.sax.helpers.DefaultHandler
import java.io.BufferedInputStream
import java.io.InputStream
import java.util.zip.GZIPInputStream
import javax.xml.parsers.SAXParserFactory

/** The guide: programmes per XMLTV channel id (lower-case) and the channels' display names. See Guide.kt for where they are. */
class EpgData(
    val programmes: Map<String, List<Programme>>,
    val channelNames: Map<String, List<String>>,
    val warning: String = "",
    val programmeCount: Int = programmes.values.sumOf { it.size },
    /** When the last programme of all ends. */
    val until: Long = programmes.values.maxOfOrNull { l -> l.lastOrNull()?.stop ?: 0L } ?: 0L,
    private val more: (Int) -> String = { "" },
    private val search: ((Iterable<String>, List<String>, Long, Long, () -> Boolean) -> List<Programme>)? = null
) {
    /**
     * The programmes of the channels with these [ids] that are on between two moments and have every word of [query] in
     * their title. [going] is asked now and then whether to go on.
     */
    fun find(ids: Iterable<String>, query: String, from: Long, to: Long, going: () -> Boolean = { true }): List<Programme> {
        val words = Finder.fold(query).split(' ').filter { it.isNotEmpty() }
        if (words.isEmpty()) return emptyList()
        search?.let { return it(ids, words, from, to, going) }
        return ids.flatMap { id -> programmes[id].orEmpty().filter { p -> p.stop > from && p.start < to && Finder.fold(p.title).let { t -> words.all { it in t } } } }
    }

    /** What a programme is about. It's only looked up for the one that is being read about. */
    fun about(p: Programme): String = p.description.ifEmpty { if (p.words > 0) more(p.words) else "" }
}

/** Opens a stream that may be gzip-compressed (common for .xml.gz guides) without relying on the file name. */
fun maybeGunzip(input: InputStream): BufferedInputStream {
    val b = if (input is BufferedInputStream) input else BufferedInputStream(input, 64 * 1024)
    b.mark(2)
    val first = b.read()
    val second = b.read()
    b.reset()
    return if (first == 0x1f && second == 0x8b) BufferedInputStream(GZIPInputStream(b, 64 * 1024), 64 * 1024) else b
}

/** Writes down what's [wanted] of a guide, and returns what there is to tell about it. */
fun readGuide(input: InputStream, nowMs: Long, keepBeforeMs: Long, into: GuideWriter, isActive: () -> Boolean, wanted: (id: String, names: List<String>) -> Boolean): String {
    val s = maybeGunzip(input)
    s.mark(2)
    val a = s.read(); val b = s.read()
    s.reset()
    // Two bytes for every letter: hardly any guide is written like that, and the system's own reader knows it.
    if (a == 0xFF && b == 0xFE || a == 0xFE && b == 0xFF) return XmltvParser(nowMs, keepBeforeMs, isActive = isActive).parse(s, wanted, into).warning
    return XmltvReader(nowMs, into, keepBeforeMs, isActive = isActive, wanted = wanted).read(s)
}

object XmltvTime {
    /** Parses "20240101203000 +0100" (seconds, offset and the space are all optional). Returns 0 if invalid. */
    fun parse(text: String): Long = text.toByteArray(Charsets.ISO_8859_1).let { parse(it, 0, it.size) }

    /** Asked twice for every programme of a guide, and those have millions: only sums, nothing is made. */
    fun parse(b: ByteArray, at: Int, end: Int): Long {
        var i = at
        while (i < end && b[i] in 0..32) i++
        val from = i
        while (i < end && b[i] in 48..57) i++
        if (i - from < 12) return 0L
        val second = if (i - from >= 14) sum(b, from + 12, 2) else 0
        var ms = (days(sum(b, from, 4), sum(b, from + 4, 2), sum(b, from + 6, 2)) * 86_400L + sum(b, from + 8, 2) * 3600L + sum(b, from + 10, 2) * 60L + second) * 1000L
        while (i < end && b[i] in 0..32) i++
        if (i + 5 <= end && (b[i] == PLUS || b[i] == MINUS) && b[i + 1] in 48..57 && b[i + 2] in 48..57 && b[i + 3] in 48..57 && b[i + 4] in 48..57) {
            val offset = (sum(b, i + 1, 2) * 60 + sum(b, i + 3, 2)) * 60_000L
            ms = if (b[i] == PLUS) ms - offset else ms + offset
        }
        return ms
    }

    private const val PLUS: Byte = 43
    private const val MINUS: Byte = 45
    private fun sum(b: ByteArray, at: Int, count: Int): Int { var v = 0; for (k in at until at + count) v = v * 10 + (b[k] - 48); return v }

    /** Days since 1 January 1970. */
    private fun days(year: Int, month: Int, day: Int): Long {
        // A month past December is one of the next year, as calendars count.
        val y0 = year + Math.floorDiv(month - 1, 12)
        val m = Math.floorMod(month - 1, 12) + 1
        val y = if (m <= 2) y0 - 1 else y0
        val era = Math.floorDiv(y, 400)
        val inEra = y - era * 400
        val inYear = (153 * (m + if (m > 2) -3 else 9) + 2) / 5 + day - 1
        return era * 146_097L + inEra * 365 + inEra / 4 - inEra / 100 + inYear - 719_468L
    }
}

/** Some guides are written twice over: "Tom &amp;amp; Jerry". */
private fun once(s: String): String {
    if ('&' !in s || ';' !in s) return s
    return written.replace(s) { m ->
        when (val w = m.groupValues[1]) {
            "amp" -> "&"; "lt" -> "<"; "gt" -> ">"; "quot" -> "\""; "apos" -> "'"; "nbsp" -> " "
            else -> w.drop(1).let { n -> if (n.startsWith("x", true)) n.drop(1).toIntOrNull(16) else n.toIntOrNull() }?.takeIf { it in 1..0x10FFFF && it !in 0xD800..0xDFFF }?.let { String(Character.toChars(it)) } ?: m.value
        }
    }
}
private val written = Regex("&(amp|lt|gt|quot|apos|nbsp|#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6});")

/** A name or a title is one line, with one space at a time and none around it. */
internal fun oneLine(text: String): String {
    val s = text.trim()
    for (i in s.indices) if (s[i] < ' ' || s[i] == ' ' && s[i + 1] == ' ') return s.split(' ', '\n', '\r', '\t').filter { it.isNotEmpty() }.joinToString(" ")
    return s
}

class XmltvParser(
    private val nowMs: Long,
    private val keepBeforeMs: Long = 3 * 3600_000L,
    private val keepAfterMs: Long = 36 * 3600_000L,
    private val maxProgrammes: Int = 400_000,
    private val isActive: () -> Boolean = { true }
) {
    private class Stop : SAXException("stopped")

    /**
     * Streams the XMLTV document. [wanted] decides, from a channel id and its display names, whether that
     * channel's programmes are kept. With [into] they are written down as they come and only the warning is
     * returned; without it they stay in memory, which is for small guides and tests.
     */
    fun parse(input: InputStream, wanted: (id: String, names: List<String>) -> Boolean, into: GuideWriter? = null): EpgData {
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
                    val text = once(capture.toString().trim())
                    when (tag) {
                        "display-name" -> if (text.isNotEmpty()) names += oneLine(text)
                        "title" -> title = oneLine(text)
                        "desc" -> desc = text
                    }
                    capture = null
                }
                when (tag) {
                    "channel" -> {
                        inChannel = false
                        if (channelId.isNotEmpty()) {
                            val list = names.toList()
                            if (wanted(channelId, list)) { wantedIds += channelId; if (into != null) into.channel(channelId, list) else channelNames[channelId] = list }
                            else rejectedIds += channelId
                        }
                    }
                    "programme" -> {
                        val t = title
                        if (keepProg && !t.isNullOrBlank()) {
                            if (into != null) into.add(progChannel, progStart, progStop, t, desc.orEmpty())
                            else programmes.getOrPut(progChannel) { ArrayList() } += Programme(progChannel, progStart, progStop, t, desc.orEmpty())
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
    private val quality = setOf("fhd", "uhd", "hd", "sd", "4k", "hevc", "h265", "1080p", "720p", "backup", "raw")

    /**
     * "UK: BBC One HD" -> "bbcone", so playlist and guide names can be compared. A playlist can have sixty
     * thousand names, so this goes through each of them once, by hand.
     */
    fun normalize(name: String): String {
        // Greek, Arabic or Cyrillic names, and raised letters: "ΑΝΤ1 ᴴᴰ" is "αντ1".
        val s = Finder.fold(name).trim()
        val out = StringBuilder(s.length)
        var i = afterPrefix(s)
        val w = StringBuilder()
        fun close() { if (w.isNotEmpty()) { if (w.toString() !in quality) out.append(w); w.setLength(0) } }
        while (i < s.length) {
            val c = s[i++]
            when {
                c in 'a'..'z' || c in '0'..'9' || c.code > 127 && c.isLetterOrDigit() -> w.append(c)
                c == '&' -> w.append("and")
                c == '+' -> w.append("plus")
                else -> close()
            }
        }
        close()
        return out.toString()
    }

    /** Where a name begins after "|uk| ", "[uk] ", "uk: ", "uk| " or "uk - ". */
    private fun afterPrefix(s: String): Int {
        var i = 0
        fun spaces() { while (i < s.length && s[i].isWhitespace()) i++ }
        spaces()
        val from = i
        val c = s.getOrNull(i) ?: return from
        if (c == '|' || c == '[') {
            val end = if (c == '|') '|' else ']'
            i++
            val inside = i
            while (i < s.length && i - inside < 6 && (s[i] in 'a'..'z' || s[i] in '0'..'9' || s[i] == ' ')) i++
            if (i == inside || s.getOrNull(i) != end) return from
            i++; spaces()
            return i
        }
        while (i < s.length && s[i] in 'a'..'z') i++
        if (i - from !in 2..3) return from
        val letters = i
        spaces()
        when (s.getOrNull(i)) {
            ':', '|' -> i++
            '-' -> if (i > letters && s.getOrNull(i + 1)?.isWhitespace() == true) i++ else return from
            else -> return from
        }
        spaces()
        return i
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
            for (n in names) normalize(n).takeIf { it.isNotEmpty() }?.let { if (it !in byName) byName[it] = id }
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

    /** The first programme that ends after [t]. */
    private fun after(list: List<Programme>, t: Long): Int {
        val timed = list as? Timed
        var lo = 0
        var hi = list.size - 1
        var idx = list.size
        while (lo <= hi) {
            val mid = (lo + hi) ushr 1
            if ((timed?.stopAt(mid) ?: list[mid].stop) > t) { idx = mid; hi = mid - 1 } else lo = mid + 1
        }
        return idx
    }

    /** Current and next programme at [now]. */
    fun nowNext(list: List<Programme>?, now: Long): Pair<Programme?, Programme?> {
        if (list.isNullOrEmpty()) return null to null
        val idx = after(list, now)
        if (idx >= list.size) return null to null
        val cur = list[idx].takeIf { it.isOnAt(now) }
        val next = if (cur != null) list.getOrNull(idx + 1) else list[idx]
        return cur to next
    }

    fun inWindow(list: List<Programme>?, from: Long, to: Long): List<Programme> {
        if (list.isNullOrEmpty()) return emptyList()
        val out = ArrayList<Programme>()
        for (i in after(list, from) until list.size) { val p = list[i]; if (p.start >= to) break; if (p.stop > from) out += p }
        return out
    }

    fun minutesBetween(a: Long, b: Long) = ((b - a) / 60_000L).toInt()
}
