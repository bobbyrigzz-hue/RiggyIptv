package com.riggyiptv.app.core

import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.OutputStream
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import kotlin.math.min

// The TV guide on the device's storage. A guide for thousands of channels is far more than an app may keep in its
// memory on a TV, so it's written down as it arrives, and what's on is read from there when a page asks for it.
//
//   header    64 bytes: what it is, when it was made, for which playlist, and where the tables begin
//   texts     two bytes for the length, then UTF-8
//   channels  id, names, first programme, how many                 16 bytes each
//   programmes  start and end in seconds, title, description        16 bytes each, by channel and then by time

/** Something that can say when the programme at a place ends without making a [Programme] of it. */
interface Timed { fun stopAt(i: Int): Long }

private const val MAGIC = 0x52474731   // "RGG1"
private const val HEAD = 64
private const val ROW = 16

/** Numbers one after the other, as many as there turn out to be. */
private class Ints(size: Int = 4096) {
    var a = IntArray(size); var n = 0
    fun add(v: Int) { if (n == a.size) a = a.copyOf(n * 2); a[n++] = v }
}

/** Where each text was written, by a mark of 64 bits made of its bytes: a hundred thousand of them take a megabyte or two. */
private class Written {
    private var marks = LongArray(1 shl 12); private var places = IntArray(1 shl 12); private var n = 0
    private fun spot(m: LongArray, p: IntArray, mark: Long): Int { var i = (mark xor (mark ushr 32)).toInt() and (m.size - 1); while (p[i] != 0 && m[i] != mark) i = (i + 1) and (m.size - 1); return i }
    /** 0 when it's new. */
    fun at(mark: Long): Int = places[spot(marks, places, mark)]
    fun put(mark: Long, place: Int) {
        if (n > marks.size / 2) {
            // Beyond that it begins anew: a text that comes again later is written a second time.
            if (marks.size >= 1 shl 18) { places.fill(0); n = 0 } else {
                val m = marks; val p = places
                marks = LongArray(m.size * 2); places = IntArray(m.size * 2)
                for (i in p.indices) if (p[i] != 0) { val s = spot(marks, places, m[i]); marks[s] = m[i]; places[s] = p[i] }
            }
        }
        val s = spot(marks, places, mark)
        marks[s] = mark; places[s] = place; n++
    }
}

/** Writes a guide. Everything given to it goes straight to the file; only numbers are kept until the end. */
class GuideWriter(val file: File, private val textLimit: Long = 60L * 1024 * 1024) {
    private val out: OutputStream = BufferedOutputStream(FileOutputStream(file), 64 * 1024).apply { write(ByteArray(HEAD)) }
    private var at = HEAD.toLong()
    private val ids = LinkedHashMap<String, Int>()
    private val names = Ints(1024)
    private val of = Ints(); private val start = Ints(); private val stop = Ints(); private val title = Ints(); private val words = Ints()
    /** Titles and descriptions come again and again: each is written once. */
    private val known = Written()
    private var closed = false
    val count: Int get() = of.n

    private fun text(b: ByteArray, size: Int, room: Long): Int {
        if (size == 0 || at > room) return 0
        var n = min(size, 4_000)
        // Not in the middle of a letter.
        while (n < size && n > 0 && (b[n].toInt() and 0xC0) == 0x80) n--
        var mark = -3750763034362895579L
        for (i in 0 until n) mark = (mark xor (b[i].toLong() and 0xFF)) * 1_099_511_628_211L
        known.at(mark).let { if (it != 0) return it }
        val here = at.toInt()
        out.write(n ushr 8); out.write(n); out.write(b, 0, n)
        at += n + 2
        known.put(mark, here)
        return here
    }
    private fun text(s: String, room: Long = Long.MAX_VALUE): Int = s.toByteArray(Charsets.UTF_8).let { text(it, it.size, room) }

    private fun channel(id: String): Int = ids.getOrPut(id) { names.add(0); names.n - 1 }

    /** The number of a channel in this guide. */
    fun channel(id: String, called: List<String>): Int { val c = channel(id); if (called.isNotEmpty()) names.a[c] = text(called.joinToString("\n")); return c }

    // When room gets short, what programmes are about goes first, not what they're called.
    private val wordLimit = textLimit / 5 * 4

    fun add(id: String, from: Long, to: Long, name: String, about: String) {
        of.add(channel(id)); start.add((from / 1000).toInt()); stop.add((to / 1000).toInt())
        title.add(text(name, textLimit)); words.add(text(about, wordLimit))
    }

    internal fun add(channel: Int, from: Long, to: Long, name: Bytes, about: Bytes) {
        of.add(channel); start.add((from / 1000).toInt()); stop.add((to / 1000).toInt())
        title.add(text(name.a, name.n, textLimit)); words.add(text(about.a, about.n, wordLimit))
    }

