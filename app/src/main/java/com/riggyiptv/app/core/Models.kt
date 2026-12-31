package com.riggyiptv.app.core

import java.security.MessageDigest

enum class PlaylistType(val label: String) {
    XTREAM("Xtream Codes"),
    M3U_URL("M3U playlist"),
    M3U_FILE("M3U file")
}

enum class ContentKind { LIVE, MOVIE, SERIES, EPISODE, CATCHUP }

/** Live stream container to request from Xtream servers. AUTO follows the account's allowed formats. */
enum class LiveFormat(val label: String) { AUTO("Automatic"), TS("MPEG-TS"), HLS("HLS") }

data class Playlist(
    val id: String,
    val name: String,
    val type: PlaylistType,
    /** Xtream server address, M3U URL, or (for M3U_FILE) the private file name inside app storage. */
    val source: String,
    val username: String = "",
    val password: String = "",
    /** Optional XMLTV address entered by the user. Empty = use the provider's guide if it has one. */
    val epgUrl: String = "",
    val addedAt: Long = 0L,
    /** Account expiry reported by an Xtream server, epoch ms. 0 = unknown / unlimited. */
    val expiresAt: Long = 0L,
    /** Guide address advertised inside an M3U header (url-tvg / x-tvg-url). */
    val advertisedEpgUrl: String = "",
    /** So many minutes later than the provider's guide says is when programmes really are; less than 0 for earlier. */
    val guideShift: Int = 0
) {
    val isInsecureHttp: Boolean get() = type != PlaylistType.M3U_FILE && source.trim().startsWith("http://", ignoreCase = true)
    fun secrets(): List<String> = listOf(password, username).filter { it.length >= 3 }
}

/**
 * A reference to something playable or browsable. Stream URLs for Xtream items are rebuilt from
 * the playlist credentials when needed, so URLs containing passwords are never stored.
 */
data class MediaRef(
    val playlistId: String,
    val kind: ContentKind,
    val id: String,
    val ext: String = "",
    /** Full stream URL, only for M3U items (the playlist itself contains it). */
    val directUrl: String = "",
    val userAgent: String = "",
    val referrer: String = ""
) {
    val key: String get() = "$playlistId|${kind.name}|$id"

    /** The same thing, whatever else is known about it. Quicker than comparing keys, for lists of sixty thousand. */
    fun same(o: MediaRef?): Boolean = o != null && id == o.id && kind == o.kind && playlistId == o.playlistId
}

data class Channel(
    val ref: MediaRef,
    val name: String,
    val group: String,
    val logo: String = "",
    val epgId: String = "",
    val number: Int = 0,
    /** Days of catch-up the provider keeps for this channel (0 = none). */
    val catchupDays: Int = 0,
    /** M3U catch-up mode ("default", "append", "shift", "flussonic", "xc"); Xtream channels use "xc". */
    val catchupType: String = "",
    /** M3U catch-up URL template (catchup-source). */
    val catchupSource: String = "",
    /** The other categories it's in: a VIP package is often made of channels that have a place of their own too. */
    val also: List<String> = emptyList()
) {
    val hasCatchup: Boolean get() = catchupDays > 0
    fun isIn(category: String) = group == category || category in also
}

data class Movie(
    val ref: MediaRef,
    val name: String,
    val group: String,
    val poster: String = "",
    val rating: String = "",
    val year: String = "",
    val plot: String = "",
    val also: List<String> = emptyList(),
    /** When the provider added it, in seconds; 0 if it doesn't say. */
    val added: Int = 0
) {
    fun isIn(category: String) = group == category || category in also
}

data class Series(
    val ref: MediaRef,
    val name: String,
    val group: String,
    val poster: String = "",
    val rating: String = "",
    val year: String = "",
    val plot: String = "",
    val also: List<String> = emptyList(),
    /** When it was last changed, which is when an episode came; in seconds, 0 if the provider doesn't say. */
    val added: Int = 0
)

data class Episode(
    val ref: MediaRef,
    val title: String,
    val season: Int,
    val number: Int,
    val plot: String = "",
    val image: String = "",
    val durationSecs: Int = 0
)

data class Season(val number: Int, val name: String, val episodes: List<Episode>)

