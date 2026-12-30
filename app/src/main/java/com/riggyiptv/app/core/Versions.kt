package com.riggyiptv.app.core

import java.text.Normalizer
import java.util.Locale

/** A channel that's there more than once: "SPORT ONE" in 4K, in Full HD and in HD, each with a number of its own in the provider's list. */
data class ChannelVersion(
    val channel: Channel,
    /** "4K", "Full HD HEVC", "HD, backup". No two of them are the same. */
    val called: String,
    /** "4K", "Full HD HEVC". Empty where the name doesn't say. */
    val picture: String,
    /** About how many megabits a second such a picture takes, and how many lines it has. */
    val weight: Double,
    val lines: Int
)

/** A film that's there with more than one kind of picture. [called]: "4K", "Full HD", or "Normal" where the name doesn't say. */
data class FilmVersion(val movie: Movie, val called: String, val weight: Double)

/** The same rules as in the iPhone app (Versions.swift). */
object Versions {
    /** The same for all the versions of a channel: its name without the signs, and where it's from. */
    fun same(name: String, group: String): String = Names.channel(name).let { p -> plain(p.title).ifEmpty { name } + "|" + land(p, group) }

    private class Found(val c: Channel, val p: NameParts, val land: String)

    /** All of them, this one included, the best picture first. Empty when it's there only once. */
    fun of(c: Channel, all: List<Channel>): List<ChannelVersion> {
        val mine = Names.channel(c.name)
        val key = plain(mine.title)
        val words = parts(mine.title)
        if (mine.isHeading || words.isEmpty() || all.size < 2) return emptyList()
        val same = ArrayList<Found>()
        for (x in all) {
            // A list has tens of thousands: nearly all of them don't have these words in their names.
            if (!has(x.name, words)) continue
            val p = Names.channel(x.name)
            if (!p.isHeading && plain(p.title) == key) same += Found(x, p, land(p, x.group))
            if (same.size > 60) break
        }
        // Germany's SPORT 1 isn't the UK's. Where one doesn't say whose it is, it's only believed when there's no choice.
        val here = land(mine, c.group)
        val lands = same.map { it.land }.filter { it.isNotEmpty() }.toSet()
        val found = same.filter { it.c.ref.key == c.ref.key || it.land == here || lands.size == 1 && (it.land.isEmpty() || here.isEmpty()) }
        if (found.size < 2) return emptyList()
        val heavy = found.map { it to weight(it.p.tags) }.sortedByDescending { it.second }
        // What each is called; two of a kind also say which category they're from, or are counted.
        val names = heavy.map { called(it.first.p) }
        val twice = names.groupingBy { it }.eachCount().filterValues { it > 1 }
        val used = HashMap<String, Int>()
        return heavy.zip(names) { (x, w), n ->
            var name = n
            if (n in twice) Names.category(x.c.group).title.let { if (it.isNotEmpty()) name += ", $it" }
            val count = (used[name] ?: 0) + 1
            used[name] = count
            ChannelVersion(x.c, if (count > 1) "$name $count" else name, picture(x.p), w, lines(x.p.tags))
        }
    }

    /**
     * The best of those that need less than this one does; RAW ones, which need the most, only when there's nothing else.
     * [lines]: how high the picture is that's on, for a name that doesn't say it.
     */
    fun lighter(than: Channel, all: List<ChannelVersion>, lines: Int = 0): ChannelVersion? {
        val mine = needs(than, lines)
        val less = all.filter { it.channel.ref.key != than.ref.key && it.weight < mine * 0.8 }
        // (Full HD in HEVC is a better picture than HD, though it takes less.)
        return less.filterNot { "RAW" in it.picture }.ifEmpty { less }.maxWithOrNull(compareBy({ it.lines }, { it.weight }))
    }

    /** For one that doesn't play at all: the next best, or whichever there is. */
    fun instead(of: Channel, all: List<ChannelVersion>): ChannelVersion? =
        lighter(of, all) ?: all.filter { it.channel.ref.key != of.ref.key }.minByOrNull { it.weight }

    private class Same(val m: Movie, val p: NameParts, val tongue: String)

