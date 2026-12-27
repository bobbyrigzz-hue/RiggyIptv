package com.riggyiptv.app.core

import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/**
 * A provider's name for a channel, category or film, taken apart for showing.
 * "UK| SPORT ONE ᵁᴴᴰ ³⁸⁴⁰ᴾ" is SPORT ONE from the UK in 4K. Only what's on the screen changes: nothing is renamed.
 */
data class NameParts(
    val title: String,
    /** What stood in front: "UK", "NL", "EX-YU". */
    val place: String = "",
    /** "4K", "HEVC": the best picture first. */
    val tags: List<String> = emptyList(),
    val year: String = "",
    /** "##### SPORT #####" is a title between channels. */
    val isHeading: Boolean = false,
    /** "(LIVE-EVENT)" after a channel's name says something about it: "Live Event". */
    val note: String = ""
)

/** The same rules as in the iPhone app (Names.swift). */
object Names {
    // ---------- letters ----------

    /** Raised and small capitals, which providers use as decoration, as ordinary letters. */
    private val ordinary: Map<Char, Char> = HashMap<Char, Char>().apply {
        fun add(a: String, b: String) { for (i in a.indices) put(a[i], b[i]) }
        add("ᴬᴮᴰᴱᴳᴴᴵᴶᴷᴸᴹᴺᴼᴾᴿᵀᵁⱽᵂ", "ABDEGHIJKLMNOPRTUVW")
        add("ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻ", "ABCDEFGHIJKLMNOPRSTUVWXYZ")
        add("ᴀʙᴄᴅᴇꜰɢʜɪᴊᴋʟᴍɴᴏᴘʀꜱᴛᴜᴠᴡʏᴢ", "ABCDEFGHIJKLMNOPRSTUVWYZ")
        add("⁰¹²³⁴⁵⁶⁷⁸⁹₀₁₂₃₄₅₆₇₈₉⁺⁻", "01234567890123456789+-")
    }

    private fun plain(s: String): Pair<String, Boolean> {
        // Almost every name is plain, and that is quick to see.
        if (s.all { it.code < 0x80 }) return s to false
        var raised = false
        val out = StringBuilder(s.length)
        for (c in s) { val o = ordinary[c]; if (o != null) raised = true; out.append(o ?: c) }
        return out.toString() to raised
    }

    // ---------- picture quality ----------

    /** What each spelling means; "" is left out altogether. */
    private val quality: Map<String, String> = mapOf(
        "8K" to "8K", "4320P" to "8K", "4K" to "4K", "UHD" to "4K", "3840P" to "4K", "2160P" to "4K", "4KUHD" to "4K", "UHD4K" to "4K", "4K+" to "4K", "UHD+" to "4K",
        "QHD" to "QHD", "1440P" to "QHD", "FHD" to "FHD", "1080P" to "FHD", "1080I" to "FHD", "1080" to "FHD", "FULLHD" to "FHD", "FHD+" to "FHD",
        "HD" to "HD", "720P" to "HD", "720" to "HD", "HD+" to "HD", "SD" to "SD", "576P" to "SD", "480P" to "SD", "LQ" to "SD",
        "HEVC" to "HEVC", "H265" to "HEVC", "H.265" to "HEVC", "X265" to "HEVC", "H264" to "", "H.264" to "", "X264" to "",
        "HDR" to "HDR", "HDR10" to "HDR", "HDR10+" to "HDR", "RAW" to "RAW", "60FPS" to "60 fps", "50FPS" to "50 fps", "FPS" to ""
    )
    private val rank = mapOf("8K" to 0, "4K" to 1, "QHD" to 2, "FHD" to 3, "HD" to 4, "SD" to 5, "HDR" to 6, "HEVC" to 7, "RAW" to 8)

    // ---------- places ----------

