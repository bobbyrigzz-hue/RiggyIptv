package com.riggyiptv.app.core

import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.min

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
    val note: String = "",
    /** Where a VIP package is from; its place is "VIP". */
    val land: String = ""
) {
    /** The one small sign beside a name: "4K", and what a package is sold as stays with it: "VIP 4K". */
    val mark: String? get() = tags.firstOrNull()?.let { a -> if (Names.sold(a)) listOfNotNull(a, tags.firstOrNull { !Names.sold(it) }).joinToString(" ") else a }
}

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
        add("ᶦᶫᶰᶸ", "ILNU")
    }

    /** What a letter in fancy dress stands for: "🆅", "Ⓥ", "𝗩", "Ｖ". */
    private fun dressed(c: Int): Char? = when (c) {
        in 0xFF01..0xFF5E -> (c - 0xFEE0).toChar()
        in 0x24B6..0x24CF -> 'A' + (c - 0x24B6)
        in 0x24D0..0x24E9 -> 'a' + (c - 0x24D0)
        in 0x1F130..0x1F149 -> 'A' + (c - 0x1F130)
        in 0x1F150..0x1F169 -> 'A' + (c - 0x1F150)
        in 0x1F170..0x1F189 -> 'A' + (c - 0x1F170)
        in 0x1D400..0x1D6A3 -> ((c - 0x1D400) % 52).let { if (it < 26) 'A' + it else 'a' + (it - 26) }
        in 0x1D7CE..0x1D7FF -> '0' + (c - 0x1D7CE) % 10
        in 0x2102..0x2134 -> older[c.toChar()]
        else -> null
    }
    /** Those that were there before the rest of their alphabets. */
    private val older = "ℂℊℋℌℍℎℐℑℒℕℙℚℛℜℝℤℨℬℭℯℰℱℳℴ".zip("CgHHHhIILNPQRRRZZBCeEFMo").toMap()
    private val FLAGS = 0x1F1E6..0x1F1FF

    /** A name with ordinary letters where a provider dressed them up: "🆅🅸🅿 | 𝗦𝗣𝗢𝗥𝗧" is "VIP | SPORT". */
    fun letters(s: String): String {
        if (s.all { it.code < 0x2100 }) return s
        val out = StringBuilder(s.length)
        var i = 0
        while (i < s.length) {
            val c = s.codePointAt(i)
            if (c in FLAGS) {
                // Two of them are a flag. One or three spell something: "🇻🇮🇵".
                var j = i
                while (j < s.length && s.codePointAt(j) in FLAGS) j += 2
                if ((j - i) % 4 == 0) out.append(s, i, j) else for (k in i until j step 2) out.append('A' + (s.codePointAt(k) - 0x1F1E6))
                i = j
                continue
            }
            i += Character.charCount(c)
            val d = dressed(c)
            if (d == null) out.appendCodePoint(c)
            else { out.append(d); if (i < s.length && s[i] == '\uFE0F') i++ }
        }
        return out.toString()
    }

    /** Ordinary letters for raised ones too, for searching: "ⱽᴵᴾ" is found by "vip". */
    fun simple(s: String): String = plain(letters(s)).first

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
        for (c in "EX-YU EXYU YU LATAM LAT LATINO LA AR ARB ARAB AFR ASIA SCAN NORDIC EU INT WORLD KU KURD CAR MENA EN MULTI VIP PPV 24/7".split(' ')) put(c, "")
    }

    /** What packages are sold as. These words are never left out, wherever a provider puts them. */
    private val packages = setOf("VIP", "PPV", "24/7")
    fun sold(tag: String) = tag in packages

    /** Every country a code can stand for, for the sheet of flags. */
    val countries: List<String> = places.values.filter { it.length == 2 }.distinct().sorted()

    /** The code we use for a country: "UK" for GB, and "ARG" for Argentina, because AR is Arabic. */
    private fun codeFor(iso: String): String = if (iso == "GB") "UK" else if (places[iso] == iso) iso else places.entries.filter { it.value == iso }.minOfOrNull { it.key } ?: iso

    /** The country for a code ("UK" is GB), or nothing for regions and languages. */
    fun flag(place: String): String? = places[place]?.takeIf { it.length == 2 }

    /** Regions and languages, for codes without a flag. */
    private val regions = mapOf(
        "EN" to "English", "AR" to "Arabic", "ARB" to "Arabic", "ARAB" to "Arabic", "AFR" to "Africa", "ASIA" to "Asia", "EU" to "Europe", "INT" to "International", "WORLD" to "World",
        "LATAM" to "Latin America", "LA" to "Latin America", "LAT" to "Latin", "LATINO" to "Latino", "EX-YU" to "Ex-Yugoslavia", "EXYU" to "Ex-Yugoslavia", "YU" to "Ex-Yugoslavia", "SCAN" to "Scandinavia", "NORDIC" to "Nordic",
        "KU" to "Kurdish", "KURD" to "Kurdish", "CAR" to "Caribbean", "MENA" to "Middle East", "MULTI" to "Several languages"
    )

    /** What categories call a country when they write it out: "GREECE | SPORT". Only used for categories. */
    private val written: Map<String, String> by lazy {
        HashMap<String, String>().apply {
            for (iso in countries) put(Locale("", iso).getDisplayCountry(Locale.ENGLISH).uppercase(Locale.ROOT), codeFor(iso))
            for (p in ("ENGLAND:UK BRITAIN:UK GREAT_BRITAIN:UK SCOTLAND:UK WALES:UK AMERICA:US UNITED_STATES_OF_AMERICA:US HOLLAND:NL NEDERLAND:NL TURKEY:TR TURKIYE:TR TÜRKIYE:TR TÜRKİYE:TR " +
                "DEUTSCHLAND:DE ESPANA:ES ESPAÑA:ES ITALIA:IT POLSKA:PL SUOMI:FI SVERIGE:SE NORGE:NO DANMARK:DK BELGIE:BE BELGIQUE:BE BRASIL:BR HELLAS:GR ΕΛΛΑΔΑ:GR ΚΥΠΡΟΣ:CY РОССИЯ:RU " +
                "CZECH:CZ CZECH_REPUBLIC:CZ BOSNIA:BA MACEDONIA:MK SAUDI:SA EMIRATES:AE KOREA:KR ARABIC:AR ENGLISH:EN LATIN_AMERICA:LATAM AFRICA:AFR ASIA:ASIA SCANDINAVIA:SCAN EUROPE:EU " +
                "BALKAN:EX-YU BALKANS:EX-YU EX_YU:EX-YU EX-YUGOSLAVIA:EX-YU KURDISH:KU KURDISTAN:KU CARIBBEAN:CAR INTERNATIONAL:INT " +
                "BRITISH:UK AMERICAN:US IRISH:IE CANADIAN:CA AUSTRALIAN:AU GERMAN:DE FRENCH:FR SPANISH:ES ITALIAN:IT PORTUGUESE:PT DUTCH:NL GREEK:GR TURKISH:TR POLISH:PL ROMANIAN:RO " +
                "BULGARIAN:BG HUNGARIAN:HU SERBIAN:RS CROATIAN:HR ALBANIAN:AL RUSSIAN:RU UKRAINIAN:UA SWEDISH:SE NORWEGIAN:NO DANISH:DK FINNISH:FI INDIAN:IN HINDI:IN PAKISTANI:PK URDU:PK " +
                "PERSIAN:IR IRANIAN:IR AFGHAN:AF HEBREW:IL BRAZILIAN:BR MEXICAN:MX KOREAN:KR JAPANESE:JP CHINESE:CN THAI:TH FILIPINO:PH AFRICAN:AFR ASIAN:ASIA").split(' ')) put(p.substringBefore(':').replace('_', ' '), p.substringAfter(':'))
        }
    }

    /** Codes that can stand in front of a category without any sign after them, because they aren't words: "UK SPORT". */
    private val sure = ("UK US USA CA AU NZ IE DE FR ES PT NL GR CY TR PL RO BG HU CZ SK RS HR DK FI PK BD BR MX AE UAE KSA EX-YU EXYU LATAM " +
        "GER FRA ITA ESP POR POL TUR SWE NOR DEN FIN NED BEL SUI AUT GRE GRC ROM BUL HUN CZE SRB CRO ALB RUS UKR IRL CAN AUS IND PAK BRA MEX ARG").split(' ').toSet()

    /** "🇬🇧 SPORT": the flag's country and what follows it. */
    private fun flagInFront(s: String): Pair<String, String>? {
        if (s.length < 5) return null
        val a = s.codePointAt(0)
        if (a !in 0x1F1E6..0x1F1FF) return null
        val b = s.codePointAt(2)
        if (b !in 0x1F1E6..0x1F1FF) return null
        val iso = "${'A' + (a - 0x1F1E6)}${'A' + (b - 0x1F1E6)}"
        val rest = s.substring(4).trimStart { it == ' ' || it in BARS || it == '-' || it == ':' }
        if (rest.isEmpty() || (iso !in countries && iso !in places)) return null
        return codeFor(iso) to rest
    }

    /** "GREECE | SPORT" is Sport from Greece. "GREECE SPORT" and "UK SPORT" are from there too, and keep their whole name. */
    private fun writtenInFront(s: String): Pair<String, String>? {
        val end = s.indices.firstOrNull { i -> i in 3..26 && (s[i] in BARS || s[i] == ':' || (s[i] in "-–" && s[i - 1] == ' ' && s.getOrNull(i + 1) == ' ')) }
        if (end != null) {
            val rest = s.substring(end + 1).trimStart { it == ' ' || it in BARS }
            written[s.substring(0, end).trim().uppercase(Locale.ROOT)]?.let { if (rest.isNotEmpty()) return it to rest }
        }
        val words = s.split(' ').filter { it.isNotEmpty() }
        if (words.isEmpty()) return null
        if (words[0] in sure || (words.size == 1 && flag(words[0]) != null)) return (if (words[0] == "EXYU") "EX-YU" else words[0]) to s
        for (n in min(3, words.size) downTo 1) written[words.take(n).joinToString(" ").uppercase(Locale.ROOT)]?.let { return it to s }
        return null
    }

    /** A category's name that says itself where it is from. */
    fun saysWhere(title: String): Boolean = writtenInFront(title) != null

    /** Whose flag a category flies: Nigeria's, for "Nigeria" among the African ones. */
    fun pin(p: NameParts): String = if (p.land.isNotEmpty()) p.land else if (flag(p.place) != null) p.place else writtenInFront(p.title)?.first?.takeIf { flag(it) != null } ?: p.place

    /** Stars, balls and other little pictures: categories get a sign of our own. */
    private fun ornament(c: Int) = c in 0x1F000..0x1FAFF || c == 0xFE0F || c == 0x200D || c == '#'.code || c == '*'.code || c == '_'.code || c == '•'.code || Character.getType(c) == Character.OTHER_SYMBOL.toInt()

    private fun withoutOrnaments(s: String): String {
        var a = 0
        while (a < s.length) { val c = s.codePointAt(a); if (c != ' '.code && !ornament(c)) break; a += Character.charCount(c) }
        var b = s.length
        while (b > a) { val c = s.codePointBefore(b); if (c != ' '.code && !ornament(c)) break; b -= Character.charCount(c) }
        return s.substring(a, b)
    }

    /** Codes that mean the same place: "US" and "USA". */
    private val english = setOf("GB", "US", "CA", "AU", "NZ", "IE")

    /**
     * Which language the films of a category are in, as far as a code in its name says so: "VOD | DE - ACTION" is "DE", and so is the
     * "DE" in front of a film. English is "EN" wherever it's spoken.
     */
    fun tongue(codes: String): String {
        for (w in codes.split { !it.isLetter() && it != '-' }) {
            val c = w.trim('-')
            if (c.length < 2 || c != c.uppercase(Locale.ROOT) || c in packages) continue
            val iso = places[c] ?: continue
            return if (iso in english) "EN" else iso.ifEmpty { c }
        }
        return ""
    }
    private inline fun String.split(at: (Char) -> Boolean): List<String> {
        val out = ArrayList<String>()
        var from = 0
        for (i in indices) if (at(this[i])) { if (i > from) out += substring(from, i); from = i + 1 }
        if (from < length) out += substring(from)
        return out
    }

    fun samePlace(place: String): String = flag(place) ?: regions[place] ?: place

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
        val sold = Sold()
        val p = channel(letters(name), sold)
        val said = (sold.front + sold.behind).distinct()
        // A name that is nothing but signs already has them as its title.
        return if (said.isEmpty() || p.title.split(' ').containsAll(said)) p else p.copy(tags = said + p.tags)
    }

    /** VIP and the like, as they were found around a name. */
    private class Sold {
        val front = ArrayList<String>(0)
        val behind = ArrayList<String>(0)
        /** VIP came before any country: "VIP| UK: SPORT". */
        var leads = false
        /** There was no name, only signs. */
        var alone = false
    }

    private fun channel(name: String, sold: Sold): NameParts {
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
        var p = take(s, dashes = false, sold).copy(isHeading = heading)
        if (heading) p = p.wholeAgain()
        if (p.title.isEmpty()) {
            sold.alone = true
            val said = (sold.front + sold.behind).distinct().joinToString(" ")
            val title = when {
                p.tags.firstOrNull() == "4K" -> "$said 4K Ultra HD".trim()
                p.tags.isEmpty() -> said.ifEmpty { if (heading) "Channels" else name }
                else -> "$said ${p.tags.joinToString(" ")}".trim()
            }
            p = p.copy(title = title, tags = if (heading) p.tags else emptyList())
        }
        return p
    }

    private fun NameParts.wholeAgain() = if (note.isEmpty()) this else copy(title = "$title ($note)", note = "")

    /** "V.I.P", "V I P" and "Vip" are all VIP. */
    private val spelled = Regex("""(?<![\p{L}\p{N}])[Vv][. _-]?[Ii][. _-]?[Pp](?![\p{L}\p{N}])\.?""")
    /** "VIP", and those that go one better: "VIP+", "VVIP". */
    private fun vip(word: String) = word.trim('(', ')', '[', ']', '+').uppercase(Locale.ROOT).let { it == "VIP" || it == "VVIP" }

    /** "UK Sport" for the UK's "Sport VIP". */
    fun withoutVip(p: NameParts): String {
        val title = p.title.split(' ').filterNot(::vip).joinToString(" ").trim(' ', '-', '–')
        return if (title.isEmpty()) country(p.place) else if (p.place.isEmpty() || saysWhere(title)) title else "${p.place} $title"
    }

    /** Whether a category is sold as VIP, however that's written. */
    fun isVip(category: String): Boolean = Tidy.group(category).let { it.place == "VIP" || it.title.split(' ').any(::vip) }

    /** Categories shout less than channels do: "ENTERTAINMENT" becomes "Entertainment". */
    fun category(original: String): NameParts {
        val name = spelled.replace(letters(original), "VIP")
        val flagged = flagInFront(name.trim())
        val sold = Sold()
        var p = channel(withoutOrnaments(flagged?.second ?: name).ifEmpty { name }, sold)
        val coded = p.place
        // Raised letters are gone by now, so the country's name is easy to see.
        if (p.place.isEmpty() || p.place in written) {
            (if (p.place.isEmpty()) writtenInFront(p.title) else written.getValue(p.place) to p.title)?.let { (place, title) -> p = p.copy(place = place, title = title) }
        }
        if (flagged != null && flag(p.place) == null) p = p.copy(place = flagged.first)
        // "Sport (Live Events)" may stand beside "Sport".
        p = p.copy(title = calm(p.title)).wholeAgain()
        return packaged(p, sold, coded)
    }

    /**
     * Keeps what a package is sold as in its name. "VIP| UK: SPORT" and "VIP UK SPORT" are VIP packages, with a flag;
     * "UK| SPORT ⱽᴵᴾ" is one of the UK's, called Sport VIP.
     */
    private fun packaged(p: NameParts, sold: Sold, coded: String): NameParts {
        val words = p.title.split(' ')
        // In front without any sign after it, and not after a country: "VIP UK SPORT".
        val plain = !sold.leads && coded.isEmpty() && vip(words[0])
        val head = if (plain) words[0].uppercase(Locale.ROOT) else "VIP"
        if (sold.leads || plain) {
            var title = if (sold.alone) p.title.removePrefix("VIP").trim() else if (plain) words.drop(1).joinToString(" ").trimStart(' ', '-', '–', ':') else p.title
            var land = p.place
            if (plain) writtenInFront(title)?.let { (where, rest) -> land = where; title = rest }
            val also = (sold.front + sold.behind).distinct().filter { it != "VIP" && it !in title.split(' ') }
            // The country's code goes in front, unless the name already says where it's from.
            val from = land.takeIf { it.isNotEmpty() && title.isNotEmpty() && writtenInFront(title)?.first?.let(::samePlace) != samePlace(it) }
            return p.copy(title = (listOfNotNull(head, from) + also + title).filter { it.isNotEmpty() }.joinToString(" "), place = "VIP", land = land)
        }
        if (sold.alone) return p
        val front = sold.front.filter { it !in words }
        // With nothing else in front, it's the kind of package that it is: "PPV| EVENTS".
        if (p.place.isEmpty() && front.size == 1 && sold.behind.isEmpty()) return p.copy(place = front[0])
        val title = (front + p.title + sold.behind.filter { it !in words && it !in front }).joinToString(" ")
        // "SUPER VIP" and "SPORT ⱽᴵᴾ" are VIP packages too, when no country has them.
        return p.copy(title = title, place = p.place.ifEmpty { if (title.split(' ').any(::vip)) "VIP" else "" })
    }

    private val yearAtEnd = Regex("""\s*[\(\[]((19|20)\d\d)[\)\]]""")

    fun film(original: String): NameParts {
        val name = letters(original)
        var s = name.trim()
        var year = ""
        // "(2024)" goes to its own place, wherever it stands after the title.
        yearAtEnd.findAll(s).lastOrNull()?.takeIf { it.range.first > 0 }?.let { m ->
            year = m.groupValues[1]
            s = s.removeRange(m.range)
        }
        val sold = Sold()
        val p = take(s, dashes = true, sold).copy(year = year)
        return if (p.title.isEmpty()) p.copy(title = name, tags = emptyList(), place = "") else p.copy(tags = (sold.front + sold.behind).distinct() + p.tags)
    }

    private fun take(text: String, dashes: Boolean, sold: Sold): NameParts {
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
                else if (c in packages) { if (c == "VIP" && place.isEmpty()) sold.leads = true; if (c !in sold.front) sold.front += c }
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
                if (bare in packages) {
                    // "ⱽᴵᴾ UK SPORT": in front of everything.
                    if (bare == "VIP" && words.isEmpty() && place.isEmpty()) { sold.leads = true; if (bare !in sold.front) sold.front += bare }
                    else if (bare !in sold.behind) sold.behind += bare
                    continue
                }
                val l = several(bare)
                if (l != null) { for (x in l) if (x in packages) { if (x !in sold.behind) sold.behind += x } else note(x); continue }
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
                for (x in l) if (x in packages) { if (x !in sold.behind) sold.behind += x } else note(x)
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
        val l = w.split('/').filter { it.isNotEmpty() }.map { quality[it] ?: it.takeIf { x -> x == "VIP" || x == "PPV" } ?: return null }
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

    private val little = setOf("OF", "IN", "ON", "TO", "BY", "AT", "AND", "THE", "FOR", "OR", "WITH", "FROM", "A", "AN", "AS", "IS", "IT",
        "UND", "DER", "DIE", "DAS", "LES", "DES", "DU", "LOS", "LAS", "DEL", "VAN", "HET", "EEN", "VE", "OG", "OCH")
    private val common = setOf("NEW", "ALL", "TOP", "BOX", "FUN", "WAR", "OLD", "BIG", "ART", "SCI", "FI", "MIX", "DAY", "MAN", "GOLD",
        "BIT", "HOT", "PAY", "PER", "ONE", "TWO", "TEN", "POP", "RAP", "SEA", "SUN", "AIR", "PET", "ZOO", "SKY", "FOX", "CUP", "OUT", "OFF", "RED", "ICE", "KID", "OUR", "NOW", "CAR")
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
                // Greek capitals have no accents and small letters must: as they are, they're right.
                w.any { it in '\u0370'..'\u03FF' } -> out.append(w)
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
    fun forget() { channels.clear(); groups.clear(); films.clear() }
}

