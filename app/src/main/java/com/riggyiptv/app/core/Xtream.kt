package com.riggyiptv.app.core

import java.net.URLDecoder
import java.net.URLEncoder

/** A problem the user can act on, with a message that is safe to show (never contains credentials). */
open class UserFacingException(message: String) : Exception(message)

/** Something answered, but not a provider's server: the right one may be behind the other kind of address. */
class NotXtreamException(message: String) : UserFacingException(message)

data class XtreamAuth(
    val status: String,
    val expiresAt: Long,
    val maxConnections: Int,
    val activeConnections: Int,
    val allowedFormats: List<String>,
    /** The provider's time zone (server_info.timezone), used to build catch-up URLs. */
    val serverTimezone: String = ""
)

data class XtreamLink(val server: String, val username: String, val password: String)

class XtreamAccount(server: String, val username: String, val password: String) {
    val base: String = XtreamUrls.normalizeServer(server)

    private fun enc(s: String) = URLEncoder.encode(s, "UTF-8")
    private val pathUser get() = enc(username)
    private val pathPass get() = enc(password)

    fun apiUrl(action: String? = null, extra: String = ""): String =
        "$base/player_api.php?username=${enc(username)}&password=${enc(password)}" +
            (if (action != null) "&action=$action" else "") + extra

    fun liveUrl(id: String, ext: String) = "$base/live/$pathUser/$pathPass/$id.${ext.ifBlank { "ts" }}"
    fun movieUrl(id: String, ext: String) = "$base/movie/$pathUser/$pathPass/$id.${ext.ifBlank { "mp4" }}"
    fun episodeUrl(id: String, ext: String) = "$base/series/$pathUser/$pathPass/$id.${ext.ifBlank { "mp4" }}"
    fun xmltvUrl() = "$base/xmltv.php?username=${enc(username)}&password=${enc(password)}"

    /** Catch-up stream: [start] is "yyyy-MM-dd:HH-mm" in the provider's time zone. */
    fun timeshiftUrl(streamId: String, start: String, durationMinutes: Int, ext: String = "ts") =
        "$base/timeshift/$pathUser/$pathPass/$durationMinutes/$start/$streamId.$ext"

    /** Older panels' catch-up address. */
    fun timeshiftPhpUrl(streamId: String, start: String, durationMinutes: Int) =
        "$base/streaming/timeshift.php?username=${enc(username)}&password=${enc(password)}&stream=$streamId&start=$start&duration=$durationMinutes"
}

object XtreamUrls {
    private val scheme = Regex("""^(https?)(?::/*|//+)(?=[^/])""", RegexOption.IGNORE_CASE)

    /**
     * Removes trailing slashes and API paths people often paste by mistake, and puts right what a remote or a
     * keyboard makes of the beginning: "Https://", "http:/", a space in the middle. Keeps the scheme and port.
     */
    fun normalizeServer(input: String): String {
        var s = input.filterNot { it.isWhitespace() }
        s = scheme.replace(s) { it.groupValues[1].lowercase() + "://" }
        for (suffix in listOf("/player_api.php", "/get.php", "/xmltv.php", "/panel_api.php")) {
            val i = s.indexOf(suffix, ignoreCase = true)
            if (i >= 0) s = s.substring(0, i)
        }
        s = s.substringBefore('?').trimEnd('/')
        return s
    }

    /**
     * The addresses to try for what was typed. Without a beginning the safe one comes first. A server that only answers
     * on https is also found from http://, but never the other way round: that would send the password openly.
     */
    fun candidates(input: String): List<String> {
        val s = normalizeServer(input)
        return when {
            s.startsWith("https://") -> listOf(s)
            s.startsWith("http://") -> listOf(s, "https://" + s.removePrefix("http://"))
            else -> listOf("https://$s", "http://$s")
        }
    }

    fun hasScheme(s: String) = s.trim().let { it.startsWith("http://", true) || it.startsWith("https://", true) }

    /** Recognises an Xtream "get.php?username=..&password=.." M3U link so it can be added as Xtream instead. */
    fun parseGetPhpLink(url: String): XtreamLink? {
        val trimmed = url.trim()
        val idx = trimmed.indexOf("/get.php", ignoreCase = true)
        if (idx < 0 || !hasScheme(trimmed)) return null
        val query = trimmed.substringAfter('?', "")
        val params = query.split('&').mapNotNull { p ->
            val k = p.substringBefore('=', "")
            if (k.isEmpty()) null else k.lowercase() to runCatching { URLDecoder.decode(p.substringAfter('='), "UTF-8") }.getOrDefault("")
        }.toMap()
        val user = params["username"].orEmpty()
        val pass = params["password"].orEmpty()
        if (user.isBlank() || pass.isBlank()) return null
        return XtreamLink(trimmed.substring(0, idx), user, pass)
    }