    /** Codes in front of names, with the country whose flag they fly. */
    private val places: Map<String, String> = HashMap<String, String>().apply {
        for (c in ("US CA IE AU NZ DE AT CH FR BE NL LU ES PT IT GR CY TR PL RO BG HU CZ SK SI HR RS BA " +
            "MK ME AL XK RU UA BY LT LV EE FI SE NO DK IS IN PK BD LK NP AF IR IQ SY LB JO IL PS " +
            "SA AE QA KW BH OM YE EG LY TN DZ MA SO ET KE NG GH ZA BR MX CO CL PE VE CN HK TW JP " +
            "KR TH VN MY SG PH ID AZ AM GE KZ UZ MT GB DO PR CU EC UY PY BO CR PA GT SN CM CI MD").split(' ')) put(c, c)
        for (p in ("UK:GB ENG:GB USA:US GER:DE DEU:DE FRA:FR ITA:IT ESP:ES SPA:ES POR:PT POL:PL TUR:TR SWE:SE NOR:NO " +
            "DEN:DK DNK:DK FIN:FI NED:NL NLD:NL BEL:BE SUI:CH SWI:CH AUT:AT GRE:GR GRC:GR ROM:RO ROU:RO BUL:BG " +
            "HUN:HU CZE:CZ SRB:RS CRO:HR HRV:HR ALB:AL RUS:RU UKR:UA IRL:IE CAN:CA AUS:AU IND:IN PAK:PK BRA:BR " +
            "MEX:MX ARG:AR UAE:AE KSA:SA EGY:EG CYP:CY ISR:IL AFG:AF SOM:SO BAN:BD PHI:PH SVK:SK SLO:SI MKD:MK BIH:BA").split(' ')) put(p.substringBefore(':'), p.substringAfter(':'))
        // Regions and languages without one flag.
        for (c in "EX-YU EXYU YU LATAM LAT LATINO AR ARB ARAB AFR ASIA SCAN NORDIC EU INT WORLD KU KURD CAR MENA EN MULTI VIP PPV 24/7".split(' ')) put(c, "")
    }

    /** Every country a code can stand for, for the sheet of flags. */
    val countries: List<String> = places.values.filter { it.length == 2 }.distinct().sorted()

    /** The country for a code ("UK" is GB), or nothing for regions and languages. */
    fun flag(place: String): String? = places[place]?.takeIf { it.length == 2 }

    /** Regions and languages, for codes without a flag. */
    private val regions = mapOf(
        "EN" to "English", "AR" to "Arabic", "ARB" to "Arabic", "ARAB" to "Arabic", "AFR" to "Africa", "ASIA" to "Asia", "EU" to "Europe", "INT" to "International", "WORLD" to "World",
        "LATAM" to "Latin America", "LAT" to "Latin", "LATINO" to "Latino", "EX-YU" to "Ex-Yugoslavia", "EXYU" to "Ex-Yugoslavia", "YU" to "Ex-Yugoslavia", "SCAN" to "Scandinavia", "NORDIC" to "Nordic",
        "KU" to "Kurdish", "KURD" to "Kurdish", "CAR" to "Caribbean", "MENA" to "Middle East", "MULTI" to "Several languages"
    )

    /** "United Kingdom" for "UK", in the device's language. */
    fun country(place: String): String {
        val iso = flag(place) ?: return regions[place] ?: place
        return Locale("", iso).displayCountry.ifBlank { place }
    }

    // ---------- taking a name apart ----------

    private const val BARS = "|┃│｜▎▏❘➤►▸»⎹"
    /** Signs that make a title between channels, as code points: some of them take two chars. */
    private val rules: Set<Int> = HashSet<Int>().apply {
        val s = "#*=-–—_•●◉○▬━═─■□▪★☆✦✪►◄▶◀~+><⚽🔴\uFE0F"
        var i = 0
        while (i < s.length) { val c = s.codePointAt(i); add(c); i += Character.charCount(c) }
    }

    private fun rulesInFront(s: String): Int {
        var i = 0
        while (i < s.length) { val c = s.codePointAt(i); if (c !in rules) break; i += Character.charCount(c) }
        return i
    }