/**
 * A playlist's categories gathered by country, when it has many countries. VIP packages stand together in front of them.
 * One that a country has ("UK| SPORT ⱽᴵᴾ") is found with its country too: people look for it in either place.
 */
class CategoryTree(val groups: List<String>) {
    class Branch(val place: String, val groups: List<String>, private val again: Boolean = false) {
        /** The only category there is of its kind: it opens at once, without a list of one. */
        val only: String? get() = if (again) null else groups.singleOrNull()
        val title: String get() {
            val name = only?.let { Tidy.group(it).title }
            return when {
                name == null -> if (place.isEmpty()) "Other" else Names.country(place)
                place.isEmpty() || place == VIP || Names.saysWhere(name) -> name
                Names.flag(place) != null -> Names.country(place)
                else -> "${Names.country(place)} $name"
            }
        }
    }

    /** Without countries to speak of, it stays one plain list. */
    val flat: Boolean
    val branches: List<Branch>
    /** Names that say more than usual, because another category in the same list is called the same: "Sport 4K". */
    private val names = HashMap<Pair<String, String>, String>()

    /** What a category is called in the list, or below [branch] when that is open. */
    fun title(group: String, branch: Branch? = null): String = names[Pair(branch?.place ?: ALONE, group)] ?: below(group, branch?.place)