    fun chooseLiveExt(setting: LiveFormat, allowed: List<String>): String = when (setting) {
        LiveFormat.TS -> "ts"
        LiveFormat.HLS -> "m3u8"
        LiveFormat.AUTO -> {
            val a = allowed.map { it.lowercase() }
            when {
                a.isEmpty() || "ts" in a -> "ts"
                "m3u8" in a -> "m3u8"
                else -> a.first()
            }
        }
    }
}

/** Short words that come a hundred thousand times over ("mkv", "7.2", "2024") are kept once. */
internal object Once {
    private val kept = java.util.concurrent.ConcurrentHashMap<String, String>()
    fun of(s: String): String {
        if (s.length > 8) return s
        kept[s]?.let { return it }
        if (kept.size > 4_000) kept.clear()
        kept[s] = s
        return s
    }

    /** The same few categories stand together at thousands of things. */
    private val lists = java.util.concurrent.ConcurrentHashMap<List<String>, List<String>>()
    fun of(l: List<String>): List<String> {
        if (l.isEmpty()) return emptyList()
        lists[l]?.let { return it }
        if (lists.size > 4_000) lists.clear()
        val own = ArrayList(l)
        lists[own] = own
        return own
    }
}

object XtreamParser {
    private const val NOT_XTREAM =
        "The server didn't answer like an Xtream Codes server. Check the server address, including the port (for example http://example.com:8080)."

    fun parseAuth(v: JsonValue, nowMs: Long = System.currentTimeMillis()): XtreamAuth {
        val info = v["user_info"]
        if (info !is JsonValue.Obj) throw NotXtreamException(NOT_XTREAM)
        if (info["auth"].int(0) != 1) throw UserFacingException("Login refused. Check the username and password from your provider.")
        val status = info["status"].str()
        val expSecs = info["exp_date"].long(0L)
        val expiresAt = if (expSecs > 0) expSecs * 1000 else 0L
        when {
            status.equals("Expired", true) || (expiresAt in 1 until nowMs) ->
                throw UserFacingException("This provider account has expired" + (if (expiresAt > 0) " (${formatDate(expiresAt)})" else "") + ". Contact your provider to renew it.")
            status.equals("Banned", true) || status.equals("Disabled", true) ->
                throw UserFacingException("Your provider has disabled this account ($status).")
        }
        return XtreamAuth(
            status = status.ifBlank { "Active" },
            expiresAt = expiresAt,
            maxConnections = info["max_connections"].int(0),
            activeConnections = info["active_cons"].int(0),
            allowedFormats = info["allowed_output_formats"].list().map { it.str() }.filter { it.isNotBlank() },
            serverTimezone = v["server_info"]["timezone"].str()
        )
    }

    /** Everything there is, when only one category was asked for: this panel doesn't know the question. */
    fun isEverything(got: Int, all: Int): Boolean = all > 0 && got >= if (all > 50) all * 8 / 10 else all

    /** What to say about when an account runs out; nothing as long as that's more than a week away. */
    fun ending(expiresAt: Long, now: Long): String? {
        if (expiresAt <= 0 || expiresAt - now > 7 * 86_400_000L) return null
        val day = java.text.SimpleDateFormat("d MMMM", java.util.Locale.getDefault()).format(java.util.Date(expiresAt))
        if (expiresAt <= now) return "Your subscription ended on $day. Your provider can renew it."
        fun date(ms: Long) = java.util.Calendar.getInstance().apply { timeInMillis = ms; set(java.util.Calendar.HOUR_OF_DAY, 12); set(java.util.Calendar.MINUTE, 0) }.timeInMillis
        val days = Math.round((date(expiresAt) - date(now)) / 86_400_000.0).toInt()
        return "Your subscription ends " + when (days) { 0 -> "today."; 1 -> "tomorrow."; else -> "in $days days, on $day." }
    }