    /**
     * The kinds of picture that a film is there in, the best first; empty when there's only one. The same film often stands in several
     * categories: one of each kind is enough, and of its own kind that's the one that was asked for.
     */
    fun of(m: Movie, all: List<Movie>): List<FilmVersion> {
        val mine = Names.film(m.name)
        val key = plain(mine.title)
        val words = parts(mine.title)
        if (words.isEmpty() || all.size < 2) return emptyList()
        fun made(x: Movie, p: NameParts) = p.year.ifEmpty { x.year }.trim().toIntOrNull() ?: 0
        fun said(x: Movie, p: NameParts) = Names.tongue(p.place).ifEmpty { Names.tongue(x.group) }
        val year = made(m, mine)
        val same = arrayListOf(Same(m, mine, said(m, mine)))
        for (x in all) {
            if (x.ref.key == m.ref.key || !has(x.name, words)) continue
            val p = Names.film(x.name)
            val y = made(x, p)
            // Films are made again under the same name, but not within a year.
            if (plain(p.title) != key || (y == 0) != (year == 0) || kotlin.math.abs(y - year) > 1) continue
            same += Same(x, p, said(x, p))
            if (same.size > 60) break
        }
        // Where nothing says it, it's mostly English.
        val here = same[0].tongue
        val tongues = same.map { it.tongue }.filter { it.isNotEmpty() }.toSet()
        fun english(t: String) = t.isEmpty() || t == "EN"
        val one = same.filter { it.tongue == here || english(it.tongue) && english(here) || tongues.size == 1 && (it.tongue.isEmpty() || here.isEmpty()) }
            .map { FilmVersion(it.m, picture(it.p).ifEmpty { "Normal" }, weight(it.p.tags)) }.distinctBy { it.called }
        return if (one.size < 2) emptyList() else one.sortedByDescending { it.weight }
    }

    private fun needs(c: Channel, lines: Int): Double {
        val tags = Names.channel(c.name).tags
        if (lines <= 0 || tags.any { it in SIZES }) return weight(tags)
        return weight(tags + when { lines > 3000 -> "8K"; lines > 1600 -> "4K"; lines > 1200 -> "QHD"; lines > 900 -> "FHD"; lines > 650 -> "HD"; else -> "SD" })
    }

    private val LINES = mapOf("8K" to 4320, "4K" to 2160, "QHD" to 1440, "FHD" to 1080, "HD" to 720, "SD" to 576)
    private fun lines(tags: List<String>): Int = tags.firstNotNullOfOrNull { LINES[it] } ?: 700
    private val SIZES = mapOf("8K" to 60.0, "4K" to 24.0, "QHD" to 14.0, "FHD" to 8.0, "HD" to 5.0, "SD" to 2.5)
    private fun weight(tags: List<String>): Double {
        var w = tags.firstNotNullOfOrNull { SIZES[it] } ?: 6.0
        if ("RAW" in tags) w *= 1.8
        // (4K is always in HEVC.)
        if ("HEVC" in tags && w < 20) w *= 0.6
        return w
    }

    private fun picture(p: NameParts) = p.tags.filterNot { Names.sold(it) }.joinToString(" ") { if (it == "FHD") "Full HD" else it }
    private fun called(p: NameParts) = picture(p).ifEmpty { "Normal" } + if (p.note.isEmpty()) "" else ", " + p.note.lowercase(Locale.ROOT)

    /** The country in front of its name, or else of its category. */
    private fun land(p: NameParts, group: String): String {
        fun known(s: String) = if (s.isEmpty() || Names.sold(s)) null else Names.samePlace(s)
        return known(p.place) ?: Names.category(group).let { known(it.land) ?: known(it.place) } ?: ""
    }

    /** Only letters and digits, and the plus of "+1". */
    private fun plain(title: String): String {
        val s = Names.simple(title)
        val t = if (s.all { it.code < 0x80 }) s else Normalizer.normalize(s, Normalizer.Form.NFD)
        return buildString(t.length) { for (ch in t) if (ch.isLetterOrDigit() || ch == '+') append(ch) }.lowercase(Locale.ROOT)
    }

    /** The words and numbers of a name, the longest first. "SPORT1" is two of them, like "SPORT 1". */
    private fun parts(title: String): List<String> {
        val all = LinkedHashSet<String>()
        val word = StringBuilder()
        fun close() { if (word.isNotEmpty()) { all += word.toString().map(::small).joinToString(""); word.clear() } }
        for (ch in title) {
            if (!ch.isLetterOrDigit() || word.isNotEmpty() && word.last().isDigit() != ch.isDigit()) close()
            if (ch.isLetterOrDigit()) word.append(ch)
        }
        close()
        return all.sortedByDescending { it.length }
    }

    private fun small(c: Char): Char = if (c in 'A'..'Z') c + 32 else c

    /** Whether a name has all these words in it. Those in fancy letters might: they're looked at closely. */
    private fun has(name: String, words: List<String>): Boolean = words.all { within(name, it) } || name.any { it in '\uD800'..'\uDFFF' || it in '\uFF01'..'\uFF5E' }

    private fun within(name: String, word: String): Boolean {
        val first = word[0]
        for (i in 0..name.length - word.length) {
            if (small(name[i]) != first) continue
            var k = 1
            while (k < word.length && small(name[i + k]) == word[k]) k++
            if (k == word.length) return true
        }
        return false
    }
}