    private fun rulesAtEnd(s: String): Int {
        var i = s.length
        while (i > 0) { val c = s.codePointBefore(i); if (c !in rules) break; i -= Character.charCount(c) }
        return s.length - i
    }

    /** A title made of signs with words between them. */
    fun isHeading(s: String): Boolean {
        // Nearly every name starts with a letter or a digit: those are out at once (a list asks for sixty thousand).
        val c = s.firstOrNull() ?: return false
        if (c in 'A'..'Z' || c in 'a'..'z' || c in '0'..'9' || s.codePointAt(0) !in rules) return false
        val t = s.trim()
        val a = rulesInFront(t)
        // Nothing but signs is a line drawn between channels.
        if (a == t.length) return a >= 4
        val b = rulesAtEnd(t)
        return a >= 2 && b >= 2 && a + b < t.length + 1
    }

    fun channel(name: String): NameParts {
        var s = name.trim()
        val heading = isHeading(s)
        if (heading) {
            // The signs and the spaces between them, from both ends.
            while (true) {
                val t = s.trim().let { x -> x.substring(rulesInFront(x)) }.let { x -> x.substring(0, x.length - rulesAtEnd(x)) }.trim()
                if (t == s) break
                s = t
            }
        }
        var p = take(s, dashes = false).copy(isHeading = heading)
        if (heading) p = p.wholeAgain()
        if (p.title.isEmpty()) {
            val title = when {
                p.tags.firstOrNull() == "4K" -> "4K Ultra HD"
                p.tags.isEmpty() -> if (heading) "Channels" else name
                else -> p.tags.joinToString(" ")
            }
            p = p.copy(title = title, tags = if (heading) p.tags else emptyList())
        }
        return p
    }

    private fun NameParts.wholeAgain() = if (note.isEmpty()) this else copy(title = "$title ($note)", note = "")

    /** Categories shout less than channels do: "ENTERTAINMENT" becomes "Entertainment". */
    fun category(name: String): NameParts {
        val p = channel(name)
        // "Sport (Live Events)" may stand beside "Sport".
        return p.copy(title = calm(p.title)).wholeAgain()
    }

    private val yearAtEnd = Regex("""\s*[\(\[]((19|20)\d\d)[\)\]]""")

    fun film(name: String): NameParts {
        var s = name.trim()
        var year = ""
        // "(2024)" goes to its own place, wherever it stands after the title.
        yearAtEnd.findAll(s).lastOrNull()?.takeIf { it.range.first > 0 }?.let { m ->
            year = m.groupValues[1]
            s = s.removeRange(m.range)
        }
        val p = take(s, dashes = true).copy(year = year)
        return if (p.title.isEmpty()) p.copy(title = name, tags = emptyList(), place = "") else p
    }

    private fun take(text: String, dashes: Boolean): NameParts {
        var rest = text
        var place = ""
        val tags = ArrayList<String>()
        fun note(q: String) { if (q.isNotEmpty() && q !in tags) tags += q }

        // Up to two codes in front: "4K-UK| …", "VIP| NL: …".
        for (round in 0 until 2) {
            val (codes, after) = front(rest, dashes) ?: break
            if (after.isEmpty()) break
            for (c in codes) {
                val q = quality[c]
                if (q != null) note(q)
                else if (place.isEmpty() || (places[place] == "" && places[c]?.isNotEmpty() == true)) place = if (c == "EXYU") "EX-YU" else c
            }
            rest = after
        }

        // Raised letters are decoration wherever they stand; ordinary ones only at the end.
        val words = ArrayList<String>()
        for (w in rest.split(' ', '\u00A0', '\t')) {
            if (w.isEmpty()) continue
            val (t, raised) = plain(w)
            if (raised) {
                val bare = t.uppercase(Locale.ROOT).trim { it in "()[]|-" }
                val q = quality[bare] ?: quality[bare.trim('+')]
                if (q != null) { note(q); continue }
                val l = several(bare)
                if (l != null) { l.forEach(::note); continue }
                if (bare.length <= 6 && w.all { it in ordinary }) { note(bare); continue }
                words += t
                continue
            }
            words += w
        }
        fun ending() {
            while (words.isNotEmpty()) {
                val bare = words.last().uppercase(Locale.ROOT).trim { it in "()[]|" }
                val l = quality[bare]?.let { listOf(it) } ?: several(bare) ?: break
                l.forEach(::note)
                words.removeAt(words.size - 1)
            }
        }
        ending()
        var remark = ""
        if (!dashes) { remark = remark(words); if (remark.isNotEmpty()) ending() }
        val title = words.joinToString(" ").trim { it in " |-–:┃│▎" }
        var sorted = tags.sortedBy { rank[it] ?: 20 }
        // One word for the picture's size is enough.
        val sizes = sorted.filter { (rank[it] ?: 20) < 6 }
        if (sizes.size > 1) sorted = sorted.filterNot { it in sizes.drop(1) }
        return NameParts(title, place, sorted, note = remark)
    }

