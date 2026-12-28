package com.riggyiptv.app.core

data class M3uEntry(
    val name: String,
    val url: String,
    val group: String = "",
    val logo: String = "",
    val tvgId: String = "",
    val tvgName: String = "",
    val userAgent: String = "",
    val referrer: String = "",
    val catchupType: String = "",
    val catchupDays: Int = 0,
    val catchupSource: String = ""
)

data class M3uResult(val entries: List<M3uEntry>, val epgUrl: String)

/** Everything an M3U playlist contains, split into live channels, movies and series. */
data class M3uLibrary(
    val live: LiveLibrary,
    val movies: VodLibrary,
    val series: SeriesLibrary,
    val seasons: Map<String, List<Season>>,
    val epgUrl: String
) {
    val isEmpty: Boolean get() = live.channels.isEmpty() && movies.movies.isEmpty() && series.series.isEmpty()
}

object M3uParser {
    private val vodExtensions = setOf("mp4", "mkv", "avi", "mov", "webm", "m4v", "wmv", "flv")

    fun parse(text: String): M3uResult = parse(text.lineSequence())

    fun parse(lines: Sequence<String>): M3uResult {
        val out = ArrayList<M3uEntry>()
        return M3uResult(out, read(lines) { out += it })
    }

    /**
     * Goes through the lines one by one and gives each entry to [take] as it comes, so that a very large playlist is never
     * in the memory as a whole. Returns the address of the guide.
     */
    fun read(lines: Sequence<String>, take: (M3uEntry) -> Unit): String {
        // Thousands of entries are in the same few groups.
        val groups = HashMap<String, String>()
        fun group(g: String) = if (g.isEmpty()) "" else groups.getOrPut(g) { g }
        var epgUrl = ""
        var pending: M3uEntry? = null
        var extGroup = ""
        var ua = ""
        var ref = ""
        var first = true
        var defType = ""; var defDays = 0; var defSource = ""
        for (raw in lines) {
            val line = (if (first) raw.removePrefix("\uFEFF") else raw).trim()
            first = false
            if (line.isEmpty()) continue
            when {
                line.startsWith("#EXTM3U", ignoreCase = true) -> {
                    val attrs = attributes(line)
                    val tvg = attrs["url-tvg"] ?: attrs["x-tvg-url"] ?: attrs["tvg-url"] ?: ""
                    if (epgUrl.isEmpty() && tvg.isNotBlank()) epgUrl = tvg.split(',').first().trim()
                    defType = (attrs["catchup"] ?: attrs["catchup-type"]).orEmpty()
                    defDays = (attrs["catchup-days"] ?: attrs["timeshift"]).orEmpty().toIntOrNull() ?: 0
                    defSource = attrs["catchup-source"].orEmpty()
                }
                line.startsWith("#EXTINF", ignoreCase = true) -> {
                    val sep = separatorIndex(line)
                    val head = if (sep >= 0) line.substring(0, sep) else line
                    val title = if (sep >= 0) line.substring(sep + 1).trim() else ""
                    val attrs = attributes(head)
                    val tvgName = attrs["tvg-name"].orEmpty()
                    val cType = (attrs["catchup"] ?: attrs["catchup-type"]).orEmpty().ifBlank { defType }
                    var cDays = (attrs["catchup-days"] ?: attrs["timeshift"] ?: attrs["tvg-rec"]).orEmpty().toIntOrNull() ?: defDays
                    if (cDays <= 0 && cType.isNotBlank()) cDays = 7
                    pending = M3uEntry(
                        name = title.ifBlank { tvgName }.ifBlank { "Channel" },
                        url = "",
                        group = group(attrs["group-title"].orEmpty()),
                        logo = attrs["tvg-logo"] ?: attrs["logo"] ?: "",
                        tvgId = attrs["tvg-id"].orEmpty(),
                        tvgName = tvgName,
                        catchupType = if (cDays > 0) cType.ifBlank { "shift" } else "",
                        catchupDays = cDays.coerceIn(0, Catchup.MOST_DAYS),
                        catchupSource = attrs["catchup-source"].orEmpty().ifBlank { defSource }
                    )
                    extGroup = ""; ua = ""; ref = ""
                }
                line.startsWith("#EXTGRP:", ignoreCase = true) -> extGroup = group(line.substringAfter(':').trim())
                line.startsWith("#EXTVLCOPT:", ignoreCase = true) -> {
                    val opt = line.substringAfter(':')
                    val key = opt.substringBefore('=').trim().lowercase()
                    val value = opt.substringAfter('=', "").trim()
                    if (key == "http-user-agent") ua = value
                    if (key == "http-referrer" || key == "http-referer") ref = value
                }
                line.startsWith("#") -> Unit
                // The lines of a web page, which is what an address gives when a login has run out, are no channels.
                pending == null && !isAddress(line) -> Unit
                else -> {
                    val (url, pipeUa, pipeRef) = splitPipeHeaders(line)
                    val base = pending ?: M3uEntry(name = nameFromUrl(url), url = "")
                    take(base.copy(
                        url = url,
                        group = base.group.ifBlank { extGroup },
                        userAgent = pipeUa.ifBlank { ua },
                        referrer = pipeRef.ifBlank { ref }
                    ))
                    pending = null; extGroup = ""; ua = ""; ref = ""
                }
            }
        }
        return epgUrl
    }