    /** Puts everything in order and completes the file. */
    fun finish(madeAt: Long, key: Int, warning: String) {
        val warn = text(warning)
        val idText = IntArray(ids.size); ids.entries.forEach { (s, c) -> idText[c] = text(s) }
        // By channel: how many each has gives where each begins.
        val many = IntArray(ids.size); for (i in 0 until of.n) many[of.a[i]]++
        val first = IntArray(ids.size); for (c in 1 until ids.size) first[c] = first[c - 1] + many[c - 1]
        val order = IntArray(of.n); val next = first.copyOf()
        for (i in 0 until of.n) order[next[of.a[i]]++] = i
        // By time: guides are nearly in order already.
        for (c in many.indices) for (i in first[c] + 1 until first[c] + many[c]) {
            val v = order[i]; var j = i - 1
            while (j >= first[c] && start.a[order[j]] > start.a[v]) { order[j + 1] = order[j]; j-- }
            order[j + 1] = v
        }
        // The same programme twice, as when a channel is in the guide twice, counts once; and one that runs into the next
        // ends where that begins.
        var kept = 0
        for (c in many.indices) {
            val begin = kept
            for (i in first[c] until first[c] + many[c]) {
                val v = order[i]
                if (kept > begin) {
                    val last = order[kept - 1]
                    if (start.a[last] == start.a[v]) continue
                    if (stop.a[last] > start.a[v]) stop.a[last] = start.a[v]
                }
                order[kept++] = v
            }
            first[c] = begin; many[c] = kept - begin
        }
        while (at % 4 != 0L) { out.write(0); at++ }
        val row = ByteBuffer.allocate(ROW)
        fun put(a: Int, b: Int, c: Int, d: Int) { row.clear(); row.putInt(a).putInt(b).putInt(c).putInt(d); out.write(row.array()); at += ROW }
        val channelsAt = at.toInt()
        for (c in many.indices) put(idText[c], names.a[c], first[c], many[c])
        val programmesAt = at.toInt()
        var last = 0
        for (k in 0 until kept) { val i = order[k]; put(start.a[i], stop.a[i], title.a[i], words.a[i]); if (stop.a[i] > last) last = stop.a[i] }
        closed = true
        out.close()
        val head = ByteBuffer.allocate(HEAD).putInt(MAGIC).putInt(key).putLong(madeAt).putInt(many.size).putInt(channelsAt).putInt(kept).putInt(programmesAt).putInt(last).putInt(warn)
        RandomAccessFile(file, "rw").use { it.write(head.array()) }
    }

    fun drop() { if (!closed) { closed = true; runCatching { out.close() } }; file.delete() }
}

/** A guide that was written before. It's looked up in the file, which the system reads as needed. All of it is [shift] later than it says. */
class GuideFile private constructor(private val b: ByteBuffer, private val shift: Long) {
    val key = b.getInt(4)
    val madeAt = b.getLong(8)
    private val channels = b.getInt(16)
    private val channelsAt = b.getInt(20)
    private val programmes = b.getInt(24)
    private val programmesAt = b.getInt(28)
    /** When the last programme of all ends. */
    val until = b.getInt(32) * 1000L + shift
    private val where = HashMap<String, Int>(channels * 2)

    init { for (c in 0 until channels) if (b.getInt(channelsAt + c * ROW + 12) > 0) where[text(b.getInt(channelsAt + c * ROW))] = c }

    private fun text(at: Int): String {
        if (at <= 0) return ""
        val d = b.duplicate()
        d.position(at)
        val n = (d.get().toInt() and 0xFF shl 8) or (d.get().toInt() and 0xFF)
        val a = ByteArray(n)
        d.get(a)
        return String(a, Charsets.UTF_8)
    }

    private inner class Day(private val id: String, private val first: Int, override val size: Int) : AbstractList<Programme>(), RandomAccess, Timed {
        private fun row(i: Int): Int { if (i !in 0 until size) throw IndexOutOfBoundsException("$i of $size"); return programmesAt + (first + i) * ROW }
        override fun stopAt(i: Int): Long = b.getInt(row(i) + 4) * 1000L + shift
        override fun get(index: Int): Programme { val r = row(index); return Programme(id, b.getInt(r) * 1000L + shift, b.getInt(r + 4) * 1000L + shift, text(b.getInt(r + 8)), words = b.getInt(r + 12)) }
    }

    private fun day(id: String, c: Int) = Day(id, b.getInt(channelsAt + c * ROW + 8), b.getInt(channelsAt + c * ROW + 12))

    /** Which titles were looked at, by where they are: the same one is there for many programmes. */
    private class Seen {
        private var t = IntArray(1 shl 14); private var n = 0
        /** 1 yes, 0 no, -1 not looked at. */
        fun of(at: Int): Int { val v = t[spot(t, at)]; return if (v == 0) -1 else if (v > 0) 1 else 0 }
        fun put(at: Int, fits: Boolean) {
            if (n > t.size / 2) { val old = t; t = IntArray(old.size * 2); for (v in old) if (v != 0) t[spot(t, kotlin.math.abs(v))] = v }
            t[spot(t, at)] = if (fits) at else -at; n++
        }
        private fun spot(t: IntArray, at: Int): Int {
            var i = (at * -1640531527) ushr (32 - Integer.numberOfTrailingZeros(t.size))
            while (t[i] != 0 && t[i] != at && t[i] != -at) i = (i + 1) and (t.size - 1)
            return i
        }
    }