data class Programme(
    val channelId: String,
    val start: Long,
    val stop: Long,
    val title: String,
    val description: String = "",
    /** Provider says a recording exists (Xtream get_simple_data_table "has_archive"). */
    val hasArchive: Boolean = false,
    /** Start time in the provider's own clock, "yyyy-MM-dd:HH-mm", for Xtream timeshift URLs. */
    val serverStart: String = "",
    /** Where the guide keeps the description, for programmes from there; see [EpgData.about]. */
    val words: Int = 0
) {
    /** The same programme so many minutes later, by the provider's own clock too, which recordings are asked for with. */
    fun moved(minutes: Int): Programme = if (minutes == 0) this else copy(
        start = start + minutes * 60_000L, stop = stop + minutes * 60_000L, serverStart = if (serverStart.isEmpty()) "" else Catchup.moveStart(serverStart, minutes)
    )
    fun isOnAt(t: Long) = t in start until stop
    /** How far through it is, 0..1. */
    fun progressAt(t: Long): Float = ((t - start).toFloat() / (stop - start).coerceAtLeast(1L)).coerceIn(0f, 1f)
}

/** Something the user watched; position is used to resume movies and episodes. */
data class WatchEntry(
    val ref: MediaRef,
    val title: String,
    val subtitle: String = "",
    val image: String = "",
    val positionMs: Long = 0L,
    val durationMs: Long = 0L,
    val updatedAt: Long = 0L,
    /** For episodes: the parent series key, so "continue watching" can open the series. */
    val parentId: String = "",
    /** It was taken away from "Continue watching". Watching it again, or another episode of the same series, brings it back. */
    val aside: Boolean = false
) {
    val progress: Float
        get() = if (durationMs > 0) (positionMs.toFloat() / durationMs).coerceIn(0f, 1f) else 0f
}

data class Favourite(
    val ref: MediaRef,
    val title: String,
    val image: String = "",
    val group: String = "",
    val addedAt: Long = 0L
)

/** How the app is laid out: the sections along the bottom with their lists above, or a menu down the side. */
enum class AppLayout(val label: String) { CLASSIC("Classic box"), MODERN("Modern") }

/** How a picture is shown that isn't as wide as the TV, or wider. */
enum class PictureSize(val label: String) { WHOLE("whole picture"), FILLED("fills the screen, edges cut off"), STRETCHED("stretched to fill the screen") }

/** How large subtitles are. */
enum class WordSize(val label: String, val times: Float) { SMALL("Small", 0.8f), NORMAL("Normal", 1f), LARGE("Large", 1.3f), LARGEST("Very large", 1.65f) }

/** Subtitles that were turned on: their language ("en"; nothing when it isn't said) and what they're called, if there's more to say. */
data class SubtitleChoice(val language: String = "", val name: String = "") {
    fun saved() = "$language|$name"
    companion object { fun load(s: String) = SubtitleChoice(s.substringBefore('|'), s.substringAfter('|', "")) }
}

data class AppSettings(
    val activePlaylistId: String = "",
    val liveFormat: LiveFormat = LiveFormat.AUTO,
    val use24h: Boolean = true,
    val layout: AppLayout = AppLayout.CLASSIC,
    /** The weather on the home, and for which town ([Town.saved]); empty is the town of the device's time zone. */
    val weather: Boolean = true,
    val town: String = "",
    /** The TV changes to the speed of what's playing (see Pace.kt). */
    val matchPace: Boolean = false,
    /** Dolby and DTS aren't sent on as they are, but worked out by the app. */
    val plainSound: Boolean = false,
    /** Loud and quiet channels are played equally loud (see Evener.kt). */
    val evenSound: Boolean = false,
    /** The next episode begins by itself when one ends. */
    val autoplayNext: Boolean = true,
    /** The app opens with the channel that was on last. */
    val openLast: Boolean = false,
    /** The version whose news has been read. */
    val newsRead: String = "",
    /** By how many milliseconds the sound is later than the picture, for everything and for some channels and films besides. */
    val lips: Int = 0,
    val lipsOf: Map<String, Int> = emptyMap(),
    /** The language the sound was put to last, and which subtitles are on for which films, series and channels ([SubtitleChoice]). */
    val soundIn: String = "",
    val subtitlesOf: Map<String, String> = emptyMap(),
    val words: WordSize = WordSize.NORMAL,
    /** Subtitles have a dark box behind them, not only a black line around them. */
    val wordsBoxed: Boolean = false,
    val picture: PictureSize = PictureSize.WHOLE,
    /** The playlists whose favourite channels were put in an order of their own; in all others they're as the provider has them. */
    val ownOrder: Set<String> = emptySet(),
    /** The countries that are shown of a playlist (see Lands.kt); all of them where nothing was chosen. And the playlists that were asked about. */
    val landsOf: Map<String, List<String>> = emptyMap(),
    val landsAsked: Set<String> = emptySet()
)