    /** "http://…", "udp://@…". */
    private fun isAddress(line: String): Boolean {
        val i = line.indexOf("://")
        return i in 2..12 && (0 until i).all { line[it].let { c -> c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9' || c == '+' || c == '-' || c == '.' } }
    }

    /** Index of the comma that separates EXTINF attributes from the title, ignoring commas inside quotes. */
    internal fun separatorIndex(line: String): Int {
        var inQuotes = false
        for (i in line.indices) {
            val c = line[i]
            if (c == '"') inQuotes = !inQuotes
            else if (c == ',' && !inQuotes) return i
        }
        return -1
    }

    // Asked for every line of a playlist, or for every film of a list. An expression for each of them would take a TV
    // longer than everything else together, and more memory than the list, so these go through the letters by hand.

    /** What is written as name="value". */
    internal fun attributes(text: String): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        var from = 0
        while (true) {
            val e = text.indexOf("=\"", from)
            if (e < 0) return out
            var a = e
            while (a > from && text[a - 1].let { it in 'a'..'z' || it in 'A'..'Z' || it in '0'..'9' || it == '-' || it == '_' }) a--
            if (a == e) { from = e + 1; continue }
            val end = text.indexOf('"', e + 2)
            if (end < 0) return out
            out[text.substring(a, e).lowercase()] = text.substring(e + 2, end).trim()
            from = end + 1
        }
    }

    internal class EpisodeName(val series: String, val season: Int, val number: Int, val rest: String)

    /** "Show Name S02E05 - The Trip", also as "s2 e5" or "S02.E05". */
    internal fun episode(name: String): EpisodeName? {
        fun digits(at: Int): Int { var k = at; while (k < name.length && name[k] in '0'..'9') k++; return k - at }
        fun between(c: Char) = c == ' ' || c == '.' || c == '_' || c == '-' || c.isWhitespace() || c == '\u00A0'
        for (i in name.indices) {
            if (name[i] != 'S' && name[i] != 's') continue
            val s = digits(i + 1)
            if (s !in 1..2) continue
            var k = i + 1 + s
            while (k < name.length && between(name[k])) k++
            if (k >= name.length || name[k] != 'E' && name[k] != 'e') continue
            val e = digits(k + 1)
            val end = k + 1 + e
            if (e !in 1..3 || end < name.length && (name[end].isLetterOrDigit() || name[end] == '_')) continue
            var a = i
            while (a > 0 && (between(name[a - 1]) || name[a - 1] == '|' || name[a - 1] == ':')) a--
            return EpisodeName(name.substring(0, a), name.substring(i + 1, i + 1 + s).toInt(), name.substring(k + 1, end).toInt(), name.substring(end))
        }
        return null
    }

    /** Kodi-style "url|User-Agent=x&Referer=y" headers. */
    private fun splitPipeHeaders(line: String): Triple<String, String, String> {
        val idx = line.indexOf('|')
        if (idx < 0) return Triple(line, "", "")
        var ua = ""; var ref = ""
        line.substring(idx + 1).split('&').forEach { part ->
            val k = part.substringBefore('=').trim().lowercase()
            val v = part.substringAfter('=', "").trim()
            if (k == "user-agent") ua = v
            if (k == "referer" || k == "referrer") ref = v
        }
        return Triple(line.substring(0, idx), ua, ref)
    }

    private fun nameFromUrl(url: String): String =
        url.substringBefore('?').trimEnd('/').substringAfterLast('/').ifBlank { "Stream" }

    fun kindOf(url: String): ContentKind {
        val lower = url.lowercase().substringBefore('?')
        if ("/movie/" in lower) return ContentKind.MOVIE
        if ("/series/" in lower) return ContentKind.EPISODE
        if ("/live/" in lower) return ContentKind.LIVE
        val ext = lower.substringAfterLast('/').substringAfterLast('.', "")
        return if (ext in vodExtensions) ContentKind.MOVIE else ContentKind.LIVE
    }

    fun toLibrary(playlistId: String, result: M3uResult): M3uLibrary = Sorter(playlistId).also { r -> result.entries.forEach(r::add) }.library(result.epgUrl)

    /** Reads a playlist straight into what's shown. */
    fun library(playlistId: String, lines: Sequence<String>): M3uLibrary { val r = Sorter(playlistId); return r.library(read(lines, r::add)) }

    /** Puts entries where they belong as they come: live, films or series (episodes by names like "Name S01E02"). */
    private class Sorter(private val playlistId: String) {
        private val channels = ArrayList<Channel>()
        private val movies = ArrayList<Movie>()
        // series name -> season -> episodes
        private val seriesMap = LinkedHashMap<String, MutableMap<Int, MutableList<Episode>>>()
        private val seriesMeta = HashMap<String, Pair<String, String>>() // name -> (group, poster)
        private var number = 0
        // The same stream URL often appears in several groups; IDs must still be unique per item.
        private val seen = HashMap<String, Int>()

        fun add(e: M3uEntry) {
            val base = stableId(e.url)
            val n = seen[base] ?: 0
            seen[base] = n + 1
            val id = if (n == 0) base else "$base-$n"
            val ext = Once.of(e.url.substringBefore('?').substringAfterLast('/').substringAfterLast('.', ""))
            when (kindOf(e.url)) {
                ContentKind.LIVE -> {
                    number++
                    channels += Channel(
                        ref = MediaRef(playlistId, ContentKind.LIVE, id, ext, e.url, e.userAgent, e.referrer),
                        name = e.name, group = e.group.ifBlank { "Uncategorised" }, logo = e.logo,
                        epgId = e.tvgId, number = number,
                        catchupDays = e.catchupDays, catchupType = e.catchupType, catchupSource = e.catchupSource
                    )
                }
                ContentKind.MOVIE -> movies += Movie(
                    ref = MediaRef(playlistId, ContentKind.MOVIE, id, ext, e.url, e.userAgent, e.referrer),
                    name = e.name, group = e.group.ifBlank { "Movies" }, poster = e.logo,
                    year = Once.of(yearOf(e.name))
                )
                else -> {
                    val m = episode(e.name)
                    val seriesName = m?.series?.trim()?.trimEnd('-', '|', ':', '.')?.trim()
                        ?.ifBlank { null } ?: e.group.ifBlank { "Series" }
                    val season = m?.season ?: 1
                    val seasons = seriesMap.getOrPut(seriesName) { sortedMapOf() }
                    val list = seasons.getOrPut(season) { ArrayList() }
                    val epNum = m?.number ?: (list.size + 1)
                    val rest = m?.rest?.trim()?.trimStart('-', ':', '|', '.')?.trim().orEmpty()
                    list += Episode(
                        ref = MediaRef(playlistId, ContentKind.EPISODE, id, ext, e.url, e.userAgent, e.referrer),
                        title = rest.ifBlank { "Episode $epNum" }, season = season, number = epNum, image = e.logo
                    )
                    if (seriesName !in seriesMeta) seriesMeta[seriesName] = e.group.ifBlank { "Series" } to e.logo
                }
            }
        }

        fun library(epgUrl: String): M3uLibrary {
            val series = ArrayList<Series>()
            val seasonsBySeries = HashMap<String, List<Season>>()
            for ((name, seasons) in seriesMap) {
                val sid = stableId("series:$name")
                val (group, poster) = seriesMeta[name] ?: ("Series" to "")
                series += Series(MediaRef(playlistId, ContentKind.SERIES, sid), name, group, poster)
                seasonsBySeries[sid] = seasons.map { (n, eps) -> Season(n, "Season $n", eps.sortedBy { it.number }) }
            }
            return M3uLibrary(
                live = LiveLibrary(channels, orderedGroups(channels.asSequence().map { it.group })),
                movies = VodLibrary(movies, orderedGroups(movies.asSequence().map { it.group })),
                series = SeriesLibrary(series, orderedGroups(series.asSequence().map { it.group })),
                seasons = seasonsBySeries,
                epgUrl = epgUrl
            )
        }
    }

    /** The "2024" of "A Film (2024)". */
    fun yearOf(name: String): String {
        var i = name.indexOf('(')
        while (i >= 0 && i + 5 < name.length) {
            if (name[i + 5] == ')' && (name[i + 1] == '1' && name[i + 2] == '9' || name[i + 1] == '2' && name[i + 2] == '0') && name[i + 3] in '0'..'9' && name[i + 4] in '0'..'9') return name.substring(i + 1, i + 5)
            i = name.indexOf('(', i + 1)
        }
        return ""
    }
}