    /** Looks for words in the titles as they are in the file. A guide can have a hundred thousand different ones. */
    private inner class Look(private val words: List<String>) {
        private val d = b.duplicate()
        private val plain = words.all { w -> w.all { it.code < 128 } }
        private val bytes = words.map { it.toByteArray(Charsets.UTF_8) }
        private val seen = Seen()
        private var a = ByteArray(1024)

        fun fits(at: Int): Boolean {
            if (at <= 0) return false
            seen.of(at).let { if (it >= 0) return it == 1 }
            return look(at).also { seen.put(at, it) }
        }

        private fun look(at: Int): Boolean {
            d.position(at)
            val n = (d.get().toInt() and 0xFF shl 8) or (d.get().toInt() and 0xFF)
            if (n > a.size) a = ByteArray(n * 2)
            d.get(a, 0, n)
            for (i in 0 until n) {
                val c = a[i].toInt()
                // Accents, or other letters than ours.
                if (c < 0) return Finder.fold(String(a, 0, n, Charsets.UTF_8)).let { t -> words.all { it in t } }
                if (c in 65..90) a[i] = (c or 32).toByte()
            }
            return plain && bytes.all { has(it, n) }
        }

        private fun has(w: ByteArray, n: Int): Boolean {
            for (i in 0..n - w.size) { var k = 0; while (k < w.size && a[i + k] == w[k]) k++; if (k == w.size) return true }
            return false
        }
    }

    private fun find(ids: Iterable<String>, words: List<String>, from: Long, to: Long, going: () -> Boolean): List<Programme> {
        val look = Look(words)
        val out = ArrayList<Programme>()
        val since = ((from - shift) / 1000).toInt(); val until = ((to - shift + 999) / 1000).toInt()
        for ((k, id) in ids.withIndex()) {
            if (k and 127 == 0 && !going()) return emptyList()
            val c = where[id] ?: continue
            val first = programmesAt + b.getInt(channelsAt + c * ROW + 8) * ROW
            var lo = 0; var hi = b.getInt(channelsAt + c * ROW + 12); val n = hi
            while (lo < hi) { val mid = (lo + hi) ushr 1; if (b.getInt(first + mid * ROW + 4) <= since) lo = mid + 1 else hi = mid }
            for (i in lo until n) {
                val r = first + i * ROW
                val start = b.getInt(r)
                if (start >= until) break
                if (look.fits(b.getInt(r + 8))) out += Programme(id, start * 1000L + shift, b.getInt(r + 4) * 1000L + shift, text(b.getInt(r + 8)), words = b.getInt(r + 12))
            }
        }
        return out
    }

    fun toData(): EpgData = EpgData(
        programmes = object : AbstractMap<String, List<Programme>>() {
            override val size: Int get() = where.size
            override fun containsKey(key: String) = where.containsKey(key)
            override fun get(key: String): List<Programme>? = where[key]?.let { day(key, it) }
            override val entries: Set<Map.Entry<String, List<Programme>>> get() = where.entries.mapTo(LinkedHashSet()) { (id, c) -> java.util.AbstractMap.SimpleImmutableEntry(id, day(id, c)) }
        },
        channelNames = object : AbstractMap<String, List<String>>() {
            override val entries: Set<Map.Entry<String, List<String>>> get() = where.entries.mapNotNullTo(LinkedHashSet()) { (id, c) ->
                b.getInt(channelsAt + c * ROW + 4).takeIf { it > 0 }?.let { java.util.AbstractMap.SimpleImmutableEntry(id, text(it).split('\n')) }
            }
        },
        warning = text(b.getInt(36)), programmeCount = programmes, until = until, more = ::text, search = ::find
    )

    companion object {
        /** Nothing when there is none, or when it's damaged. */
        fun open(file: File, shift: Long = 0L): GuideFile? = try {
            RandomAccessFile(file, "r").use { f ->
                if (f.length() < HEAD) return null
                val b = f.channel.map(FileChannel.MapMode.READ_ONLY, 0, f.length())
                val ok = b.getInt(0) == MAGIC && b.getInt(16) >= 0 && b.getInt(24) >= 0 && b.getInt(20) >= HEAD &&
                    b.getInt(28).toLong() == b.getInt(20) + b.getInt(16).toLong() * ROW && b.getInt(28) + b.getInt(24).toLong() * ROW == f.length()
                if (ok) GuideFile(b, shift) else null
            }
        } catch (_: Exception) { null } catch (_: OutOfMemoryError) { null }
    }
}
