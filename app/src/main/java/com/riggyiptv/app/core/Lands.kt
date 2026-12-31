package com.riggyiptv.app.core

/**
 * The countries of a playlist. The largest ones have channels from all over the world, and most people watch those of one or two:
 * what's from elsewhere can then be left out. The same rules as in the iPhone app (Lands.swift).
 */
object Lands {
    /** What isn't from anywhere in particular: "24/7", "PPV", "KIDS", and what's for the whole world. */
    const val REST = ""

    /**
     * One name for every spelling of a country or an area: "GB" for "UK" and "ENG", "~AR" for "ARAB".
     * (Areas have a sign in front: "AR" is Arabic to a provider, and Argentina to everybody else.)
     */
    fun code(place: String): String = Names.flag(place) ?: areas[place] ?: REST

    /** Where a category is from. */
    fun of(category: String): String = code(Names.pin(Tidy.group(category)))

    private val areas = mapOf(
        "EN" to "~EN", "AR" to "~AR", "ARB" to "~AR", "ARAB" to "~AR", "MENA" to "~AR", "EX-YU" to "~EX-YU", "EXYU" to "~EX-YU", "YU" to "~EX-YU", "LATAM" to "~LATAM", "LAT" to "~LATAM", "LATINO" to "~LATAM",
        "AFR" to "~AFR", "ASIA" to "~ASIA", "SCAN" to "~NORDIC", "NORDIC" to "~NORDIC", "KU" to "~KU", "KURD" to "~KU", "CAR" to "~CAR"
    )
    private val called = mapOf(
        "~EN" to "English", "~AR" to "Arabic", "~EX-YU" to "Ex-Yugoslavia", "~LATAM" to "Latin America", "~AFR" to "Africa", "~ASIA" to "Asia", "~NORDIC" to "Nordic countries", "~KU" to "Kurdish", "~CAR" to "Caribbean"
    )
    fun name(code: String): String = if (code == REST) "Everything else" else called[code] ?: Names.country(place(code))

    /** What's in front of a category from there: "UK", "AR", "ARG". */
    fun place(code: String): String = if (code.startsWith("~")) code.drop(1) else if (code == "AR") "ARG" else code

    /** The countries of an area. */
    private val members: Map<String, Set<String>> = mapOf(
        "~EN" to "GB US IE CA AU NZ",
        "~AR" to "SA AE QA KW BH OM YE EG LY TN DZ MA IQ SY LB JO PS",
        "~EX-YU" to "RS HR BA SI ME MK XK",
        "~LATAM" to "MX CO CL PE VE DO PR CU EC UY PY BO CR PA GT AR",
        "~NORDIC" to "SE NO DK FI IS",
        "~AFR" to "SO ET KE NG GH ZA SN CM CI",
        "~ASIA" to "IN PK BD LK NP AF CN HK TW JP KR TH VN MY SG PH ID",
        "~CAR" to "DO PR CU"
    ).mapValues { it.value.split(' ').toSet() }

    /** Which languages people watch films in, besides their country's own: a provider calls them after the language's country, or after an area. */
    private val tongues: Map<String, Set<String>> = HashMap<String, HashSet<String>>().apply {
        fun say(t: String, lands: Collection<String>) { for (l in lands) getOrPut(l) { HashSet() } += t.split(' ') }
        fun say(t: String, lands: String) = say(t, lands.split(' '))
        say("~EN", "GB US IE CA AU NZ MT ZA NG GH KE SG PH IN HK MY")
        say("DE", "AT CH LU"); say("NL", "BE"); say("FR", "BE CH LU CA SN CM CI DZ MA TN"); say("IT", "CH")
        say("ES ~LATAM", "ES"); say("ES ~LATAM", members.getValue("~LATAM")); say("PT", "BR"); say("BR", "PT")
        say("GR", "CY"); say("RO", "MD"); say("RU", "BY KZ UA MD"); say("AL", "XK")
        for (a in listOf("~AR", "~EX-YU", "~NORDIC", "~AFR", "~ASIA", "~CAR")) say(a, members.getValue(a))
    }

