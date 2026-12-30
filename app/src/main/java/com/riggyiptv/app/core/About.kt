package com.riggyiptv.app.core

/** What a provider tells about a film or a series besides its name: all of it, some of it, or nothing. */
data class About(
    val plot: String = "",
    val genres: List<String> = emptyList(),
    val cast: List<String> = emptyList(),
    val director: String = "",
    /** "2h 4m", "48 min" */
    val runtime: String = "",
    val age: String = "",
    val year: String = "",
    /** A wide picture. */
    val backdrop: String = "",
    /** The trailer's number on YouTube. */
    val trailer: String = ""
) {
    /** What isn't said here, as it's said about the other: two versions of the same film. */
    fun or(o: About?): About = if (o == null) this else copy(
        plot = plot.ifBlank { o.plot }, genres = genres.ifEmpty { o.genres }, cast = cast.ifEmpty { o.cast }, director = director.ifBlank { o.director }, runtime = runtime.ifBlank { o.runtime },
        age = age.ifBlank { o.age }, year = year.ifBlank { o.year }, backdrop = backdrop.ifBlank { o.backdrop }, trailer = trailer.ifBlank { o.trailer }
    )

    companion object {
        /** From the "info" of get_vod_info or get_series_info. */
        fun of(info: JsonValue): About {
            val secs = info["duration_secs"].int(0)
            val said = info["duration"].str().trim().ifEmpty { info["episode_run_time"].str().trim() }
            return About(
                plot = info["plot"].str().trim().ifBlank { info["description"].str().trim() },
                genres = several(info["genre"].str(), 3),
                cast = several(info["cast"].str().ifBlank { info["actors"].str() }, 5),
                director = several(info["director"].str(), 2).joinToString(", "),
                runtime = if (secs >= 60) minutes(secs / 60) else long(said),
                age = info["mpaa_rating"].str().ifBlank { info["age"].str() }.trim().takeIf { it.length <= 8 && !it.equals("NR", true) && it != "0" }.orEmpty(),
                year = Regex("(?:19|20)[0-9]{2}").find(info["releasedate"].str().ifBlank { info["releaseDate"].str() }.ifBlank { info["release_date"].str() })?.value.orEmpty(),
                backdrop = picture(info["backdrop_path"]),
                trailer = tube(info["youtube_trailer"].str()).ifEmpty { tube(info["trailer"].str()) }
            )
        }

        /** "dQw4w9WgXcQ", or one of the addresses it's in. */
        private fun tube(s: String): String = Regex("(?:^|v=|youtu\\.be/|/embed/|/v/|/shorts/)([A-Za-z0-9_-]{11})(?:$|[?&#/])").find(s.trim())?.groupValues?.get(1).orEmpty()

        /** "Drama, Crime" and "Drama / Crime", but not "Action & Adventure". Something that isn't a name is left out. */
        private fun several(s: String, most: Int): List<String> =
            if (s.trim().lowercase() in NOTHING) emptyList()
            else s.split(',', '/', '|', ';', '\n').map { it.trim() }.filter { it.isNotEmpty() && it.lowercase() !in NOTHING }.distinct().take(most)

        private val NOTHING = setOf("", "n/a", "null", "none", "unknown", "-")

        /** The first of several, or the only one. Some give only what comes after the film database's address. */
        private fun picture(v: JsonValue): String {
            val s = (if (v is JsonValue.Arr) v.items.map { it.str() } else listOf(v.str())).map { it.trim() }.firstOrNull { it.length > 5 } ?: return ""
            return if (s.startsWith("/") && !s.startsWith("//") && s.count { it == '/' } == 1) "https://image.tmdb.org/t/p/w1280$s" else if ("://" in s) s else ""
        }

        private fun minutes(m: Int) = if (m >= 60) "${m / 60}h" + (if (m % 60 > 0) " ${m % 60}m" else "") else "$m min"

        /** "02:04:11", "1:45", "48:00", "124", "124 min", "7440" (seconds) */
        private fun long(s: String): String {
            val clock = Regex("^([0-9]{1,3}):([0-9]{2})(:[0-9]{2})?$").find(s)
            val number = Regex("^([0-9]{1,5}) ?(?:min|mins|minutes|m)?\\.?$", RegexOption.IGNORE_CASE).find(s)
            val m = when {
                clock != null -> clock.groupValues.let { (_, a, b, c) -> if (c.isEmpty() && a.toInt() > 4) a.toInt() else a.toInt() * 60 + b.toInt() }
                number != null -> number.groupValues[1].toInt().let { if (it >= 1000) it / 60 else it }
                else -> return if (s.length <= 9 && s.any(Char::isDigit)) s else ""
            }
            return if (m > 0) minutes(m) else ""
        }
    }
}

/**
 * Most posters come from one film database, which has every picture in several sizes. Providers often link to a large one
 * or to the original, which can be several megabytes; one that's as large as it's shown is there much sooner.
 */
object PosterSize {
    private val which = Regex("(image\\.tmdb\\.org/t/p/)(original|w[0-9]+[a-z0-9_]*)/", RegexOption.IGNORE_CASE)
    private val widths = intArrayOf(92, 154, 185, 342, 500, 780, 1280)

    fun fit(url: String, width: Int): String {
        if (width <= 0 || !url.contains("image.tmdb.org/t/p/", ignoreCase = true)) return url
        val w = widths.firstOrNull { it >= width * 0.9 } ?: widths.last()
        return which.replaceFirst(url, "$1w$w/")
    }
}