/** "el" is "Greek"; what isn't known stays as it is. */
fun languageName(code: String): String = runCatching { java.util.Locale.forLanguageTag(code).getDisplayLanguage(java.util.Locale.ENGLISH) }.getOrNull().orEmpty().ifBlank { code }

/** Something that's remembered for each of the last few hundred. */
private fun <T> Map<String, T>.remembering(key: String, v: T?): Map<String, T> {
    val rest = this - key
    if (v == null) return rest
    return (if (rest.size >= 300) rest.entries.drop(rest.size - 299).associate { it.key to it.value } else rest) + (key to v)
}

/** Subtitles are on for this one from now on, or off again. */
fun AppSettings.withSubtitles(key: String, to: SubtitleChoice?): AppSettings = copy(subtitlesOf = subtitlesOf.remembering(key, to?.saved()))

/** The sound for one channel or for everything, moved to [to] ms after the picture. Only the last few hundred are kept. */
fun AppSettings.withLips(key: String?, to: Int): AppSettings {
    val ms = to.coerceIn(-MOST_LIPS, MOST_LIPS)
    return if (key == null) copy(lips = ms) else copy(lipsOf = lipsOf.remembering(key, ms.takeIf { it != 0 }))
}
const val MOST_LIPS = 3_000

/** What sound, its loudness and its distance from the picture are remembered by: a recording is like its channel, and episodes are like each other. */
fun soundKey(ref: MediaRef, parentId: String): String = when (ref.kind) {
    ContentKind.CATCHUP -> "${ref.playlistId}|${ContentKind.LIVE}|${ref.id.substringBefore('|')}"
    else -> parentId.ifBlank { ref.key }
}

/** "150 ms later" */
fun lipsText(ms: Int): String = if (ms == 0) "as it comes" else "${kotlin.math.abs(ms)} ms " + if (ms > 0) "later" else "sooner"

data class LiveLibrary(val channels: List<Channel>, val groups: List<String>)
data class VodLibrary(val movies: List<Movie>, val groups: List<String>)
data class SeriesLibrary(val series: List<Series>, val groups: List<String>)

/** Whether something is in a category that isn't hidden. */
private fun isSeen(group: String, also: List<String>, hidden: Set<String>) = group !in hidden || also.any { it !in hidden }

/** The list without the categories that are hidden. */
fun LiveLibrary.without(hidden: Set<String>) = if (hidden.isEmpty()) this else LiveLibrary(channels.filter { isSeen(it.group, it.also, hidden) }, groups.filterNot { it in hidden })
fun VodLibrary.without(hidden: Set<String>) = if (hidden.isEmpty()) this else VodLibrary(movies.filter { isSeen(it.group, it.also, hidden) }, groups.filterNot { it in hidden })
fun SeriesLibrary.without(hidden: Set<String>) = if (hidden.isEmpty()) this else SeriesLibrary(series.filter { isSeen(it.group, it.also, hidden) }, groups.filterNot { it in hidden })

private val digests = object : ThreadLocal<MessageDigest>() { override fun initialValue(): MessageDigest = MessageDigest.getInstance("SHA-1") }

/** A playlist without numbers for its channels needs one for each of them, and can have a hundred thousand. */
fun stableId(text: String): String {
    val digest = digests.get()!!.digest(text.toByteArray(Charsets.UTF_8))
    val out = CharArray(20)
    for (i in 0 until 10) { val b = digest[i].toInt(); out[i * 2] = HEX[b shr 4 and 15]; out[i * 2 + 1] = HEX[b and 15] }
    return String(out)
}
private const val HEX = "0123456789abcdef"

/** Groups in first-seen order, which matches the provider's own ordering. */
fun orderedGroups(groups: Sequence<String>): List<String> = LinkedHashSet<String>().apply { groups.forEach { add(it) } }.toList()

/** What's in every category, in the list's order. What is in several categories is found in each of them. */
inline fun <T> shelved(items: List<T>, group: (T) -> String, also: (T) -> List<String>): Map<String, List<T>> {
    val out = HashMap<String, ArrayList<T>>()
    for (x in items) {
        out.getOrPut(group(x)) { ArrayList() } += x
        for (g in also(x)) out.getOrPut(g) { ArrayList() } += x
    }
    return out
}

/** How many things every category has. */
inline fun <T> tally(items: List<T>, group: (T) -> String, also: (T) -> List<String>): Map<String, Int> {
    val out = HashMap<String, Int>()
    for (x in items) {
        val g = group(x)
        out[g] = (out[g] ?: 0) + 1
        for (a in also(x)) out[a] = (out[a] ?: 0) + 1
    }
    return out
}