    /** "HD/RAW": more than one kind of picture in a word. */
    private fun several(w: String): List<String>? {
        if ('/' !in w) return null
        val l = w.split('/').filter { it.isNotEmpty() }.map { quality[it] ?: return null }
        return if (l.size > 1) l else null
    }

    private val remarks = listOf("LIVE", "EVENT", "BACKUP", "BACK-UP", "MULTI", "ONLY", "PPV", "TEST", "OFFLINE", "AUDIO", "24/7")

    /** Takes "(LIVE-EVENT)" off the end. "(EAST)" and "(+1)" are part of a name and stay. */
    private fun remark(words: MutableList<String>): String {
        val end = words.lastOrNull()?.lastOrNull() ?: return ""
        if (end != ')' && end != ']') return ""
        val start = if (end == ')') '(' else '['
        val i = words.indexOfLast { it.first() == start }
        if (i <= 0) return ""
        val text = words.subList(i, words.size).joinToString(" ").drop(1).dropLast(1)
        val up = text.uppercase(Locale.ROOT)
        if (remarks.none { it in up }) return ""
        while (words.size > i) words.removeAt(words.size - 1)
        return calm(text.replace('-', ' '))
    }

    private fun known(c: String) = c in places || c in quality

    /** The codes at the start of a name and what follows them. */
    private fun front(s: String, dashes: Boolean): Pair<List<String>, String>? {
        var t = s.trimStart(' ')
        val c0 = t.firstOrNull() ?: return null
        // "[UK] …", "(UK) …"
        if (c0 == '[' || c0 == '(') {
            val end = t.take(9).indexOfFirst { it == ']' || it == ')' }
            if (end < 0) return null
            val codes = split(t.substring(1, end))
            if (codes.isEmpty() || !codes.all(::known)) return null
            return codes to t.substring(end + 1).trimStart(' ', '-')
        }
        // "|UK| …"
        if (c0 in BARS) t = t.substring(1).trimStart(' ')
        var i = 0
        var n = 0
        while (i < t.length && n < 12) {
            val c = t[i]
            if (c in BARS || c == ':') {
                val codes = split(t.substring(0, i))
                if (codes.isEmpty() || !codes.all { it.length <= 6 && (c != ':' || known(it)) }) return null
                return codes to t.substring(i + 1).trimStart { it == ' ' || it in BARS }
            }
            if (c == ' ') {
                // "UK - …": only codes we know, because names have dashes too.
                var j = i
                while (j < t.length && t[j] == ' ') j++
                val d = t.getOrNull(j) ?: return null
                if (d == '-' || d == '–') {
                    val codes = split(t.substring(0, i))
                    val rest = t.substring(j + 1)
                    if (!rest.startsWith(' ') || codes.isEmpty() || !codes.all { known(it) || (dashes && it in services) }) return null
                    return codes to rest.trimStart(' ')
                }
                if (d in BARS) { i = j; continue }
                return null
            }
            if (!(c in 'A'..'Z' || c in '0'..'9' || c == '-' || c == '/' || c == '+') && c !in ordinary) return null
            i++; n++
        }
        return null
    }
    private val services = setOf("NF", "AMZ", "D+", "DSNY", "HBO", "MAX", "ATVP", "A+", "HULU", "PCOK", "PMTP", "P+", "STARZ", "TOP", "SUB", "DUB", "KIDS")

