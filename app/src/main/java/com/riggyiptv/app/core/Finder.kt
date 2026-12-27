package com.riggyiptv.app.core

import java.text.Normalizer
import java.util.Locale

/**
 * Looks for what was typed in names: every word of it, in any order, whatever the case, the accents and the little
 * signs ("spiderman" finds "Spider-Man", "kis" finds "Kış"). It's asked for a hundred thousand names at every
 * letter, so plain names take the short way.
 */
class Finder(query: String) {
    private val phrase = fold(query).trim().replace(spaces, " ")
    private val words = phrase.split(' ').filter { it.isNotEmpty() }
    private val bare = words.map { strip(it) }
    val empty: Boolean get() = words.isEmpty()

    fun matches(name: String): Boolean = rank(name) > 0

    /** 0 when it isn't there. Otherwise from 1, when the name begins with it, to 4, when it's somewhere inside. */
    fun rank(name: String): Int {
        if (words.isEmpty()) return 4
        val t = fold(name)
        // Only names with signs in them are looked at a second time without those.
        var short: String? = null
        for (i in words.indices) if (words[i] !in t) {
            if (short == null) short = if (joined(t)) strip(t) else ""
            if (bare[i].isEmpty() || bare[i] !in short) return 0
        }
        val at = t.indexOf(phrase).let { if (it < 0) t.indexOf(words[0]) else it }
        if (at < 0) return 3
        val whole = t.startsWith(phrase, at)
        if (at == 0) return if (whole) 1 else 2
        // "EN - The Matrix" and "UK| Sky" begin after their labels.
        val before = t.substring(0, at).trimEnd()
        if (before.isEmpty() || before.last() in LABELS && before.length < 12) return if (whole) 1 else 2
        return if (whole && !t[at - 1].isLetterOrDigit()) 2 else if (!t[at - 1].isLetterOrDigit()) 3 else 4
    }

    companion object {
        private const val SIGNS = "-.'’:&·"
        private const val LABELS = "-|:]):•▎"
        private val spaces = Regex("\\s+")

        private fun strip(s: String): String = s.filterNot { it in SIGNS }

        /** Whether a sign stands inside a word, as in "spider-man". Between words, as in "EN - Film", it's in nobody's way. */
        private fun joined(s: String): Boolean {
            for (i in 1 until s.length - 1) {
                val c = s[i]
                if (c in 'a'..'z' || c == ' ' || c in '0'..'9') continue
                if (c in SIGNS && s[i - 1] != ' ' && s[i + 1] != ' ') return true
            }
            return false
        }

        /** Small letters without accents. */
        fun fold(s: String): String {
            if (s.all { it.code < 128 }) return s.lowercase(Locale.ROOT)
            val out = StringBuilder(s.length)
            for (c in Normalizer.normalize(Names.simple(s).lowercase(Locale.ROOT), Normalizer.Form.NFD)) when {
                c.code < 128 -> out.append(c)
                Character.getType(c) == Character.NON_SPACING_MARK.toInt() -> Unit
                else -> when (c) {
                    'ı' -> out.append('i'); 'ł' -> out.append('l'); 'ø' -> out.append('o'); 'đ', 'ð' -> out.append('d')
                    'ß' -> out.append("ss"); 'æ' -> out.append("ae"); 'œ' -> out.append("oe"); 'þ' -> out.append("th")
                    else -> out.append(c)
                }
            }
            return out.toString()
        }

        /** Those that match, the closest first, and otherwise in the order they came. [going] is asked now and then whether to go on. */
        fun <T> find(all: List<T>, query: String, most: Int = Int.MAX_VALUE, going: () -> Boolean = { true }, name: (T) -> String): List<T> {
            val f = Finder(query)
            if (f.empty) return emptyList()
            val by = Array(5) { ArrayList<T>() }
            for ((i, x) in all.withIndex()) {
                if (i and 1023 == 0 && !going()) return emptyList()
                val r = f.rank(name(x))
                if (r > 0) by[r].add(x)
            }
            return by.asSequence().flatten().take(most).toList()
        }
    }
}