    /** What there is when only some of them are wanted. */
    class Choice(codes: Collection<String>) {
        val wanted: Set<String> = codes.toSet()
        private val spoken: Set<String> = wanted.flatMapTo(HashSet()) { tongues[it].orEmpty() + it }.apply { remove(REST) }

        /** [watched]: channels, which are from a country. Films and series are in a language. */
        fun has(code: String, watched: Boolean): Boolean {
            if (code in wanted) return true
            if (code == REST) return false
            // An area has a place for all its countries, and a country is in its area.
            if (members[code]?.any { it in wanted } == true) return true
            if (wanted.any { members[it]?.contains(code) == true }) return true
            return !watched && (code in spoken || tongues[code]?.any { it in spoken } == true)
        }
    }

    /** One of them, and how much there is from it. */
    data class Land(
        val code: String, val channels: Int = 0, val films: Int = 0, val series: Int = 0,
        /** A language that comes along with one of the countries: it isn't chosen by itself. */
        val along: Boolean = false
    )

    /** All that a playlist has something from: its categories, and how much is in each. */
    fun all(live: List<Pair<String, Int>>, films: List<Pair<String, Int>> = emptyList(), series: List<Pair<String, Int>> = emptyList()): List<Land> {
        val known = LinkedHashMap<String, Land>()
        fun add(list: List<Pair<String, Int>>, more: Land.(Int) -> Land) { for ((g, n) in list) if (n > 0) { val c = of(g); known[c] = (known[c] ?: Land(c)).more(n) } }
        add(live) { copy(channels = channels + it) }
        val homes = known.keys.filter { it != REST }
        add(films) { copy(films = this.films + it) }
        add(series) { copy(series = this.series + it) }
        val whole = Choice(homes)
        return known.values.map { it.copy(along = it.code != REST && it.code !in homes && whole.has(it.code, false)) }
    }

    /** How much there is to see with these. */
    fun sum(all: List<Land>, choice: Choice): Land = all.fold(Land(REST)) { s, l ->
        val seen = choice.has(l.code, true); val understood = choice.has(l.code, false)
        s.copy(channels = s.channels + if (seen) l.channels else 0, films = s.films + if (understood) l.films else 0, series = s.series + if (understood) l.series else 0)
    }

    /** Those that come first when somebody chooses: where the TV is at home, what's been watched, and what it speaks. */
    fun likely(all: List<Land>, region: String, languages: List<String>, watched: List<String>): List<String> {
        val there = all.filter { !it.along && it.code != REST }.map { it.code }.toSet()
        val out = LinkedHashSet<String>()
        fun add(c: String) { if (c in there) out += c else members.entries.firstOrNull { c in it.value && it.key in there }?.let { out += it.key } }
        add(region.uppercase(java.util.Locale.ROOT))
        for (w in watched) if (w != REST) add(w)
        for (l in languages) { val r = l.substringAfterLast('-', ""); if (r.length == 2) add(r.uppercase(java.util.Locale.ROOT)) }
        return out.toList()
    }

    /** "UK and Malta", "UK, Malta and 3 more" */
    fun words(codes: List<String>): String {
        val n = codes.filter { it != REST }.map(::name)
        return when (n.size) {
            0 -> if (codes.isEmpty()) "None" else name(REST)
            1 -> n[0]
            2 -> "${n[0]} and ${n[1]}"
            3 -> "${n[0]}, ${n[1]} and ${n[2]}"
            else -> "${n[0]}, ${n[1]} and ${n.size - 2} more"
        }
    }

    /** The categories that aren't from any of these. */
    fun elsewhere(groups: Collection<String>, choice: Choice, watched: Boolean): Set<String> = groups.filterTo(HashSet()) { !choice.has(of(it), watched) }
}