    /** The categories' names by their numbers, in the provider's own order. */
    fun parseCategories(v: JsonValue?): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        v?.list()?.forEach { c ->
            val id = c["category_id"].str()
            if (id.isNotEmpty()) out[id] = c["category_name"].str().ifBlank { "Other" }
        }
        return out
    }

    /**
     * The categories something is in, its first one first. Panels give one number, a list of them beside it, or a list
     * where the number should be.
     */
    private fun categoriesOf(item: JsonValue, cats: Map<String, String>, fallback: String): List<String> {
        val first = cats[item["category_id"].str()]
        val more = numbers(item["category_ids"])
        if (first != null && more.size < 2) return listOf(first)
        val out = ArrayList<String>(4)
        if (first != null) out += first else for (id in numbers(item["category_id"])) cats[id]?.let { if (it !in out) out += it }
        for (id in more) cats[id]?.let { if (it !in out) out += it }
        return if (out.isEmpty()) listOf(fallback) else out
    }

    /** [12, 340], "[12,340]" or 12. */
    private fun numbers(v: JsonValue): List<String> = when (v) {
        is JsonValue.Arr, is JsonValue.Obj -> v.list().map { it.str() }
        else -> v.str().let { s -> if (s.isEmpty()) emptyList() else if (s.all { it.isDigit() }) listOf(s) else s.split('[', ']', ',', ' ', '"').filter { it.isNotEmpty() } }
    }

    /**
     * Some panels list a thing once for every category that it's in: that's one thing, in all of them. The first
     * of them keeps its place in the list.
     */
    fun <T> once(items: List<T>, ref: (T) -> MediaRef, groups: (T) -> List<String>, put: (T, List<String>) -> T): List<T> {
        val at = HashMap<String, Int>(items.size * 4 / 3 + 1)
        val out = ArrayList<T>(items.size)
        for (x in items) {
            val id = ref(x).id
            val i = at[id]
            if (i == null) { at[id] = out.size; out += x; continue }
            val old = groups(out[i])
            val more = groups(x).filter { it !in old }
            if (more.isNotEmpty()) out[i] = put(out[i], old + more)
        }
        return out
    }

    fun onceLive(l: List<Channel>) = once(l, { it.ref }, { listOf(it.group) + it.also }) { c, g -> c.copy(also = Once.of(g.drop(1))) }
    fun onceMovies(l: List<Movie>) = once(l, { it.ref }, { listOf(it.group) + it.also }) { m, g -> m.copy(also = Once.of(g.drop(1))) }
    fun onceSeries(l: List<Series>) = once(l, { it.ref }, { listOf(it.group) + it.also }) { s, g -> s.copy(also = Once.of(g.drop(1))) }

    /** The categories that have something in them, in the provider's order; then any that it didn't list itself. */
    fun filled(cats: Map<String, String>, used: Map<String, *>, firstSeen: Sequence<String>): List<String> =
        orderedGroups(cats.values.asSequence().filter { it in used } + firstSeen)

    /** Everything that's read of a channel, a film or a series in a provider's list. */
    val LISTED = listOf("stream_id", "series_id", "num", "name", "category_id", "category_ids", "stream_icon", "cover", "epg_channel_id", "tv_archive", "tv_archive_duration",
        "container_extension", "rating", "year", "releaseDate", "release_date", "added", "last_modified")

    fun parseLive(item: JsonValue, playlistId: String, cats: Map<String, String>, ext: String): Channel? {
        val id = item["stream_id"].str()
        if (id.isBlank()) return null
        val groups = categoriesOf(item, cats, "Live TV")
        return Channel(
            ref = MediaRef(playlistId, ContentKind.LIVE, id, ext),
            name = oneLine(item["name"].str()).ifEmpty { "Channel $id" },
            group = groups[0], also = Once.of(groups.drop(1)),
            logo = item["stream_icon"].str(),
            epgId = item["epg_channel_id"].str(),
            number = item["num"].int(0),
            catchupDays = if (item["tv_archive"].int(0) == 1) item["tv_archive_duration"].int(0).let { if (it <= 0) 3 else it.coerceAtMost(Catchup.MOST_DAYS) } else 0,
            catchupType = if (item["tv_archive"].int(0) == 1) "xc" else ""
        )
    }

    fun parseMovie(item: JsonValue, playlistId: String, cats: Map<String, String>): Movie? {
        val id = item["stream_id"].str()
        if (id.isBlank()) return null
        val name = oneLine(item["name"].str()).ifEmpty { "Movie $id" }
        val groups = categoriesOf(item, cats, "Movies")
        return Movie(
            ref = MediaRef(playlistId, ContentKind.MOVIE, id, Once.of(item["container_extension"].str().ifBlank { "mp4" })),
            name = name,
            group = groups[0], also = Once.of(groups.drop(1)),
            poster = item["stream_icon"].str(),
            rating = Once.of(ratingOf(item["rating"])),
            year = Once.of(item["year"].str().ifBlank { M3uParser.yearOf(name) }),
            added = Fresh.time(item["added"].long())
            // What it's about is asked for when its page opens; see Repository.movieDetails.
        )
    }

    fun parseSeries(item: JsonValue, playlistId: String, cats: Map<String, String>): Series? {
        val id = item["series_id"].str()
        if (id.isBlank()) return null
        val release = item["releaseDate"].str().ifBlank { item["release_date"].str() }
        val groups = categoriesOf(item, cats, "Series")
        return Series(
            ref = MediaRef(playlistId, ContentKind.SERIES, id),
            name = oneLine(item["name"].str()).ifEmpty { "Series $id" },
            group = groups[0], also = Once.of(groups.drop(1)),
            poster = item["cover"].str(),
            rating = Once.of(ratingOf(item["rating"])),
            year = Once.of(release.take(4).takeIf { it.length == 4 && it.all(Char::isDigit) }.orEmpty()),
            added = Fresh.time(item["last_modified"].long())
            // What it's about comes with its episodes; see Repository.seasons.
        )
    }

    private fun ratingOf(v: JsonValue): String {
        val d = v.double(0.0)
        return if (d > 0) (if (d % 1.0 == 0.0) d.toInt().toString() else String.format(java.util.Locale.US, "%.1f", d)) else ""
    }

    /**
     * Parses get_series_info. Panels return episodes as {"1":[...],"2":[...]}, as [[...],[...]] or as a flat list;
     * all three are handled. Seasons are sorted and episodes ordered by number.
     */
    fun parseSeriesInfo(v: JsonValue, playlistId: String): List<Season> {
        val seasonNames = HashMap<Int, String>()
        v["seasons"].list().forEach { s ->
            val n = s["season_number"].int(-1)
            val name = s["name"].str()
            if (n >= 0 && name.isNotBlank()) seasonNames[n] = name
        }
        val episodes = ArrayList<Episode>()
        fun addEpisode(e: JsonValue, seasonHint: Int) {
            val id = e["id"].str()
            if (id.isBlank()) return
            val info = e["info"]
            val season = e["season"].int(seasonHint).let { if (it <= 0 && seasonHint > 0) seasonHint else it }
            val num = e["episode_num"].int(0)
            val secs = info["duration_secs"].int(0).let { if (it > 0) it else parseDuration(info["duration"].str()) }
            episodes += Episode(
                ref = MediaRef(playlistId, ContentKind.EPISODE, id, e["container_extension"].str().ifBlank { "mp4" }),
                title = oneLine(e["title"].str()).ifEmpty { "Episode $num" },
                season = season,
                number = num,
                plot = info["plot"].str(),
                image = info["movie_image"].str().ifBlank { info["cover_big"].str() },
                durationSecs = secs
            )
        }
        when (val eps = v["episodes"]) {
            is JsonValue.Obj -> eps.fields.forEach { (k, list) -> list.list().forEach { addEpisode(it, k.toIntOrNull() ?: 0) } }
            is JsonValue.Arr -> eps.items.forEachIndexed { i, x ->
                if (x is JsonValue.Arr) x.items.forEach { addEpisode(it, i + 1) } else addEpisode(x, 0)
            }
            else -> Unit
        }
        return episodes.groupBy { it.season }
            .toSortedMap()
            .map { (n, eps) -> Season(n, seasonNames[n] ?: if (n == 0) "Specials" else "Season $n", eps.sortedBy { it.number }) }
    }

    /**
     * Parses get_simple_data_table: the provider's programme list for one channel, including past
     * programmes and whether each one has a recording. Titles/descriptions are usually base64.
     */
    fun parseEpgTable(v: JsonValue, channelId: String): List<Programme> =
        v["epg_listings"].list().mapNotNull { e ->
            val start = e["start_timestamp"].long(0L) * 1000
            val stop = e["stop_timestamp"].long(0L) * 1000
            if (start <= 0 || stop <= start) return@mapNotNull null
            Programme(
                channelId = channelId,
                start = start,
                stop = stop,
                title = oneLine(Base64Text.decodeIfEncoded(e["title"].str())).ifEmpty { "Programme" },
                description = Base64Text.decodeIfEncoded(e["description"].str()).trim(),
                hasArchive = e["has_archive"].int(0) == 1,
                serverStart = Catchup.xtreamStartFromServer(e["start"].str())
            )
        }.distinctBy { it.start }.sortedBy { it.start }

    fun parseDuration(s: String): Int {
        val parts = s.trim().split(':').mapNotNull { it.toIntOrNull() }
        return when (parts.size) {
            3 -> parts[0] * 3600 + parts[1] * 60 + parts[2]
            2 -> parts[0] * 60 + parts[1]
            else -> 0
        }
    }

    fun formatDate(ms: Long): String =
        java.text.SimpleDateFormat("d MMM yyyy", java.util.Locale.UK).format(java.util.Date(ms))
}
