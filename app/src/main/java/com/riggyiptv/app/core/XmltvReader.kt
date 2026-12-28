package com.riggyiptv.app.core

import java.io.InputStream
import java.nio.charset.Charset
import kotlin.math.max
import kotlin.math.min

/** Bytes one after the other, as many as there turn out to be. */
internal class Bytes(size: Int = 512) {
    var a = ByteArray(size); var n = 0
    fun add(c: Int) { if (n == a.size) a = a.copyOf(n * 2); a[n++] = c.toByte() }
    fun add(from: ByteArray, at: Int, many: Int) {
        if (many <= 0) return
        if (n + many > a.size) a = a.copyOf(max(a.size * 2, n + many))
        System.arraycopy(from, at, a, n, many); n += many
    }
    override fun toString() = String(a, 0, n, Charsets.UTF_8)
}

/**
 * Reads a guide in the XMLTV format by the byte, and writes down what's wanted of it. The system's own reader makes words
 * of everything there is, which for a guide of a hundred megabytes keeps a TV busy for a minute. The same as Xmltv.swift
 * in the iPhone app; [XmltvParser] is what it's measured by.
 */
class XmltvReader(
    nowMs: Long,
    private val into: GuideWriter,
    keepBeforeMs: Long = 3 * 3600_000L,
    keepAfterMs: Long = 36 * 3600_000L,
    private val most: Int = 400_000,
    private val isActive: () -> Boolean = { true },
    room: Int = 256 * 1024,
    /** Whether a channel's programmes are kept, by its id and its names. */
    private val wanted: (id: String, names: List<String>) -> Boolean
) {
    private val from = nowMs - keepBeforeMs
    private val to = nowMs + keepAfterMs

    /** Channels by their id: the number in the guide that's being written, or -1. */
    private val known = HashMap<String, Int>()
    /** Programmes come one channel after the other, so it's nearly always the same one again. */
    private var lastId = ByteArray(0)
    private var last = -1
    private val title = Bytes(); private val words = Bytes(2048); private val twice = Bytes(2048)
    /** Only when it isn't UTF-8. */
    private var letters: Charset? = null

    private var b = ByteArray(max(64, room))
    private var have = 0
    private var ended = false
    /** Something of a guide was there, and its end was. */
    private var started = false
    private var whole = false

    /** What comes back is something to tell about the guide, if there is. */
    fun read(input: InputStream): String {
        var first = true
        while (true) {
            if (!isActive()) throw java.util.concurrent.CancellationException("Guide loading cancelled")
            while (have < b.size && !ended) { val n = input.read(b, have, b.size - have); if (n <= 0) ended = true else have += n }
            if (first) { first = false; begin() }
            val used = scan()
            if (into.count >= most) return "The guide is very large; only the first $most programmes were loaded."
            if (ended) break
            if (used > 0) { System.arraycopy(b, used, b, 0, have - used); have -= used }
            // One element that's longer than all the room there is.
            else if (have == b.size) { if (b.size >= 16 shl 20) break; b = b.copyOf(b.size * 2) }
        }
        if (!started) throw UserFacingException("The guide file isn't valid XMLTV.")
        return if (whole) "" else "The guide file is damaged part-way through; ${into.count} programmes were loaded."
    }

    /** Which letters it's written in. */
    private fun begin() {
        val head = String(b, 0, min(have, 200), Charsets.ISO_8859_1).lowercase()
        val i = head.indexOf("encoding=")
        if (i < 0) return
        val name = head.substring(min(head.length, i + 10)).takeWhile { it != '"' && it != '\'' && it != '?' }
        if (name.isEmpty() || name == "utf-8" || name == "utf8" || name == "us-ascii") return
        // Latin-1 is nearly always the Windows one in truth, which has more.
        letters = runCatching { Charset.forName(if (name == "iso-8859-1" || name == "latin1") "windows-1252" else name) }.getOrNull()?.takeIf { String("<a>".toByteArray(it), Charsets.ISO_8859_1) == "<a>" }
    }

    // ---------- finding things ----------

    private fun find(c: Int, i: Int): Int { val x = b; val end = have; var k = i; while (k < end) { if (x[k].toInt() == c) return k; k++ }; return -1 }

    /** Whether these letters stand at a place, whatever their case. */
    private fun says(word: ByteArray, i: Int): Boolean {
        if (i + word.size > have) return false
        for (k in word.indices) if ((b[i + k].toInt() or 32) != (word[k].toInt() or 32)) return false
        return true
    }

    /** Whether a tag of this name begins here: "<title" and not "<titles". */
    private fun opens(word: ByteArray, i: Int): Boolean {
        val e = i + 1 + word.size
        if (e >= have || !says(word, i + 1)) return false
        val c = b[e].toInt()
        return c in 0..32 || c == GT || c == STROKE
    }
    private fun closes(word: ByteArray, i: Int) = i + 1 < have && b[i + 1].toInt() == STROKE && says(word, i + 2)

    /** The ">" of the tag that begins here, or -1. There may be others between quotes. */
    private fun end(i: Int): Int {
        val x = b; val n = have
        var k = i + 1
        var q = 0
        while (k < n) {
            val c = x[k].toInt()
            if (q != 0) { if (c == q) q = 0 } else if (c == QUOTE || c == TICK) q = c else if (c == GT) return k
            k++
        }
        return -1
    }

    private fun after(word: ByteArray, i: Int): Int {
        var k = i
        while (true) {
            val q = find(word[0].toInt(), k)
            if (q < 0 || q + word.size > have) return -1
            var m = 1
            while (m < word.size && b[q + m] == word[m]) m++
            if (m == word.size) return q + m
            k = q + 1
        }
    }

    /** Past "<!-- … -->", "<![CDATA[ … ]]>", "<!DOCTYPE …>" or "<? … ?>"; -1 when its end hasn't come yet. */
    private fun past(i: Int): Int {
        if (says(COMMENT, i)) return after(COMMENT_END, i + 4)
        if (says(CDATA, i)) return after(CDATA_END, i + 9)
        if (b[i + 1].toInt() == '?'.code) return after(PI_END, i + 2)
        // A document type can have declarations of its own inside.
        val e = find(GT, i)
        if (e < 0) return -1
        val s = find('['.code, i)
        if (s in 0 until e) { val c = find(']'.code, s); if (c < 0) return -1; val g = find(GT, c); return if (g < 0) -1 else g + 1 }
        return e + 1
    }

    // ---------- going through it ----------

    /** Reads as far as everything has arrived, and says how far that was. */
    private fun scan(): Int {
        var i = 0
        while (into.count < most) {
            val t = find(LT, i)
            if (t < 0) return have
            // Enough to see what it is.
            if (t + 12 > have && !ended || t + 1 >= have) return t
            val c = b[t + 1].toInt()
            val next = when {
                c == '!'.code || c == '?'.code -> past(t)
                opens(PROGRAMME, t) -> { started = true; programme(t) }
                opens(CHANNEL, t) -> { started = true; channel(t) }
                else -> { if (opens(TV, t)) started = true else if (closes(TV, t)) whole = true; t + 1 }
            }
            if (next < 0) return if (ended) have else t
            i = next
        }
        return i
    }

    // The attributes that were asked for, as places in the bytes.
    private var idAt = 0; private var idEnd = 0; private var startAt = 0; private var startEnd = 0; private var stopAt = 0; private var stopEnd = 0

    private fun attributes(i: Int, e: Int) {
        idAt = 0; idEnd = 0; startAt = 0; startEnd = 0; stopAt = 0; stopEnd = 0
        val x = b
        var k = i
        while (k < e) {
            while (k < e && (x[k] in 0..32 || x[k].toInt() == STROKE)) k++
            val n = k
            while (k < e && x[k].toInt() != '='.code && x[k] !in 0..32) k++
            val size = k - n
            while (k < e && (x[k] in 0..32 || x[k].toInt() == '='.code)) k++
            if (k >= e || x[k].toInt() != QUOTE && x[k].toInt() != TICK) { if (k == n) k++; continue }
            val q = x[k]
            val v = ++k
            while (k < e && x[k] != q) k++
            when (size) {
                2 -> if (says(ID, n)) { idAt = v; idEnd = k }
                4 -> if (says(STOP, n)) { stopAt = v; stopEnd = k }
                5 -> if (says(START, n)) { startAt = v; startEnd = k }
                7 -> if (says(CHANNEL, n)) { idAt = v; idEnd = k }
            }
            k++
        }
    }

    private fun channel(i: Int): Int {
        val head = end(i)
        if (head < 0) return -1
        attributes(i + 8, head)
        val a = idAt; val z = idEnd
        val names = ArrayList<String>(2)
        var k = head + 1
        if (b[head - 1].toInt() != STROKE) while (true) {
            val t = find(LT, k)
            if (t < 0 || t + 13 >= have && !ended) return -1
            if (closes(CHANNEL, t)) { val e = find(GT, t); if (e < 0) return -1; k = e + 1; break }
            if (opens(DISPLAY_NAME, t)) {
                if (!content(DISPLAY_NAME, t)) return -1
                decode(textAt, textEnd, title, true)
                if (title.n > 0) names += title.toString()
                k = goesOn
            } else if (t + 1 < have && b[t + 1].toInt() == '!'.code) { k = past(t); if (k < 0) return -1 }
            // The next one has begun: this one was never closed.
            else if (opens(CHANNEL, t) || opens(PROGRAMME, t)) { k = t; break }
            else k = t + 1
        }
        decode(a, z, title, true)
        val id = title.toString().lowercase()
        if (id.isNotEmpty()) {
            // Declared again, as when two guides were put together: the names of both count.
            val had = known[id]
            if (had == null || had < 0) known[id] = if (wanted(id, names)) into.channel(id, names) else -1
            else if (names.isNotEmpty()) into.channel(id, names)
            lastId = NOTHING
        }
        return k
    }

    private fun programme(i: Int): Int {
        val head = end(i)
        if (head < 0) return -1
        attributes(i + 10, head)
        val start = XmltvTime.parse(b, startAt, startEnd)
        var stop = XmltvTime.parse(b, stopAt, stopEnd)
        if (stop <= start) stop = start + 30 * 60_000L
        val number = if (start > 0 && stop > from && start < to) number(idAt, idEnd) else -1
        if (b[head - 1].toInt() == STROKE) return head + 1
        var k = head + 1
        var titleAt = -1; var titleEnd = 0; var wordsAt = -1; var wordsEnd = 0
        while (true) {
            val t = find(LT, k)
            if (t < 0 || t + 11 >= have && !ended) return -1
            if (closes(PROGRAMME, t)) { val e = find(GT, t); if (e < 0) return -1; k = e + 1; break }
            if (number >= 0 && titleAt < 0 && opens(TITLE, t)) {
                if (!content(TITLE, t)) return -1
                titleAt = textAt; titleEnd = textEnd; k = goesOn
            } else if (number >= 0 && wordsAt < 0 && opens(DESC, t)) {
                if (!content(DESC, t)) return -1
                wordsAt = textAt; wordsEnd = textEnd; k = goesOn
            } else if (t + 1 < have && b[t + 1].toInt() == '!'.code) { k = past(t); if (k < 0) return -1 }
            else if (opens(PROGRAMME, t) || closes(TV, t)) { k = t; break }
            else k = t + 1
        }
        if (number >= 0 && titleAt >= 0) {
            decode(titleAt, titleEnd, title, true)
            if (title.n > 0) {
                if (wordsAt >= 0) decode(wordsAt, wordsEnd, words, false) else words.n = 0
                into.add(number, start, stop, title, words)
            }
        }
        return k
    }

    private var textAt = 0; private var textEnd = 0; private var goesOn = 0

    /** What stands between a tag and its end, and where it goes on after that. False when not all of it has come yet. */
    private fun content(word: ByteArray, i: Int): Boolean {
        val head = end(i)
        if (head < 0) return false
        if (b[head - 1].toInt() == STROKE) { textAt = head; textEnd = head; goesOn = head + 1; return true }
        var k = head + 1
        while (true) {
            val t = find(LT, k)
            if (t < 0 || t + 14 >= have && !ended) return false
            if (closes(word, t)) { val e = find(GT, t); if (e < 0) return false; textAt = head + 1; textEnd = t; goesOn = e + 1; return true }
            if (t + 1 < have && b[t + 1].toInt() == '!'.code) { k = past(t); if (k < 0) return false; continue }
            // Never closed: what follows isn't part of it.
            if (closes(PROGRAMME, t) || closes(CHANNEL, t) || opens(PROGRAMME, t)) { textAt = head + 1; textEnd = t; goesOn = t; return true }
            k = t + 1
        }
    }

    private fun number(a: Int, z: Int): Int {
        val n = z - a
        if (n > 0 && n == lastId.size) { var k = 0; while (k < n && b[a + k] == lastId[k]) k++; if (k == n) return last }
        decode(a, z, title, true)
        val id = title.toString().lowercase()
        // Not declared, or only after its programmes: the id alone decides.
        last = known.getOrPut(id) { if (id.isNotEmpty() && wanted(id, emptyList())) into.channel(id, emptyList()) else -1 }
        lastId = if (n > 0) b.copyOfRange(a, z) else NOTHING
        return last
    }

    // ---------- letters ----------

    /** The text at a place as it's meant: without tags, with "&amp;" as "&", and nothing around it. */
    private fun decode(a: Int, z: Int, out: Bytes, line: Boolean) {
        out.n = 0
        if (z <= a) return
        val end = min(z, a + 16_000)
        val x = b
        var plain = true
        for (i in a until end) { val c = x[i].toInt(); if (c == AND || c == LT) { plain = false; break } }
        if (plain) out.add(x, a, end - a) else {
            var i = a
            while (i < end) {
                val c = x[i].toInt()
                if (c == LT) {
                    if (says(CDATA, i)) { val close = past(i).let { if (it < 0) end + 3 else it }; out.add(x, i + 9, min(close - 3, end) - i - 9); i = close }
                    else if (says(COMMENT, i)) i = past(i).let { if (it < 0) end else it }
                    else i = find(GT, i).let { if (it < 0) end else it + 1 }
                } else if (c == AND) i = entity(x, i, end, out) else { out.add(c); i++ }
            }
            // Some guides are written twice over: "Tom &amp;amp; Jerry".
            if ((0 until out.n).any { out.a[it].toInt() == AND }) {
                twice.n = 0; twice.add(out.a, 0, out.n); out.n = 0
                var k = 0
                while (k < twice.n) { val c = twice.a[k].toInt(); if (c == AND) k = entity(twice.a, k, twice.n, out) else { out.add(c); k++ } }
            }
        }
        letters?.let { cs -> if ((0 until out.n).any { out.a[it] < 0 }) { val s = String(out.a, 0, out.n, cs).toByteArray(Charsets.UTF_8); out.n = 0; out.add(s, 0, s.size) } }
        tidy(out, line)
    }

    /** "&amp;" and the like: puts the letter there and says where it goes on. */
    private fun entity(x: ByteArray, i: Int, end: Int, out: Bytes): Int {
        var e = i + 1
        while (e < end && e - i < 12 && x[e].toInt() != ';'.code) e++
        if (e >= end || x[e].toInt() != ';'.code || e == i + 1) { out.add(AND); return i + 1 }
        if (x[i + 1].toInt() == '#'.code) {
            val hex = x[i + 2].toInt() or 32 == 'x'.code
            val u = String(x, i + if (hex) 3 else 2, max(0, e - i - if (hex) 3 else 2), Charsets.ISO_8859_1).toIntOrNull(if (hex) 16 else 10)
            if (u == null || u !in 1..0x10FFFF || u in 0xD800..0xDFFF) { out.add(AND); return i + 1 }
            // In the letters the rest is in, when that isn't UTF-8.
            val s = String(Character.toChars(u)).toByteArray(letters ?: Charsets.UTF_8)
            out.add(s, 0, s.size)
            return e + 1
        }
        when (String(x, i + 1, e - i - 1, Charsets.ISO_8859_1)) {
            "amp" -> out.add(AND); "lt" -> out.add(LT); "gt" -> out.add(GT); "quot" -> out.add(QUOTE); "apos" -> out.add(TICK); "nbsp" -> out.add(32)
            else -> { out.add(AND); return i + 1 }
        }
        return e + 1
    }

    /** No spaces around it, and in a title no line ends or rows of spaces either. */
    private fun tidy(t: Bytes, line: Boolean) {
        val x = t.a
        while (t.n > 0 && x[t.n - 1] in 0..32) t.n--
        var a = 0
        while (a < t.n && x[a] in 0..32) a++
        if (a > 0) { System.arraycopy(x, a, x, 0, t.n - a); t.n -= a }
        if (!line) return
        var n = 0
        var space = false
        for (i in 0 until t.n) {
            val c = x[i]
            if (c in 0..32) { if (!space) x[n++] = 32; space = true } else { x[n++] = c; space = false }
        }
        t.n = n
    }

    private companion object {
        const val LT = '<'.code; const val GT = '>'.code; const val STROKE = '/'.code; const val QUOTE = '"'.code; const val TICK = '\''.code; const val AND = '&'.code
        fun w(s: String) = s.toByteArray(Charsets.US_ASCII)
        val PROGRAMME = w("programme"); val CHANNEL = w("channel"); val DISPLAY_NAME = w("display-name"); val TITLE = w("title"); val DESC = w("desc"); val TV = w("tv")
        val ID = w("id"); val START = w("start"); val STOP = w("stop")
        val COMMENT = w("<!--"); val COMMENT_END = w("-->"); val CDATA = w("<![cdata["); val CDATA_END = w("]]>"); val PI_END = w("?>")
        val NOTHING = ByteArray(0)
    }
}