    private fun split(s: String): List<String> {
        val whole = plain(s).first.trim(' ')
        if (whole.isEmpty()) return emptyList()
        if (known(whole)) return listOf(whole)
        val parts = whole.split('-', '/').filter { it.isNotEmpty() }
        if (parts.size > 1 && parts.all(::known)) return parts
        return if (whole.length >= 2 && whole.any { it.isLetter() }) listOf(whole) else emptyList()
    }

    // ---------- quieter capitals ----------

    private val little = setOf("OF", "IN", "ON", "TO", "BY", "AT", "AND", "THE", "FOR", "OR", "WITH", "FROM")
    private val common = setOf("NEW", "ALL", "TOP", "BOX", "FUN", "WAR", "OLD", "BIG", "ART", "SCI", "FI", "MIX", "DAY", "MAN", "GOLD")
    private val shouts = setOf("ESPN", "DAZN", "UEFA", "FIFA", "NCAA", "WWE", "UFC", "NBA", "NFL", "NHL", "MLB", "HEVC", "XXX", "LGBT", "PPV", "VIP", "USA", "UAE", "VOD", "IPTV", "RAW", "CCTV", "BBC", "ITV", "HBO", "CNN", "MTV", "OSN", "MBC", "BEIN")

    fun calm(s: String): String {
        val letters = s.filter { it.isLetter() }
        if (letters.length < 4 || letters != letters.uppercase() || letters == letters.lowercase()) return s
        val out = StringBuilder(s.length)
        val word = StringBuilder()
        fun close() {
            if (word.isEmpty()) return
            val w = word.toString()
            word.setLength(0)
            when {
                w in little && out.isNotEmpty() -> out.append(w.lowercase())
                (w.length <= 3 && w !in little && w !in common) || w in shouts || w.any { it.isDigit() } -> out.append(w)
                else -> out.append(w[0]).append(w.substring(1).lowercase())
            }
        }
        for (c in s) if (c.isLetterOrDigit()) word.append(c) else { close(); out.append(c) }
        close()
        return out.toString()
    }
}

/** Names as they're shown, kept so a list doesn't take the same one apart again and again. */
object Tidy {
    private val channels = ConcurrentHashMap<String, NameParts>()
    private val groups = ConcurrentHashMap<String, NameParts>()
    private val films = ConcurrentHashMap<String, NameParts>()

    private inline fun get(shelf: ConcurrentHashMap<String, NameParts>, name: String, make: (String) -> NameParts): NameParts {
        shelf[name]?.let { return it }
        if (shelf.size > 4_000) shelf.clear()
        return make(name).also { shelf[name] = it }
    }

    fun channel(name: String): NameParts = get(channels, name, Names::channel)
    fun group(name: String): NameParts = get(groups, name, Names::category)
    fun film(name: String): NameParts = get(films, name, Names::film)
}

/** A playlist's categories gathered by country, when it has many countries. */
class CategoryTree(val groups: List<String>) {
    class Branch(val place: String, val groups: List<String>) {
        val title: String get() = if (place.isEmpty()) "Other" else Names.country(place)
    }

    /** Without countries to speak of, it stays one plain list. */
    val flat: Boolean
    val branches: List<Branch>

    init {
        val found = LinkedHashMap<String, MutableList<String>>()
        for (g in groups) found.getOrPut(Tidy.group(g).place) { ArrayList() } += g
        val loose = found.remove("")
        flat = groups.size < 10 || found.size < 2 || (groups.size - (loose?.size ?: 0)) * 2 < groups.size
        branches = found.map { Branch(it.key, it.value) } + listOfNotNull(loose?.let { Branch("", it) })
    }

    fun branchOf(group: String): Branch? = if (flat) null else branches.firstOrNull { group in it.groups }
}