    /** The VIP packages needn't say so again below "VIP", and there one of a country's own says whose it is. */
    private fun below(group: String, place: String?): String {
        val p = Tidy.group(group)
        return if (place != VIP) p.title else if (p.place == VIP) p.title.removePrefix("$VIP ") else Names.withoutVip(p)
    }

    init {
        class Found(val place: String) { val groups = ArrayList<String>() }
        val found = LinkedHashMap<String, Found>()
        var loose = 0
        val vip = groups.filter(Names::isVip)
        // When nearly everything is called VIP, that says nothing, and the countries do.
        val everywhere = vip.size > 12 && vip.size * 2 > groups.size
        for (g in groups) {
            val p = Tidy.group(g).let { if (everywhere && it.place == VIP) it.land else it.place }
            // The ones without a country keep their own place in the list for now.
            if (p.isEmpty()) { loose++; found.getOrPut("\u0000$g") { Found("") }.groups += g }
            else found.getOrPut(Names.samePlace(p)) { Found(p) }.groups += g
        }
        flat = groups.size < 10 || found.values.count { it.place.isNotEmpty() } < 2 || (groups.size - loose) * 2 < groups.size
        // A few of those are lines like the others; many go together at the end.
        val rest = if (loose <= FEW) found.values.map { Branch(it.place, it.groups) }
        else found.values.filter { it.place.isNotEmpty() }.map { Branch(it.place, it.groups) } + Branch("", found.values.filter { it.place.isEmpty() }.flatMap { it.groups })
        branches = if (everywhere || vip.isEmpty()) rest
        else listOf(Branch(VIP, vip, again = vip.any { Tidy.group(it).place != VIP })) + rest.filter { it.place != VIP }
        // Two that are called the same are told apart by their kind of picture, or else by the provider's own name.
        for ((place, list) in if (flat) listOf(ALONE to groups) else branches.map { it.place to it.groups }) {
            for ((name, same) in list.groupBy { below(it, place) }) if (same.size > 1) {
                val ways = listOf<(NameParts) -> String>(
                    { p -> (listOf(name) + p.tags).joinToString(" ") },
                    // "UK Sport" is a VIP package and "UK Sport VIP" one of the UK's.
                    { p -> if (place != VIP || p.place == VIP) name else if (Names.saysWhere(p.title)) p.title else "${p.place} ${p.title}" }
                )
                val clear = ways.firstOrNull { way -> same.map { way(Tidy.group(it)) }.toSet().size == same.size }
                for (g in same) names[Pair(place, g)] = clear?.invoke(Tidy.group(g)) ?: Names.calm(Names.letters(g))
            }
        }
    }

    fun branchOf(group: String): Branch? = if (flat) null else branches.firstOrNull { group in it.groups }

    companion object {
        private const val FEW = 6
        private const val ALONE = "\u0000"
        const val VIP = "VIP"
    }
}
