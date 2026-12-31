package com.riggyiptv.app.ui

import android.app.Application
import android.net.Uri
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.referentialEqualityPolicy
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.riggyiptv.app.core.About
import com.riggyiptv.app.core.AppSettings
import com.riggyiptv.app.core.Catchup
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.EpgData
import com.riggyiptv.app.core.EpgMatcher
import com.riggyiptv.app.core.Episode
import com.riggyiptv.app.core.Errors
import com.riggyiptv.app.core.Favourite
import com.riggyiptv.app.core.FilmVersion
import com.riggyiptv.app.core.Finder
import com.riggyiptv.app.core.Following
import com.riggyiptv.app.core.Fresh
import com.riggyiptv.app.core.GoingOn
import com.riggyiptv.app.core.Lands
import com.riggyiptv.app.core.Library
import com.riggyiptv.app.core.LiveFormat
import com.riggyiptv.app.core.LiveLibrary
import com.riggyiptv.app.core.MediaRef
import com.riggyiptv.app.core.Movie
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.NextUp
import com.riggyiptv.app.core.Pin
import com.riggyiptv.app.core.Playlist
import com.riggyiptv.app.core.PlaylistType
import com.riggyiptv.app.core.Programme
import com.riggyiptv.app.core.Reminder
import com.riggyiptv.app.core.Reminders
import com.riggyiptv.app.core.Season
import com.riggyiptv.app.core.Series
import com.riggyiptv.app.core.SeriesLibrary
import com.riggyiptv.app.core.SubtitleChoice
import com.riggyiptv.app.core.Tidy
import com.riggyiptv.app.core.Tonight
import com.riggyiptv.app.core.Town
import com.riggyiptv.app.core.UserFacingException
import com.riggyiptv.app.core.VodLibrary
import com.riggyiptv.app.core.WatchEntry
import com.riggyiptv.app.core.Weather
import com.riggyiptv.app.core.WordSize
import com.riggyiptv.app.core.ChannelVersion
import com.riggyiptv.app.core.Versions
import com.riggyiptv.app.core.XtreamParser
import com.riggyiptv.app.core.XtreamUrls
import com.riggyiptv.app.core.soundKey
import com.riggyiptv.app.core.withLips
import com.riggyiptv.app.core.withSubtitles
import com.riggyiptv.app.core.shelved
import com.riggyiptv.app.core.tally
import com.riggyiptv.app.core.without
import com.riggyiptv.app.BuildConfig
import com.riggyiptv.app.core.Pairing
import com.riggyiptv.app.core.PairingIdentity
import com.riggyiptv.app.core.RemotePlaylist
import com.riggyiptv.app.data.Newest
import com.riggyiptv.app.data.PairingRelay
import com.riggyiptv.app.data.Quiet
import com.riggyiptv.app.data.Repository
import com.riggyiptv.app.data.Update
import com.riggyiptv.app.data.VpnMonitor
import com.riggyiptv.app.data.WeatherSource
import com.riggyiptv.app.player.Languages
import com.riggyiptv.app.player.PlayItem
import com.riggyiptv.app.player.Playback
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel as Line
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

enum class Section(val label: String) {
    HOME("Home"), LIVE("Live TV"), GUIDE("TV Guide"), CATCHUP("Catch-up"), MOVIES("Movies"), SERIES("Series"),
    FAVOURITES("Favourites"), RECENT("Recently Watched"), PLAYLISTS("Playlists"), VPN("VPN"),
    SETTINGS("Settings"), SEARCH("Search")
}

sealed class Screen(val section: Section) {
    data class Top(val s: Section) : Screen(s)
    data class MovieDetail(val movie: Movie) : Screen(Section.MOVIES)
    data class SeriesDetail(val series: Series) : Screen(Section.SERIES)
    data class EditPlaylist(val playlistId: String?) : Screen(Section.PLAYLISTS)
    data class Catchup(val channel: Channel) : Screen(Section.CATCHUP)
    data object TownChoice : Screen(Section.SETTINGS)
    data object CategoryChoice : Screen(Section.SETTINGS)
    data object LandsChoice : Screen(Section.SETTINGS)
    data object NewPin : Screen(Section.SETTINGS)

    val key: String
        get() = when (this) {
            is Top -> "top:${s.name}"
            is MovieDetail -> "movie:${movie.ref.key}"
            is SeriesDetail -> "series:${series.ref.key}"
            is EditPlaylist -> "edit:${playlistId ?: "new"}"
            is Catchup -> "catchup:${channel.ref.key}"
            TownChoice -> "town"
            CategoryChoice -> "categories"
            LandsChoice -> "lands"
            NewPin -> "newpin"
        }
}

sealed interface Load<out T> {
    data object Idle : Load<Nothing>
    data object Loading : Load<Nothing>
    data class Ready<T>(val data: T) : Load<T>
    data class Failed(val message: String) : Load<Nothing>
}

data class UiMessage(val text: String, val isError: Boolean, val id: Long = System.nanoTime())

data class SearchResults(
    val channels: List<Channel> = emptyList(),
    val movies: List<Movie> = emptyList(),
    val series: List<Series> = emptyList(),
    /** What's on now or in the next two days. */
    val onTv: List<OnTv> = emptyList()
) {
    val isEmpty: Boolean get() = channels.isEmpty() && movies.isEmpty() && series.isEmpty() && onTv.isEmpty()
}
class OnTv(val channel: Channel, val programme: Programme)

/** Remembers which item had focus so it can be focused again after Back or closing the player. */
class FocusMemory {
    var pending by mutableStateOf<String?>(null)
    var last: String? = null
    private val saved = HashMap<String, String>()

    fun request(key: String?) { pending = key }
    fun save(slot: String) { last?.let { saved[slot] = it } }
    fun restore(slot: String) { pending = saved[slot] }
}

class AppViewModel(app: Application) : AndroidViewModel(app), Playback.Host {
    val repo = Repository(app)
    val playback = Playback(app, viewModelScope, this)
    val vpn = VpnMonitor(app)
    val focus = FocusMemory()

    var playlists by mutableStateOf<List<Playlist>>(emptyList()); private set
    var settings by mutableStateOf(AppSettings()); private set
    var history by mutableStateOf<List<WatchEntry>>(emptyList()); private set
    /** What comes after the episodes that were watched to their end, by series. */
    var nexts by mutableStateOf<Map<String, NextUp>>(emptyMap()); private set
    /** What's under "Continue watching", the last one watched first. */
    val goingOn: List<GoingOn> by derivedStateOf { Following.lines(history, nexts) }
    var favourites by mutableStateOf<List<Favourite>>(emptyList()); private set

    // Lists of sixty thousand: a new one is a new one, without comparing all of it with the last.
    var live by mutableStateOf<Load<LiveLibrary>>(Load.Idle, referentialEqualityPolicy()); private set
    var movies by mutableStateOf<Load<VodLibrary>>(Load.Idle, referentialEqualityPolicy()); private set
    var series by mutableStateOf<Load<SeriesLibrary>>(Load.Idle, referentialEqualityPolicy()); private set
    var epg by mutableStateOf<Load<EpgData>>(Load.Idle, referentialEqualityPolicy()); private set
    var epgMap by mutableStateOf<Map<String, String>>(emptyMap(), referentialEqualityPolicy()); private set
    val seasons = mutableStateMapOf<String, Load<List<Season>>>()
    val movieInfo = mutableStateMapOf<String, Movie>()
    /** What each film and series that was opened is about; nothing until the provider has told. */
    val about = mutableStateMapOf<String, About>()
    /** Season chosen on each series page, so it survives playing an episode and coming back. */
    val selectedSeason = mutableStateMapOf<String, Int>()
    /** Xtream catch-up programme lists per channel, and the day chosen on each catch-up page. */
    val catchupLists = mutableStateMapOf<String, Load<List<Programme>>>()
    private val catchupAt = HashMap<String, Long>()
    val selectedCatchupDay = mutableStateMapOf<String, Int>()
    /** The country that is open in each column of categories; null where it was closed by hand. */
    val openCountry = mutableStateMapOf<String, String?>()

    /** The opening shown while a playlist loads, over everything else. */
    var opening by mutableStateOf<Opening?>(null)
    /** Pictures of other screens go without it (see DemoMode). */
    var skipOpening = false
    private fun showOpening(kind: Opening.Kind) { if (!skipOpening && !playback.isOpen) opening = Opening(kind, this) }
    private fun showOpening(p: Playlist) = showOpening(if (repo.hasSaved(p)) Opening.Kind.QUICK else Opening.Kind.FULL)
    /** Films and series to fetch from the provider next, because the playlist was refreshed. */
    private val fromProvider = HashSet<String>()

    var stack by mutableStateOf<List<Screen>>(listOf(Screen.Top(Section.HOME))); private set
    val screen: Screen get() = stack.last()

    var message by mutableStateOf<UiMessage?>(null); private set
    var busy by mutableStateOf<String?>(null); private set
    var formError by mutableStateOf<String?>(null); private set

    var liveGroup by mutableStateOf(ALL)
    var movieGroup by mutableStateOf(ALL)
    var seriesGroup by mutableStateOf(ALL)
    var guideGroup by mutableStateOf(ALL)
    var catchupGroup by mutableStateOf(ALL)

    /** Where the page has the small picture. */
    val picturePlace = com.riggyiptv.app.player.PicturePlace()
    /** The player is a small window in the corner, so you can browse while watching. */
    var mini by mutableStateOf(false); private set
    /** Android's own floating window (where the device has it): only the picture is shown. */
    var inPictureInPicture by mutableStateOf(false)

    // Add from phone
    var pairing by mutableStateOf<PairingIdentity?>(null); private set
    var phoneStatus by mutableStateOf(""); private set
    private var pairingSince = ""
    private var lastPhoneCheck = 0L
    private var phoneJob: Job? = null
    private val relay = PairingRelay()
    val pairingLink: String get() = pairing?.let { Pairing.link(BuildConfig.PAIRING_PAGE_URL, it) }.orEmpty()

    var searchQuery by mutableStateOf(""); private set
    var searchResults by mutableStateOf(SearchResults()); private set
    /** What those are for: while the next letters are typed, they're still those of the last ones. */
    var searched by mutableStateOf(""); private set

    /** Categories with how many things they hold, sorted out in the background when a list arrives. */
    var liveShelves by mutableStateOf<Shelves?>(null); private set
    var catchupShelves by mutableStateOf<Shelves?>(null); private set
    var movieShelves by mutableStateOf<Shelves?>(null); private set
    var seriesShelves by mutableStateOf<Shelves?>(null); private set

    /** What was looked for, the last one first. */
    var recentSearches by mutableStateOf<List<String>>(emptyList()); private set

    private fun <T> sortOut(what: () -> Load<T>, put: (Shelves?) -> Unit, make: (T) -> Shelves) {
        viewModelScope.launch {
            snapshotFlow(what).collectLatest { l -> put(if (l is Load.Ready) withContext(Dispatchers.Default) { make(l.data) } else null) }
        }
    }

    /** How far each film is that was begun and not finished, by its number at the provider; the last one first. */
    val begun: Map<String, Float> by derivedStateOf {
        val id = activePlaylist?.id
        LinkedHashMap<String, Float>().apply { for (e in history) if (e.ref.kind == ContentKind.MOVIE && e.ref.playlistId == id && Library.resumePosition(e) > 0) put(e.ref.id, e.progress) }
    }
    /** The series that were watched last, by their numbers. */
    private val followed: List<String> by derivedStateOf {
        val id = activePlaylist?.id
        history.filter { it.ref.kind == ContentKind.EPISODE && it.ref.playlistId == id }.map { it.parentId.substringAfter("|${ContentKind.SERIES.name}|", "") }.filter { it.isNotEmpty() }.distinct()
    }
    /** The same as what's in the lists, for the pages. */
    var begunMovies by mutableStateOf<List<Movie>>(emptyList(), referentialEqualityPolicy()); private set
    var begunSeries by mutableStateOf<List<Series>>(emptyList(), referentialEqualityPolicy()); private set

    /** Compared by the numbers, and by the list being the same one: going through ninety thousand films is for when one of them changes. */
    private class Wanted<T>(val ids: List<String>, val all: List<T>?) { override fun equals(other: Any?) = other is Wanted<*> && ids == other.ids && all === other.all; override fun hashCode() = ids.hashCode() }
    private fun <T> carryOn(what: () -> Wanted<T>, id: (T) -> String, put: (List<T>) -> Unit) {
        viewModelScope.launch { snapshotFlow(what).collectLatest { w -> put(if (w.all == null || w.ids.isEmpty()) emptyList() else withContext(Dispatchers.Default) { Fresh.pick(w.ids, w.all, id) }) } }
    }

    val favouriteKeys: Set<String> by derivedStateOf { favourites.mapTo(HashSet()) { it.ref.key } }
    /** How many of the favourites are channels of the playlist in use. */
    val favouriteChannels: Int by derivedStateOf { val id = activePlaylist?.id; favourites.count { it.ref.kind == ContentKind.LIVE && it.ref.playlistId == id } }
    val activePlaylist: Playlist? get() = playlists.firstOrNull { it.id == settings.activePlaylistId } ?: playlists.firstOrNull()

    private val listStates = HashMap<String, LazyListState>()
    private val gridStates = HashMap<String, LazyGridState>()
    fun listState(key: String): LazyListState = listStates.getOrPut(key) { LazyListState() }
    fun gridState(key: String): LazyGridState = gridStates.getOrPut(key) { LazyGridState() }
    private val rolls = HashMap<String, Roll>()
    fun roll(key: String): Roll = rolls.getOrPut(key) { Roll() }
    /** A list opened anew starts at its top. */
    fun forgetPlace(key: String) { listStates.remove(key); gridStates.remove(key); rolls.remove(key); fields.remove(key); guidePlaces.remove(key) }
    private val fields = HashMap<String, Field>()
    fun field(key: String): Field = fields.getOrPut(key) { Field() }
    private val guidePlaces = HashMap<String, GuidePlace>()
    fun guidePlace(key: String): GuidePlace = guidePlaces.getOrPut(key) { GuidePlace() }

    /** A key that was answered when it went down. Its coming up again is nobody's business, least of all the next page's. */
    var handled = 0
    private var quick: Any? = null
    /** Whether the remote is on something that takes every press at once, however quickly they come. */
    val anyPace: Boolean get() = quick != null
    fun anyPace(on: Any, here: Boolean) { if (here) quick = on else if (quick === on) quick = null }

    private var liveJob: Job? = null
    private var moviesJob: Job? = null
    private var seriesJob: Job? = null
    private var epgJob: Job? = null
    private var searchJob: Job? = null
    private var epgLoadedAt = 0L
    private var lastHistorySave = 0L
    private var historyJob: Job? = null
    /** Saving goes through the device's key store, which takes a TV up to a quarter of a second: never while the app waits. */
    private val saving = Line<() -> Unit>(Line.UNLIMITED)
    private val started = android.os.SystemClock.elapsedRealtime()
    /** When the remote was last used. */
    var touched = 0L

    /** A channel with the list it was chosen from, or nothing for its own category: an old list would keep sixty thousand old channels. */
    class Seat(val item: PlayItem, val list: List<PlayItem>?)

    /** The channel that was on before this one, for going back and forth between two matches. */
    var before by mutableStateOf<Seat?>(null)
        private set
    private var seat: Seat? = null

    /** The lists as the provider has them. What's shown is without the categories that are hidden. */
    var wholeLive by mutableStateOf<LiveLibrary?>(null, referentialEqualityPolicy()); private set
    var wholeMovies by mutableStateOf<VodLibrary?>(null, referentialEqualityPolicy()); private set
    var wholeSeries by mutableStateOf<SeriesLibrary?>(null, referentialEqualityPolicy()); private set
    /** Hidden categories, by playlist and section. */
    private var hidden by mutableStateOf<Map<String, Set<String>>>(emptyMap())
    /** Favourites that came with a playlist from a phone, until the lists they're in are here: ids, by playlist and kind. */
    private var comingFavourites: Map<String, List<String>> = emptyMap()
    private var hideJob: Job? = null
    /** The mark of the PIN that has to be typed before anything hidden can be brought back. */
    var pin by mutableStateOf<String?>(null); private set
    /** The PIN was typed. It's asked for again once that page has been left. */
    var unlocked by mutableStateOf(false); private set

    /** Programmes to be told about when they begin. */
    var reminders by mutableStateOf<List<Reminder>>(emptyList()); private set
    /** The one that is being told, over whatever is on the screen; [callYes] is which of its two buttons the remote is on. */
    var calling by mutableStateOf<Reminder?>(null); private set
    var callYes by mutableStateOf(true)
    private var calledAt = 0L
    private var reminderJob: Job? = null

    /** The lists that have to be shown again, once the remote rests. */
    private var again: Set<Section> = emptySet()
    /** From how many countries this playlist's channels are. */
    var landsThere by mutableStateOf(0); private set
    /** What's on this evening on the channels that were watched last and the favourites (see Tonight.kt). */
    class Evening(val channel: Channel, val programme: Programme) { val key: String get() = "${channel.ref.key}|${programme.start}" }
    var tonight by mutableStateOf<List<Evening>>(emptyList(), referentialEqualityPolicy()); private set

    // What's used from here on has to be above this.
    init {
        playlists = repo.loadPlaylists()
        hidden = repo.loadHidden()
        comingFavourites = repo.loadComing()
        settings = repo.loadSettings()
        if (playlists.isEmpty()) settings = settings.copy(newsRead = NEWS)
        playback.plainSound = settings.plainSound
        playback.evenSound = settings.evenSound
        playback.autoplay = settings.autoplayNext
        playback.laterBy = { key -> settings.lips + (settings.lipsOf[key] ?: 0) }
        playback.languages = object : Languages {
            override val sound get() = settings.soundIn
            override fun subtitles(key: String) = settings.subtitlesOf[key]?.let(SubtitleChoice::load)
            override fun chooseSound(language: String) = speak(settings.copy(soundIn = language))
            override fun chooseSubtitles(key: String, to: SubtitleChoice?) = speak(settings.withSubtitles(key, to))
        }
        history = repo.loadHistory()
        nexts = repo.loadNexts()
        recentSearches = repo.loadSearches()
        reminders = repo.loadReminders()
        pin = repo.loadPin()
        favourites = repo.loadFavourites()
        if (repo.storageUnlockFailed) {
            show("Saved data couldn't be unlocked on this device, so you may need to add your playlists again.", error = true)
        }
        // A category that a new list, or another playlist, doesn't have gives way to everything.
        fun gone(group: String, s: Shelves?) = s != null && group != ALL && group != FAVOURITES && group != BEGUN && (group != NEWEST || !s.hasNew) && group !in s.counts
        sortOut({ live }, { liveShelves = it; if (gone(liveGroup, it)) liveGroup = ALL; if (gone(guideGroup, it)) guideGroup = ALL }) { l ->
            // Titles between the channels aren't channels.
            val real = l.channels.filterNot { Names.isHeading(it.name) }
            Shelves(l.groups, tally(real, { it.group }, { it.also }), real.size, l, shelved(l.channels, { it.group }, { it.also }))
        }
        sortOut({ live }, { catchupShelves = it; if (gone(catchupGroup, it)) catchupGroup = ALL }) { l ->
            val kept = l.channels.filter { it.hasCatchup && !Names.isHeading(it.name) }
            val counts = tally(kept, { it.group }, { it.also })
            Shelves(l.groups.filter { it in counts }, counts, kept.size)
        }
        sortOut({ movies }, { movieShelves = it; if (gone(movieGroup, it)) movieGroup = ALL }) { l ->
            val grownUp = l.groups.filterTo(HashSet()) { Fresh.isForAdults(it) }
            fun forAll(m: Movie) = m.group !in grownUp && m.also.none { it in grownUp }
            shelved(l.movies, { it.group }, { it.also }).let { Shelves(l.groups, it.mapValues { g -> g.value.size }, l.movies.size, l, it, Fresh.newest(l.movies, added = { m -> m.added }, seen = ::forAll), l.movies.asSequence().filter(::forAll).take(20).toList()) }
        }
        sortOut({ series }, { seriesShelves = it; if (gone(seriesGroup, it)) seriesGroup = ALL }) { l ->
            val grownUp = l.groups.filterTo(HashSet()) { Fresh.isForAdults(it) }
            fun forAll(s: Series) = s.group !in grownUp && s.also.none { it in grownUp }
            shelved(l.series, { it.group }, { it.also }).let { Shelves(l.groups, it.mapValues { g -> g.value.size }, l.series.size, l, it, Fresh.newest(l.series, added = { s -> s.added }, seen = ::forAll)) }
        }
        carryOn({ Wanted(begun.keys.toList(), (movies as? Load.Ready)?.data?.movies) }, { it.ref.id }) { begunMovies = it; if (it.isEmpty() && movieGroup == BEGUN) movieGroup = ALL }
        carryOn({ Wanted(followed, (series as? Load.Ready)?.data?.series) }, { it.ref.id }) { begunSeries = it; if (it.isEmpty() && seriesGroup == BEGUN) seriesGroup = ALL }
        vpn.start()
        try {
            val (id, since) = repo.loadOrCreatePairing()
            pairing = id
            pairingSince = since
        } catch (_: Exception) {
            phoneStatus = "Adding from a phone isn't available: this device's secure storage failed."
        }
        viewModelScope.launch { delay(3_000); checkPhonePlaylists(force = true); withContext(Quiet.context) { runCatching { repo.tidyUp() } } }
        lookTonight()
        // For a TV that shows the app day and night.
        viewModelScope.launch { while (true) { delay(3600_000L); if (inFront) freshen() } }
        // Saving, one thing after the other. It finishes what was asked for even when the app has just been closed.
        keeper.launch {
            for (job in saving) try { job() } catch (_: Exception) {
                withContext(Dispatchers.Main) { show("Couldn't save to this device's secure storage. Changes will be lost when the app closes.", error = true) }
            }
        }
        val active = activePlaylist
        if (active != null) {
            showOpening(active)
            loadLive(active)
        } else showOpening(Opening.Kind.INTRO)
        focus.request("first:HOME")
        // The home's pictures are read while the opening plays.
        if (classic) viewModelScope.launch { delay(500); for (id in HOME_PICTURES) Pictures.get(getApplication(), id) }
    }

    override fun onCleared() {
        flush()
        saving.close()
        playback.release()
        vpn.stop()
    }

    // ---------- messages ----------

    fun show(text: String, error: Boolean = false) { message = UiMessage(text, error) }
    fun dismissMessage(id: Long) { if (message?.id == id) message = null }

    private fun friendly(e: Throwable, p: Playlist? = null) = Errors.friendly(e, p?.secrets().orEmpty())

    private fun persist(block: () -> Unit) { saving.trySend(block) }

    /**
     * Newer lists and guides wait until nobody needs what the TV has: not while the app opens, not while someone is
     * choosing, and not while something plays. If that never comes, they are fetched in the end all the same.
     */
    private suspend fun whenCalm() {
        val asked = android.os.SystemClock.elapsedRealtime()
        while (true) {
            val now = android.os.SystemClock.elapsedRealtime()
            if (opening == null && !playback.isOpen && now - touched > 20_000L && now - started > 20_000L || now - asked > 60 * 60_000L) return
            delay(4_000)
        }
    }

    // ---------- categories that are hidden ----------

    private fun shelf(p: Playlist, s: Section) = "${p.id}|${s.name}"
    private fun hiddenOf(p: Playlist, s: Section): Set<String> = hidden[shelf(p, s)].orEmpty()
    private var misses = 0
    private var blockedUntil = 0L
    fun pinWait(): Long = (blockedUntil - android.os.SystemClock.elapsedRealtime()).coerceAtLeast(0)
    fun unlock(code: String): Boolean {
        val p = pin ?: return true
        if (pinWait() > 0) return false
        if (Pin.fits(code, p)) { misses = 0; unlocked = true; return true }
        if (++misses >= 5) { misses = 0; blockedUntil = android.os.SystemClock.elapsedRealtime() + 30_000 }
        return false
    }
    fun lockAgain() { unlocked = false }
    fun choosePin(code: String) {
        val sealed = Pin.seal(code)
        pin = sealed; unlocked = false
        persist { repo.savePin(sealed) }
        back(); focus.request("settings:categories"); show("The PIN is set")
    }
    fun removePin() { pin = null; unlocked = false; persist { repo.savePin(null) }; show("The PIN is gone") }

    fun hiddenIn(s: Section): Set<String> = activePlaylist?.let { hiddenOf(it, s) }.orEmpty()

    /** What isn't shown: what was hidden, and what's from countries nobody asked for. */
    private suspend fun leftOut(p: Playlist, s: Section, groups: List<String>): Set<String> {
        val out = hiddenOf(p, s)
        val only = settings.landsOf[p.id] ?: return out
        return withContext(Dispatchers.Default) { out + Lands.elsewhere(groups, Lands.Choice(only), s == Section.LIVE) }
    }

    private suspend fun showLive(p: Playlist, all: LiveLibrary) {
        val out = leftOut(p, Section.LIVE, all.groups)
        val shown = if (out.isEmpty()) all else withContext(Dispatchers.Default) { all.without(out) }
        wholeLive = all; live = Load.Ready(shown)
        landsThere = withContext(Dispatchers.Default) { all.groups.mapTo(HashSet(), Lands::of).apply { remove(Lands.REST) }.size }
        bring(p, ContentKind.LIVE, all.channels, { it.ref.id }) { Favourite(it.ref, it.name, it.logo, it.group) }
    }
    private suspend fun showMovies(p: Playlist, all: VodLibrary) {
        val out = leftOut(p, Section.MOVIES, all.groups)
        val shown = if (out.isEmpty()) all else withContext(Dispatchers.Default) { all.without(out) }
        wholeMovies = all; movies = Load.Ready(shown)
        bring(p, ContentKind.MOVIE, all.movies, { it.ref.id }) { Favourite(it.ref, it.name, it.poster, it.group) }
    }
    private suspend fun showSeries(p: Playlist, all: SeriesLibrary) {
        val out = leftOut(p, Section.SERIES, all.groups)
        val shown = if (out.isEmpty()) all else withContext(Dispatchers.Default) { all.without(out) }
        wholeSeries = all; series = Load.Ready(shown)
        bring(p, ContentKind.SERIES, all.series, { it.ref.id }) { Favourite(it.ref, it.name, it.poster, it.group) }
        asksForMore()
    }

    /** What was a favourite on the phone that a playlist came from is one here too, as soon as the list it's in has come. */
    private suspend fun <T> bring(p: Playlist, kind: ContentKind, all: List<T>, id: (T) -> String, make: (T) -> Favourite) {
        val key = "${p.id}|${kind.name}"
        val wanted = comingFavourites[key] ?: return
        val found = withContext(Dispatchers.Default) {
            val set = wanted.toHashSet(); val here = HashMap<String, T>()
            for (x in all) { val i = id(x); if (i in set) here.putIfAbsent(i, x) }
            val now = System.currentTimeMillis()
            wanted.mapIndexedNotNull { i, w -> here[w]?.let { make(it).copy(addedAt = now + i) } }
        }
        // In the order they have on the phone, if somebody put them in one.
        val order = if (kind == ContentKind.LIVE) "${p.id}|$ORDER" else null
        val sorted = order != null && order in comingFavourites
        comingFavourites = if (order == null) comingFavourites - key else comingFavourites - key - order
        val fresh = found.filterNot { isFavourite(it.ref) }
        if (fresh.isNotEmpty() || sorted) {
            favourites = (favourites + fresh).let { all -> if (sorted) Library.inOrder(all, found.map { it.ref.key }) else all }
            if (sorted) settings = settings.copy(ownOrder = settings.ownOrder + p.id)
            persist { repo.saveFavourites(favourites); repo.saveSettings(settings) }
        }
        persist { repo.saveComing(comingFavourites) }
    }

    /** Hides categories, or shows them again. The lists follow once the remote rests. */
    fun hide(s: Section, groups: Collection<String>, on: Boolean) {
        val p = activePlaylist ?: return
        val now = hiddenOf(p, s)
        hidden = hidden + (shelf(p, s) to if (on) now + groups else now - groups.toSet())
        persist { repo.saveHidden(hidden) }
        showAgain(p, listOf(s))
    }

    /** The lists again, without what isn't wanted any more: once the remote rests. */
    private fun showAgain(p: Playlist, which: Collection<Section>) {
        again = again + which
        hideJob?.cancel()
        hideJob = viewModelScope.launch {
            delay(500)
            if (activePlaylist?.id != p.id) { again = emptySet(); return@launch }
            for (s in listOf(Section.LIVE, Section.MOVIES, Section.SERIES)) if (s in again) {
                when (s) {
                    Section.LIVE -> wholeLive?.let { showLive(p, it) }
                    Section.MOVIES -> wholeMovies?.let { showMovies(p, it) }
                    else -> wholeSeries?.let { showSeries(p, it) }
                }
                again = again - s
            }
        }
    }

    // ---------- only some countries ----------

    /** Those that were chosen for this playlist (see Lands.kt); nothing while all of them are shown. */
    val lands: List<String>? get() = activePlaylist?.let { settings.landsOf[it.id] }
    /** A huge playlist from many countries, and nobody has said yet which of them are watched. */
    val asksForLands: Boolean get() = landsThere >= 6 && (wholeLive?.channels?.size ?: 0) >= 2_500 && activePlaylist?.let { it.id !in settings.landsOf && it.id !in settings.landsAsked } == true

    /** Only these are shown from now on; nothing for all of them. */
    fun chooseLands(codes: List<String>?) {
        val p = activePlaylist ?: return
        settings = settings.copy(landsOf = if (codes.isNullOrEmpty()) settings.landsOf - p.id else settings.landsOf + (p.id to codes), landsAsked = settings.landsAsked + p.id)
        persist { repo.saveSettings(settings) }
        showAgain(p, listOf(Section.LIVE, Section.MOVIES, Section.SERIES))
    }

    /** Where the channels are from that were watched or are favourites. */
    fun landsWatched(): List<String> {
        val id = activePlaylist?.id ?: return emptyList()
        val seen = history.mapNotNullTo(HashSet()) { e -> e.ref.id.takeIf { e.ref.kind == ContentKind.LIVE && e.ref.playlistId == id } }
        return (favourites.filter { it.ref.kind == ContentKind.LIVE && it.ref.playlistId == id }.map { it.group } + wholeLive?.channels.orEmpty().filter { it.ref.id in seen }.map { it.group }).map(Lands::of).distinct()
    }

    // ---------- navigation ----------

    /** Opens a top-level section. [focusContent] moves focus into the section (used from Home tiles). */
    fun go(section: Section, focusContent: Boolean = false) {
        focus.save(screen.key)
        typing = null
        // A page starts with all it has, not with what was looked for last time.
        if (screen != Screen.Top(section)) { movieSearch.look(""); seriesSearch.look("") }
        stack = listOf(Screen.Top(section))
        if (section == Section.SETTINGS) settingsPart = null
        // These open at their top, where the remote is put.
        when (section) { Section.FAVOURITES -> "favourites"; Section.RECENT -> "recent"; Section.SEARCH -> "search"; Section.PLAYLISTS -> "playlists"; else -> null }?.let(::forgetPlace)
        if (focusContent) focus.request("first:${section.name}")
        when (section) {
            Section.MOVIES -> ensureMovies()
            Section.SERIES -> ensureSeries()
            Section.GUIDE -> ensureEpg(force = false)
            Section.SEARCH -> { ensureMovies(); ensureSeries() }
            Section.VPN -> vpn.refresh()
            else -> Unit
        }
    }

    fun push(s: Screen, focusKey: String? = null) {
        focus.save(screen.key)
        // A film's or a series' page opens with its title and its buttons, however far down it was left last time.
        forgetPlace("title:${s.key}")
        stack = stack + s
        focus.request(focusKey ?: "first:${s.key}")
    }

    // ---------- the Classic box layout ----------

    val classic: Boolean get() = settings.layout == com.riggyiptv.app.core.AppLayout.CLASSIC
    /** The home: which section is in the middle, and which line of its list. */
    val home = HomeState()
    /** A channel number being typed. */
    var typed by mutableStateOf(""); private set

    fun setLayout(l: com.riggyiptv.app.core.AppLayout) {
        if (settings.layout == l) return
        settings = settings.copy(layout = l)
        persist { repo.saveSettings(settings) }
        home.reset()
        go(Section.HOME, focusContent = true)
    }

    /** Opens a category from the home, at its top. */
    fun openShelf(s: Section, group: String) {
        when (s) {
            Section.LIVE -> { liveGroup = group; forgetPlace("box:$group") }
            Section.MOVIES -> { movieGroup = group; forgetPlace("movies:$group") }
            Section.SERIES -> { seriesGroup = group; forgetPlace("series:$group") }
            Section.GUIDE -> { guideGroup = group; forgetPlace("guide:$group") }
            Section.CATCHUP -> { catchupGroup = group; forgetPlace("catchup:$group") }
            else -> Unit
        }
        go(s, focusContent = true)
    }

    /** The search box that is to be typed in as soon as it's there. */
    var typing by mutableStateOf<String?>(null)

    /** Films or series, straight to their search box. */
    fun findOn(s: Section) {
        openShelf(s, ALL)
        val box = "${s.name.lowercase()}:search"
        typing = box
        focus.request(box)
    }

    /** A page that Back leaves for the home, not for Settings. */
    fun openFromHome(s: Section) {
        push(Screen.Top(s), "first:${s.name}")
        if (s == Section.VPN) vpn.refresh()
    }

    /** The Menu key on the home: stops what's playing in the corner, or takes a favourite off the list. */
    fun homeMenu() {
        if (playback.isOpen) { closePlayer(); return }
        if (home.section != Section.FAVOURITES) return
        val key = home.wheel(Section.FAVOURITES).current?.key ?: return
        favourites.firstOrNull { "f:${it.ref.key}" == key }?.let { toggleFavourite(it.ref, it.title, it.image, it.group) }
    }

    fun channelsIn(group: String): List<Channel> {
        val all = (live as? Load.Ready)?.data?.channels.orEmpty()
        return when (group) {
            ALL -> all
            FAVOURITES -> {
                val id = activePlaylist?.id
                val places = HashMap<String, Int>()
                for (f in favourites) if (f.ref.kind == ContentKind.LIVE && f.ref.playlistId == id) places[f.ref.id] = places.size
                // They stay, whatever countries were chosen.
                if (places.isEmpty()) emptyList()
                else (if (lands == null) all else wholeLive?.channels.orEmpty().filter { it.ref.id in places && !isHidden(it) }).filter { it.ref.id in places }.let { here -> if (id in settings.ownOrder) here.sortedBy { places[it.ref.id] } else here }
            }
            else -> liveShelves?.of((live as? Load.Ready)?.data, group) ?: all.filter { it.isIn(group) }
        }
    }

    /** The kinds of picture that a film is there in; empty when there's only one. */
    suspend fun versionsOf(m: Movie): List<FilmVersion> {
        val all = (movies as? Load.Ready)?.data?.movies ?: return emptyList()
        return withContext(Dispatchers.Default) { Versions.of(m, all) }
    }

    fun moviesIn(group: String): List<Movie> {
        val lib = (movies as? Load.Ready)?.data ?: return emptyList()
        return when (group) { ALL -> lib.movies; BEGUN -> begunMovies; NEWEST -> movieShelves?.newest<Movie>(lib).orEmpty(); else -> movieShelves?.of(lib, group) ?: lib.movies.filter { it.group == group || group in it.also } }
    }
    /** Others from the same category, beginning after this one, so that each film leads on to different ones. */
    suspend fun moreLike(m: Movie): List<Movie> {
        val lib = (movies as? Load.Ready)?.data ?: return emptyList()
        return withContext(Dispatchers.Default) {
            val near = lib.movies.filter { it.isIn(m.group) }
            val at = near.indexOfFirst { it.ref.key == m.ref.key }
            (near.asSequence().drop(at + 1) + near.asSequence().take(at.coerceAtLeast(0))).filter { it.poster.isNotBlank() && it.ref.key != m.ref.key }.take(14).toList()
        }
    }
    fun seriesIn(group: String): List<Series> {
        val lib = (series as? Load.Ready)?.data ?: return emptyList()
        return when (group) { ALL -> lib.series; BEGUN -> begunSeries; NEWEST -> seriesShelves?.newest<Series>(lib).orEmpty(); else -> seriesShelves?.of(lib, group) ?: lib.series.filter { it.group == group || group in it.also } }
    }

    /** The channel with a number: in the category being looked at first, then anywhere. */
    fun channelNumbered(n: Int): Channel? {
        val here = channelsIn(liveGroup)
        return here.firstOrNull { it.number == n } ?: channelsIn(ALL).firstOrNull { it.number == n } ?: here.getOrNull(n - 1)?.takeIf { it.number == 0 }
    }

    /** Numbers count on the channel list and while a channel fills the screen, not in search boxes. */
    val takesNumbers: Boolean get() = classic && (if (playback.isOpen && !mini) playback.current?.isLive == true else screen == Screen.Top(Section.LIVE) || screen == Screen.Top(Section.HOME))

    /** A 0 by itself is the channel before this one, as on other boxes. */
    fun typeDigit(d: Int) { if (typed.isEmpty() && d == 0) lastChannel() else if (typed.length < 6) typed += d }

    fun lastChannel() {
        val b = before ?: return
        if (playback.current?.isLive != true) return
        val list = b.list ?: Lineup(channelByRef(b.item.ref)?.let { c -> channelsIn(c.group).filterNot { Names.isHeading(it.name) } } ?: return)
        playback.open(list, list.indexOfFirst { it.ref.key == b.item.ref.key }.coerceAtLeast(0), 0L)
    }

    fun tuneTyped() {
        val c = typed.toIntOrNull()?.let { channelNumbered(it) }
        typed = ""
        if (c == null) return
        // On the home a number goes straight to the channel; beside the list it shows in the picture there.
        val small = !(playback.isOpen && !mini) && screen != Screen.Top(Section.HOME)
        if (liveGroup != ALL && c.group != liveGroup && channelsIn(liveGroup).none { it.ref.same(c.ref) }) liveGroup = c.group
        if (playback.current?.ref?.key != c.ref.key) playChannel(c, channelsIn(liveGroup).filterNot { Names.isHeading(it.name) }, small = small) else if (!small) expandPlayer()
        if (small) focus.request("first:LIVE")
    }

    /** Handles the Back button. Returns false when the app should exit (Back on Home). */
    fun back(): Boolean {
        if (typed.isNotEmpty()) { typed = ""; return true }
        if (playback.isOpen && !mini) {
            // In the Classic box a channel goes back to the picture beside the list, still playing.
            if (classic && screen == Screen.Top(Section.LIVE) && playback.current?.isLive == true && playback.ui.error == null) { shrinkPlayer(); focus.request("first:LIVE") }
            else closePlayer()
            return true
        }
        if (stack.size > 1) {
            stack = stack.dropLast(1)
            focus.restore(screen.key)
            return true
        }
        if (screen.section == Section.PLAYLISTS || screen.section == Section.VPN || screen.section == Section.RECENT) {
            val last = screen.section
            stack = listOf(Screen.Top(Section.SETTINGS))
            focus.request(if (last == Section.PLAYLISTS) "first:SETTINGS" else "settings:link:${last.name}")
            return true
        }
        if (screen.section != Section.HOME) {
            stack = listOf(Screen.Top(Section.HOME))
            focus.request("first:HOME")
            return true
        }
        if (classic) {
            if (home.wheel(home.section).fold()) return true
            // So that one press too many doesn't close the app.
            val now = android.os.SystemClock.elapsedRealtime()
            if (now - leaveAsked > 3_000) { leaveAsked = now; show("Press Back again to close RiggyIPTV"); return true }
        }
        return false
    }
    private var leaveAsked = -10_000L

    // ---------- the weather ----------

    var weather by mutableStateOf<Weather?>(null); private set
    /** Where the weather is for. */
    var town by mutableStateOf<Town?>(null); private set
    private var weatherAt = 0L
    private var weatherFor: Town? = null
    private var weatherTried = 0L

    /** Runs while the home shows the weather, and only then. */
    suspend fun followWeather() {
        if (weatherAt == 0L && settings.weather) withContext(Dispatchers.IO) { repo.loadWeather() }?.let { (t, at, w) -> weatherFor = t; weatherAt = at; weather = w }
        while (settings.weather) {
            val t = Town.load(settings.town) ?: withContext(Dispatchers.IO) { runCatching { repo.likelyTown() }.getOrNull() }
            town = t
            val now = System.currentTimeMillis()
            if (t != weatherFor) { weather = null; weatherAt = 0; weatherTried = 0; weatherFor = t }
            // A forecast is good for hours: a new one every three, or a quarter of an hour after it couldn't be had.
            if (t != null && now - weatherAt > 3 * 3600_000L && now - weatherTried > 15 * 60_000L) {
                weatherTried = now
                try {
                    val w = WeatherSource.fetch(t)
                    weather = w; weatherAt = now
                    withContext(Dispatchers.IO) { runCatching { repo.saveWeather(t, now, w) } }
                } catch (e: CancellationException) { weatherTried = 0; throw e } catch (_: Exception) { }
            }
            delay(60_000L + (0..20_000L).random())
        }
    }

    fun setWeather(on: Boolean) {
        settings = settings.copy(weather = on)
        persist { repo.saveSettings(settings) }
        if (!on) { weather = null; weatherFor = null }
    }

    fun chooseTown(t: Town) {
        settings = settings.copy(weather = true, town = t.saved())
        persist { repo.saveSettings(settings) }
        back()
    }

    // ---------- playlists ----------

    fun selectPlaylist(p: Playlist) {
        if (settings.activePlaylistId != p.id) {
            settings = settings.copy(activePlaylistId = p.id)
            persist { repo.saveSettings(settings) }
        }
        liveGroup = ALL; movieGroup = ALL; seriesGroup = ALL; guideGroup = ALL; catchupGroup = ALL
        home.reset()
        showOpening(p)
        loadLive(p)
        show("Using ${p.name}")
    }

    /** Everything the provider has, fetched anew: channels, films, series and the guide. What there was stays if that doesn't work out. */
    fun updateContent(p: Playlist? = activePlaylist) {
        if (p == null || updating) return
        if (settings.activePlaylistId != p.id) {
            settings = settings.copy(activePlaylistId = p.id)
            persist { repo.saveSettings(settings) }
        }
        showOpening(Opening.Kind.FULL)
        loadLive(p, refresh = true)
        show("Updating ${p.name}…")
        updating = true
        fellShort = false
        updateJob?.cancel()
        updateJob = viewModelScope.launch {
            try {
                snapshotFlow { live }.first { it !is Load.Loading }
                // The page itself says what went wrong.
                val lib = (live as? Load.Ready)?.data ?: return@launch
                ensureMovies(); snapshotFlow { movies }.first { it !is Load.Loading }
                ensureSeries(); snapshotFlow { series }.first { it !is Load.Loading }
                snapshotFlow { opening }.first { it == null }
                if (fellShort) return@launch
                val films = (movies as? Load.Ready)?.data?.movies?.size ?: 0
                val shows = (series as? Load.Ready)?.data?.series?.size ?: 0
                show("Up to date: ${contents(liveShelves?.total ?: lib.channels.size, films, shows)}")
            } finally { updating = false }
        }
    }
    /** "2,310 channels, 1 movie": what there is of each. */
    private fun contents(channels: Int, films: Int, shows: Int): String =
        listOfNotNull(counted(channels, "channel").takeIf { channels > 0 }, counted(films, "movie").takeIf { films > 0 }, counted(shows, "series", "series").takeIf { shows > 0 }).joinToString(", ").ifEmpty { "there's nothing in it" }
    private var updateJob: Job? = null
    /** Something is being fetched because it was asked for. */
    var updating by mutableStateOf(false); private set

    /** When the channels last came from the provider, or null when they never did. */
    fun updatedAt(): Long? = activePlaylist?.takeIf { it.type != PlaylistType.M3U_FILE }?.let { repo.savedAge(it, ContentKind.LIVE) }?.let { System.currentTimeMillis() - it }

    /** What was saved before, when the provider couldn't be reached just now. */
    private var fellShort = false
    private fun kept(p: Playlist, e: Throwable) { fellShort = true; show("Couldn't update, so what you had is still here. ${friendly(e, p)}", error = true) }

    fun deletePlaylist(p: Playlist) {
        if (playback.current?.ref?.playlistId == p.id) closePlayer()
        playlists = playlists.filterNot { it.id == p.id }
        repo.deletePlaylistData(p)
        favourites = favourites.filterNot { it.ref.playlistId == p.id }
        history = history.filterNot { it.ref.playlistId == p.id }
        nexts = nexts.filterKeys { !it.startsWith("${p.id}|") }
        hidden = hidden.filterKeys { !it.startsWith("${p.id}|") }
        comingFavourites = comingFavourites.filterKeys { !it.startsWith("${p.id}|") }
        reminders = reminders.filterNot { it.channel.playlistId == p.id }
        settings = settings.copy(ownOrder = settings.ownOrder - p.id, landsOf = settings.landsOf - p.id, landsAsked = settings.landsAsked - p.id)
        persist {
            repo.saveSettings(settings)
            repo.saveHidden(hidden)
            repo.saveComing(comingFavourites)
            repo.saveReminders(reminders)
            repo.savePlaylists(playlists)
            repo.saveFavourites(favourites)
            repo.saveHistory(history)
            repo.saveNexts(nexts)
        }
        if (settings.activePlaylistId == p.id || activePlaylist == null) {
            val next = playlists.firstOrNull()
            settings = settings.copy(activePlaylistId = next?.id.orEmpty())
            persist { repo.saveSettings(settings) }
            liveGroup = ALL; movieGroup = ALL; seriesGroup = ALL; guideGroup = ALL; catchupGroup = ALL
            home.reset()
            if (next != null) loadLive(next) else clearCatalogues()
        }
        focus.request("first:PLAYLISTS")
        show("Deleted ${p.name}")
    }

    private fun clearCatalogues() {
        liveJob?.cancel(); moviesJob?.cancel(); seriesJob?.cancel(); epgJob?.cancel()
        live = Load.Idle; movies = Load.Idle; series = Load.Idle; epg = Load.Idle
        hideJob?.cancel(); again = emptySet(); landsThere = 0; wholeLive = null; wholeMovies = null; wholeSeries = null
        epgMap = emptyMap(); seasons.clear(); movieInfo.clear(); about.clear(); selectedSeason.clear()
        catchupLists.clear(); selectedCatchupDay.clear(); openCountry.clear()
        listStates.clear(); gridStates.clear(); rolls.clear(); fields.clear(); guidePlaces.clear()
        before = null; seat = null
    }

    private fun upsertPlaylist(new: Playlist, activate: Boolean) {
        val idx = playlists.indexOfFirst { it.id == new.id }
        // Its guide stays where it was moved to.
        val p = if (idx >= 0) new.copy(guideShift = playlists[idx].guideShift) else new
        playlists = if (idx >= 0) playlists.toMutableList().also { it[idx] = p } else playlists + p
        persist { repo.savePlaylists(playlists) }
        if (activate) {
            settings = settings.copy(activePlaylistId = p.id)
            persist { repo.saveSettings(settings) }
        }
    }

    private fun newId() = "p${System.currentTimeMillis()}"

    private fun hostName(url: String) = url.substringAfter("://").substringBefore('/').substringBefore(':').ifBlank { "Playlist" }

    fun clearFormError() { formError = null }

    private fun finishForm(new: Playlist, note: String) {
        val p = playlists.firstOrNull { it.id == new.id } ?: new
        draft = Draft()
        // The Classic box's home shows everything the playlist brought.
        val first = if (classic) Section.HOME else Section.LIVE
        home.reset()
        stack = listOf(Screen.Top(first))
        focus.request("first:${first.name}")
        liveGroup = ALL; movieGroup = ALL; seriesGroup = ALL; guideGroup = ALL; catchupGroup = ALL
        showOpening(Opening.Kind.FULL)
        loadLive(p, refresh = true)
        show(note)
    }

    fun saveXtream(editing: Playlist?, name: String, server: String, username: String, password: String, epgUrl: String, note: String? = null) {
        if (busy != null) return
        formError = null
        val pass = password.trim().ifEmpty { editing?.password.orEmpty() }
        if (server.isBlank() || username.isBlank() || pass.isBlank()) {
            formError = "Enter the server address, username and password from your provider."
            return
        }
        busy = "Signing in…"
        viewModelScope.launch {
            try {
                val (base, auth) = repo.verifyXtream(server, username.trim(), pass)
                val p = Playlist(
                    id = editing?.id ?: newId(),
                    name = name.trim().ifBlank { hostName(base) },
                    type = PlaylistType.XTREAM,
                    source = base,
                    username = username.trim(),
                    password = pass,
                    epgUrl = epgUrl.trim(),
                    addedAt = editing?.addedAt ?: System.currentTimeMillis(),
                    expiresAt = auth.expiresAt
                )
                repo.invalidate(p.id)
                upsertPlaylist(p, activate = true)
                finishForm(p, note ?: if (editing == null) "Signed in to ${p.name}" else "Saved ${p.name}")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                formError = Errors.friendly(e, listOf(pass, username))
            } finally {
                busy = null
            }
        }
    }

    fun saveM3uUrl(editing: Playlist?, name: String, url: String, epgUrl: String) {
        if (busy != null) return
        formError = null
        val trimmed = url.trim()
        if (!XtreamUrls.hasScheme(trimmed)) {
            formError = "Enter the full playlist address, starting with http:// or https://."
            return
        }
        val link = XtreamUrls.parseGetPhpLink(trimmed)
        if (link != null && editing == null) {
            saveXtream(null, name, link.server, link.username, link.password, epgUrl,
                note = "This is an Xtream Codes link, so it was added as Xtream to include movies, series and episodes.")
            return
        }
        busy = "Downloading playlist…"
        viewModelScope.launch {
            val id = editing?.id ?: newId()
            try {
                val lib = repo.fetchM3u(id, trimmed)
                val p = Playlist(
                    id = id, name = name.trim().ifBlank { hostName(trimmed) }, type = PlaylistType.M3U_URL,
                    source = trimmed, epgUrl = epgUrl.trim(),
                    addedAt = editing?.addedAt ?: System.currentTimeMillis(), advertisedEpgUrl = lib.epgUrl
                )
                upsertPlaylist(p, activate = true)
                finishForm(p, "Added ${p.name}: ${contents(lib.live.channels.size, lib.movies.movies.size, lib.series.series.size)}")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                formError = Errors.friendly(e)
            } finally {
                busy = null
            }
        }
    }

    fun importM3uFile(uri: Uri, name: String, epgUrl: String) {
        if (busy != null) return
        formError = null
        busy = "Importing file…"
        viewModelScope.launch {
            val id = newId()
            try {
                val lib = repo.importM3uFile(id, uri)
                val p = Playlist(
                    id = id, name = name.trim().ifBlank { "M3U file" }, type = PlaylistType.M3U_FILE,
                    source = "$id.m3u", epgUrl = epgUrl.trim(), addedAt = System.currentTimeMillis(),
                    advertisedEpgUrl = lib.epgUrl
                )
                upsertPlaylist(p, activate = true)
                finishForm(p, "Imported ${p.name}: ${contents(lib.live.channels.size, lib.movies.movies.size, lib.series.series.size)}")
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                formError = Errors.friendly(e)
            } finally {
                busy = null
            }
        }
    }

    /** For M3U files: only the name and guide address can change. */
    fun saveDetailsOnly(p: Playlist, name: String, epgUrl: String) {
        val updated = p.copy(name = name.trim().ifBlank { p.name }, epgUrl = epgUrl.trim())
        upsertPlaylist(updated, activate = false)
        stack = listOf(Screen.Top(Section.PLAYLISTS))
        focus.request("pl:${p.id}")
        if (updated.epgUrl != p.epgUrl && settings.activePlaylistId == p.id) ensureEpg(force = true)
        show("Saved ${updated.name}")
    }

    fun reportFilePickerMissing() {
        formError = "This device has no file picker. Add the playlist by its web address instead, or install a file manager app from your app store."
    }

    // ---------- catalogues ----------

    private fun loadLive(p: Playlist, refresh: Boolean = false) {
        clearCatalogues()
        fromProvider.clear()
        if (refresh) { repo.invalidate(p.id, keepSaved = true); fromProvider += listOf("movies", "series") }
        live = Load.Loading
        liveJob = viewModelScope.launch {
            // What was saved last time opens at once; a newer list then replaces it quietly.
            val old = if (refresh) null else saved { repo.live(p, settings.liveFormat, Repository.Source.SAVED) }
            if (old != null && old.channels.isNotEmpty()) {
                showLive(p, old)
                loadEpg(p, old.channels)
                if (aged(p, ContentKind.LIVE)) renew(p, old)
                // An account that ran out, or is about to, may have been renewed since.
                else if (XtreamParser.ending(p.expiresAt, System.currentTimeMillis()) != null) { whenCalm(); saved { repo.renewAuth(p) }; afterCatalogueLoaded(p) }
                return@launch
            }
            try {
                val lib = repo.live(p, settings.liveFormat)
                showLive(p, lib)
                afterCatalogueLoaded(p)
                loadEpg(p, lib.channels, force = refresh)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                val before = if (refresh) saved { repo.live(p, settings.liveFormat, Repository.Source.SAVED) }?.takeIf { it.channels.isNotEmpty() } else null
                if (before == null) { live = Load.Failed(friendly(e, p)); return@launch }
                // The films and series are no newer either.
                fromProvider.clear()
                showLive(p, before)
                loadEpg(p, before.channels)
                kept(p, e)
            }
        }
    }

    /** Whether what was saved of a playlist is old enough to ask for it again. */
    private fun aged(p: Playlist, kind: ContentKind) = p.type != PlaylistType.M3U_FILE && (repo.savedAge(p, kind) ?: 0) > NEW_ENOUGH

    /** Newer channels, without anybody noticing. */
    private suspend fun renew(p: Playlist, old: LiveLibrary) {
        whenCalm()
        val new = saved { withContext(Quiet.context) { repo.live(p, settings.liveFormat, Repository.Source.FRESH).takeIf { it != old } } }
        if (new != null && new.channels.isNotEmpty()) {
            showLive(p, new)
            before = before?.let { Seat(it.item, null) }; seat = seat?.let { Seat(it.item, null) }
            (epg as? Load.Ready)?.data?.let { d -> epgMap = withContext(Quiet.context) { EpgMatcher.match(new.channels, d) } }
        }
        afterCatalogueLoaded(p)
    }

    /** Whether the app is what the TV shows. */
    var inFront = false; private set

    /**
     * The app is in front, perhaps again after days: TVs and sticks keep it as it was left. What couldn't be loaded then
     * is tried again, and what has grown old is fetched anew at a quiet moment.
     */
    fun arrive() {
        inFront = true
        freshen()
        lookForNewer()
        keepReminders()
    }

    // ---------- reminders ----------

    fun isReminded(ch: Channel, p: Programme?): Boolean = p != null && reminders.any { it.isFor(ch, p) }

    private data class Asked(val guide: Any?, val map: Any?, val list: Any?, val ids: List<String>)
    private fun lookTonight() {
        viewModelScope.launch {
            snapshotFlow {
                val p = activePlaylist?.id
                val ids = (history.asSequence().map { it.ref } + favourites.asSequence().map { it.ref }).filter { it.kind == ContentKind.LIVE && it.playlistId == p }.map { it.id }.distinct().take(30).toList()
                Asked((epg as? Load.Ready)?.data, epgMap, (live as? Load.Ready)?.data?.let { if (lands == null) it.channels else wholeLive?.channels }, ids)
            }.collectLatest { q ->
                val guide = q.guide as? EpgData; @Suppress("UNCHECKED_CAST") val all = q.list as? List<Channel>; @Suppress("UNCHECKED_CAST") val map = q.map as? Map<String, String>
                if (guide == null || all == null || map == null || q.ids.isEmpty()) { tonight = emptyList(); return@collectLatest }
                val chans = withContext(Dispatchers.Default) { val set = q.ids.toHashSet(); val here = HashMap<String, Channel>(); for (c in all) if (c.ref.id in set) here.putIfAbsent(c.ref.id, c); q.ids.mapNotNull { here[it] } }
                while (true) {
                    tonight = withContext(Dispatchers.Default) { Tonight.pick(chans.map { c -> map[c.ref.key]?.let { guide.programmes[it] }.orEmpty() }, System.currentTimeMillis()).map { Evening(chans[it.channel], it.programme) } }
                    delay(300_000)
                }
            }
        }
    }

    /** Will tell when a programme begins, or won't any more. */
    fun remind(ch: Channel, p: Programme) {
        val was = isReminded(ch, p)
        reminders = Reminders.toggled(reminders, Reminder(ch.ref, ch.name, ch.logo, p.title, p.start, p.stop))
        reminders.let { all -> persist { repo.saveReminders(all) } }
        show(if (was) "Reminder removed" else "Reminder set for ${formatSoon(p.start, settings.use24h)}. RiggyIPTV has to be open then.")
        keepReminders()
    }

    /** Waits for the next one. */
    private fun keepReminders() {
        reminderJob?.cancel()
        if (reminders.isEmpty()) return
        reminderJob = viewModelScope.launch {
            while (isActive) {
                val now = System.currentTimeMillis()
                val ahead = Reminders.ahead(reminders, now)
                if (ahead.size < reminders.size) { reminders = ahead; persist { repo.saveReminders(ahead) } }
                val r = Reminders.due(ahead, now)
                // Not over the opening, or in the middle of a word.
                if (r != null && inFront && opening == null && calling == null && !Typing.busy && live !is Load.Loading) call(r)
                val rest = Reminders.rest(reminders, System.currentTimeMillis()) ?: break
                delay(rest.coerceIn(1_000L, 30_000L))
            }
        }
    }

    private fun call(r: Reminder) {
        reminders = reminders - r
        reminders.let { all -> persist { repo.saveReminders(all) } }
        val on = playback.isOpen && playback.current?.ref?.same(r.channel) == true
        if (on) { if (mini) show("${r.title} is beginning") else playback.say("${r.title} is beginning"); return }
        callYes = true
        calledAt = android.os.SystemClock.elapsedRealtime()
        calling = r
        viewModelScope.launch { delay(40_000); if (calling === r) calling = null }
    }

    /** What the remote does while a reminder is up. Nothing in the first moment: that was meant for something else. */
    fun answerKey(code: Int, down: Boolean): Boolean {
        val r = calling ?: return false
        val yes = when (code) {
            android.view.KeyEvent.KEYCODE_DPAD_LEFT -> { if (down) callYes = true; return true }
            android.view.KeyEvent.KEYCODE_DPAD_RIGHT -> { if (down) callYes = false; return true }
            android.view.KeyEvent.KEYCODE_DPAD_UP, android.view.KeyEvent.KEYCODE_DPAD_DOWN -> return true
            android.view.KeyEvent.KEYCODE_DPAD_CENTER, android.view.KeyEvent.KEYCODE_ENTER, android.view.KeyEvent.KEYCODE_NUMPAD_ENTER, android.view.KeyEvent.KEYCODE_BUTTON_A -> callYes
            android.view.KeyEvent.KEYCODE_BACK, android.view.KeyEvent.KEYCODE_ESCAPE -> false
            else -> return false
        }
        if (down && android.os.SystemClock.elapsedRealtime() - calledAt > 700L) { handled = code; answer(r, yes) }
        return true
    }

    fun answer(r: Reminder, yes: Boolean) {
        if (calling !== r) return
        calling = null
        if (!yes) return
        val ch = channelByRef(r.channel)
        if (ch == null) { show(if (r.channel.playlistId != activePlaylist?.id) "${Tidy.channel(r.on).title} is in another playlist" else "${Tidy.channel(r.on).title} isn't in your playlist any more"); return }
        playChannel(ch, channelsIn(ch.group).filterNot { Names.isHeading(it.name) })
    }

    /** A version that's newer than this one (see [Newest]). */
    var newer by mutableStateOf<Newest.Version?>(null); private set
    /** How it gets on this TV (see [Update]): not yet asked for, on its way (in percent, or -1), here, or what went wrong. */
    sealed interface Coming {
        data object No : Coming
        data class Part(val percent: Int) : Coming
        data class Here(val file: java.io.File) : Coming
        data class Wrong(val why: String) : Coming
    }
    var coming by mutableStateOf<Coming>(Coming.No); private set
    private var comingJob: Job? = null

    /** Gets the newer version and has Android put it in; pressed again meanwhile, it stops. */
    fun update() {
        val v = newer ?: return
        val app = getApplication<android.app.Application>()
        when (val c = coming) {
            is Coming.Part -> { comingJob?.cancel(); coming = Coming.No }
            is Coming.Here -> if (c.file.exists()) hand(c.file) else { coming = Coming.No; update() }
            else -> {
                coming = Coming.Part(0)
                comingJob = viewModelScope.launch {
                    try {
                        val f = Update.fetch(app, v) { p -> viewModelScope.launch { if (coming is Coming.Part) coming = Coming.Part(p) } }
                        coming = Coming.Here(f)
                        // Whoever has left the app meanwhile finds it in Settings.
                        if (inFront) hand(f)
                    } catch (e: CancellationException) { throw e
                    } catch (e: Exception) {
                        coming = Coming.Wrong((if (e is UserFacingException) e.message.orEmpty() else "It couldn't be downloaded. Is the TV connected to the internet?") + " You can also get it with Downloader, as before.")
                    }
                }
            }
        }
    }

    /** Android didn't let this app bring others yet when it was given one, and asked somebody to allow it. */
    private var refused = false
    private fun hand(f: java.io.File) {
        val app = getApplication<android.app.Application>()
        refused = !Update.may(app)
        Update.refused(app, refused)
        if (!Update.hand(app, f)) coming = Coming.Wrong("This TV can't install it from here. Get it with Downloader, as before.")
    }

    /** Back in the app. If it has just been allowed to bring others, the update goes on by itself. */
    fun returned() {
        val c = coming as? Coming.Here ?: return
        if (refused && Update.may(getApplication()) && c.file.exists()) hand(c.file)
    }

    /** The app was closed by Android when it was allowed to, and has been opened again: the update goes on. */
    private suspend fun goesOn(): Boolean {
        val app = getApplication<android.app.Application>()
        val (v, f) = withContext(Dispatchers.IO) {
            val v = repo.loadNewest()?.first
            (v to if (v != null && Update.may(app)) Update.waiting(app, v) else null).also { Update.refused(app, false) }
        }
        if (v == null || f == null || !inFront || playback.isOpen || screen != Screen.Top(Section.HOME)) return false
        newer = v
        coming = Coming.Here(f)
        go(Section.SETTINGS, focusContent = true); settingsPart = NEWER; focus.request("settings:newer")
        hand(f)
        return true
    }

    private var looking = false

    /** Once a day at most, a while after the app has opened, and said once. After that it's in Settings until it's there. */
    private fun lookForNewer() {
        if (looking) return
        looking = true
        viewModelScope.launch {
            try {
                if (!Update.possible || withContext(Dispatchers.IO) { Newest.fromAStore(getApplication()) }) return@launch
                val before = withContext(Dispatchers.IO) { repo.loadNewest() }
                fun there(v: Newest.Version?) = v?.takeIf { it.build > BuildConfig.VERSION_CODE }
                newer = there(before?.first)
                // One that's here already doesn't have to come again.
                if (coming == Coming.No) withContext(Dispatchers.IO) { newer?.let { Update.waiting(getApplication(), it) } ?: run { Update.tidy(getApplication()); null } }?.let { if (coming == Coming.No) coming = Coming.Here(it) }
                delay(40_000)
                val now = System.currentTimeMillis()
                var told = before?.third ?: 0
                val v = if (before != null && now - before.second in 0..20 * 3600_000L) before.first else Newest.ask() ?: return@launch
                if (v.build != before?.first?.build && coming is Coming.Here) coming = Coming.No
                newer = there(v)
                if (newer != null && told != v.build && !playback.isOpen && message == null) { told = v.build; show("RiggyIPTV ${v.name} is out. You can get it in Settings.") }
                withContext(Dispatchers.IO) { repo.saveNewest(v, if (v === before?.first) before.second else now, told) }
            } finally { looking = false }
        }
    }

    /** What has been typed for a new playlist: typing takes long enough with a remote not to lose it to a press of Back. */
    class Draft(var kind: String = "", var name: String = "", var server: String = "", var username: String = "", var password: String = "", var url: String = "", var epg: String = "")
    var draft = Draft(); private set
    fun leave() { inFront = false; flush() }

    private fun freshen() {
        val p = activePlaylist ?: return
        val lib = wholeLive?.takeIf { live is Load.Ready }
        if (lib == null) { if (live is Load.Failed) loadLive(p); return }
        if (liveJob?.isActive != true && aged(p, ContentKind.LIVE)) liveJob = viewModelScope.launch { renew(p, lib) }
        val films = wholeMovies?.takeIf { movies is Load.Ready }
        if (films != null && moviesJob?.isActive != true && aged(p, ContentKind.MOVIE)) moviesJob = viewModelScope.launch { renewMovies(p, films) }
        val shows = wholeSeries?.takeIf { series is Load.Ready }
        if (shows != null && seriesJob?.isActive != true && aged(p, ContentKind.SERIES)) seriesJob = viewModelScope.launch { renewSeries(p, shows) }
        if (epg is Load.Ready) ensureEpg(force = false)
    }
    private suspend fun renewMovies(p: Playlist, old: VodLibrary) {
        whenCalm()
        saved { withContext(Quiet.context) { repo.movies(p).takeIf { it != old } } }?.takeIf { it.movies.isNotEmpty() }?.let { showMovies(p, it) }
    }
    private suspend fun renewSeries(p: Playlist, old: SeriesLibrary) {
        whenCalm()
        saved { withContext(Quiet.context) { repo.series(p).takeIf { it != old } } }?.takeIf { it.series.isNotEmpty() }?.let { showSeries(p, it) }
    }

    /** Null when it doesn't work out; the caller has something else to show. */
    private suspend fun <T> saved(load: suspend () -> T): T? =
        try { load() } catch (e: CancellationException) { throw e } catch (_: Throwable) { null }

    private fun afterCatalogueLoaded(of: Playlist) {
        // As it is by now: it can have been given another name since.
        val p = playlists.firstOrNull { it.id == of.id } ?: return
        val auth = repo.cachedAuth(p.id)
        var updated = p
        if (auth != null && auth.expiresAt != p.expiresAt) updated = updated.copy(expiresAt = auth.expiresAt)
        val advertised = if (p.type != PlaylistType.XTREAM) repo.epgUrlFor(p.copy(epgUrl = "")) else p.advertisedEpgUrl
        if (advertised != p.advertisedEpgUrl) updated = updated.copy(advertisedEpgUrl = advertised)
        if (updated != p) upsertPlaylist(updated, activate = false)
    }

    fun retryLive() { activePlaylist?.let { loadLive(it, refresh = true) } }

    fun ensureMovies(force: Boolean = false) {
        val p = activePlaylist ?: return
        if (!force && (movies is Load.Ready || movies is Load.Loading)) return
        moviesJob?.cancel()
        movies = Load.Loading
        moviesJob = viewModelScope.launch {
            val skipSaved = fromProvider.remove("movies") || force
            val old = if (skipSaved) null else saved { repo.movies(p, Repository.Source.SAVED) }
            if (old != null) {
                showMovies(p, old)
                if (aged(p, ContentKind.MOVIE)) renewMovies(p, old)
                return@launch
            }
            try { showMovies(p, repo.movies(p)) } catch (e: CancellationException) { throw e } catch (e: Throwable) {
                val before = if (skipSaved) saved { repo.movies(p, Repository.Source.SAVED) } else null
                if (before == null) movies = Load.Failed(friendly(e, p)) else { kept(p, e); showMovies(p, before) }
            }
        }
    }

    fun ensureSeries(force: Boolean = false) {
        val p = activePlaylist ?: return
        if (!force && (series is Load.Ready || series is Load.Loading)) return
        seriesJob?.cancel()
        series = Load.Loading
        seriesJob = viewModelScope.launch {
            val skipSaved = fromProvider.remove("series") || force
            val old = if (skipSaved) null else saved { repo.series(p, Repository.Source.SAVED) }
            if (old != null) {
                showSeries(p, old)
                if (aged(p, ContentKind.SERIES)) renewSeries(p, old)
                return@launch
            }
            try { showSeries(p, repo.series(p)) } catch (e: CancellationException) { throw e } catch (e: Throwable) {
                val before = if (skipSaved) saved { repo.series(p, Repository.Source.SAVED) } else null
                if (before == null) series = Load.Failed(friendly(e, p)) else { kept(p, e); showSeries(p, before) }
            }
        }
    }

    fun ensureSeasons(s: Series, force: Boolean = false) {
        val key = s.ref.key
        val current = seasons[key]
        if (!force && (current is Load.Ready || current is Load.Loading)) return
        val p = playlists.firstOrNull { it.id == s.ref.playlistId } ?: run {
            seasons[key] = Load.Failed("This series' playlist was deleted.")
            return
        }
        seasons[key] = Load.Loading
        viewModelScope.launch {
            seasons[key] = try {
                val (list, more) = repo.seasons(p, s)
                about[key] = more
                if (list.isEmpty()) Load.Failed("Your provider didn't list any episodes for this series.") else Load.Ready(list)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                Load.Failed(friendly(e, p))
            }
        }
    }

    fun ensureMovieInfo(m: Movie) {
        if (movieInfo.containsKey(m.ref.key)) return
        val p = playlists.firstOrNull { it.id == m.ref.playlistId } ?: return
        movieInfo[m.ref.key] = m
        viewModelScope.launch {
            val (detailed, more) = repo.movieDetails(p, m)
            movieInfo[m.ref.key] = detailed
            about[m.ref.key] = more
        }
    }

    fun ensureEpg(force: Boolean) {
        val p = activePlaylist ?: return
        // Those that are hidden too: they may be shown again later.
        val lib = wholeLive?.takeIf { live is Load.Ready } ?: return
        val stale = System.currentTimeMillis() - epgLoadedAt > NEW_ENOUGH
        if (!force && epg is Load.Loading) return
        if (!force && epg is Load.Ready && !stale) return
        loadEpg(p, lib.channels, force)
    }

    private fun loadEpg(p: Playlist, channels: List<Channel>, force: Boolean = false) {
        epgJob?.cancel()
        if (repo.epgUrlFor(p).isBlank()) {
            epg = Load.Failed("No TV guide address is set for this playlist. Open Playlists, edit the playlist and add an XMLTV address.")
            return
        }
        val showing = epg is Load.Ready
        if (!showing || force) epg = Load.Loading
        epgJob = viewModelScope.launch {
            fun show(g: Pair<EpgData, Map<String, String>>, age: Long) { epg = Load.Ready(g.first); epgMap = g.second; epgLoadedAt = System.currentTimeMillis() - age }
            try {
                // The last one still says what's on, and opens at once; a newer one can wait for a quiet moment.
                val old = if (force || showing) null else saved { repo.savedGuide(p)?.let { (d, age) -> withContext(Dispatchers.Default) { d to EpgMatcher.match(channels, d) } to age } }
                if (old != null) {
                    show(old.first, old.second.coerceAtMost(NEW_ENOUGH * 2))
                    if (old.second < NEW_ENOUGH) return@launch
                }
                if (old != null || showing && !force) whenCalm()
                val new = withContext(Quiet.context) { val d = repo.epg(p, channels); d to EpgMatcher.match(channels, d) }
                show(new, 0L)
                if (new.first.warning.isNotBlank()) this@AppViewModel.show(new.first.warning)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                if (epg is Load.Ready) return@launch
                // The last one still says what's on.
                val before = if (force) saved { repo.savedGuide(p)?.let { (d, age) -> withContext(Dispatchers.Default) { d to EpgMatcher.match(channels, d) } to age } } else null
                if (before != null) show(before.first, before.second) else epg = Load.Failed("TV guide: ${friendly(e, p)}")
            }
        }
    }

    /** What a programme is about, from the guide's file where that has it. */
    fun about(p: Programme): String = (epg as? Load.Ready)?.data?.about(p) ?: p.description

    fun programmesFor(ch: Channel): List<Programme> {
        val data = (epg as? Load.Ready)?.data ?: return emptyList()
        val id = epgMap[ch.ref.key] ?: return emptyList()
        return data.programmes[id].orEmpty()
    }

    fun nowNext(ch: Channel, now: Long = System.currentTimeMillis()): Pair<Programme?, Programme?> =
        EpgMatcher.nowNext(programmesFor(ch), now)

    // ---------- add from phone ----------

    /** Fetches playlists sent from a phone (throttled), decrypts them and adds them. */
    fun checkPhonePlaylists(force: Boolean = false) {
        val id = pairing ?: return
        val now = System.currentTimeMillis()
        if (phoneJob?.isActive == true) return
        if (!force && now - lastPhoneCheck < 8_000L) return
        lastPhoneCheck = now
        phoneJob = viewModelScope.launch {
            try {
                val messages = relay.poll(id.topic, pairingSince)
                for (m in messages) {
                    val playlist = try {
                        Pairing.parsePlaylist(Pairing.decrypt(id, m.text))
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        null // not for this TV's key (e.g. an old link) or damaged
                    }
                    if (playlist != null) importFromPhone(playlist)
                    pairingSince = m.id
                    persist { repo.savePairing(id, pairingSince) }
                }
                phoneStatus = "Last checked " + formatClock(System.currentTimeMillis(), settings.use24h)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                phoneStatus = "Couldn't check for playlists from your phone: ${friendly(e)}"
            }
        }
    }

    private suspend fun importFromPhone(r: RemotePlaylist) {
        try {
            val link = if (r.type == "m3u") XtreamUrls.parseGetPhpLink(r.url) else null
            val built: Playlist = if (r.type == "xtream" || link != null) {
                val server = link?.server ?: r.server
                val user = link?.username ?: r.username
                val pass = link?.password ?: r.password
                val (base, auth) = repo.verifyXtream(server, user, pass)
                Playlist(newId(), r.name.ifBlank { hostName(base) }, PlaylistType.XTREAM, base, user, pass, r.epgUrl, System.currentTimeMillis(), auth.expiresAt)
            } else {
                val id = newId()
                val lib = repo.fetchM3u(id, r.url)
                Playlist(id, r.name.ifBlank { hostName(r.url) }, PlaylistType.M3U_URL, r.url, epgUrl = r.epgUrl,
                    addedAt = System.currentTimeMillis(), advertisedEpgUrl = lib.epgUrl)
            }
            // The same login sent twice updates the existing playlist instead of adding a copy.
            val existing = playlists.firstOrNull { it.type == built.type && it.source == built.source && it.username == built.username }
            val p = if (existing != null) built.copy(id = existing.id, addedAt = existing.addedAt) else built
            val firstPlaylist = playlists.isEmpty() || activePlaylist == null
            val along = r.favourites.values.sumOf { it.size }
            if (along > 0) {
                comingFavourites = comingFavourites + r.favourites.map { (kind, ids) -> "${p.id}|${kind.name}" to ids }
                if (r.ownOrder && ContentKind.LIVE in r.favourites) comingFavourites = comingFavourites + ("${p.id}|$ORDER" to listOf("1"))
                persist { repo.saveComing(comingFavourites) }
            }
            val with = if (along == 0) "" else if (along == 1) ", with its favourite" else ", with its $along favourites"
            upsertPlaylist(p, activate = firstPlaylist)
            if (firstPlaylist || screen is Screen.EditPlaylist) {
                if (!firstPlaylist) {
                    settings = settings.copy(activePlaylistId = p.id)
                    persist { repo.saveSettings(settings) }
                }
                finishForm(p, "Added ${p.name} from your phone$with")
            } else {
                // What's in use shows them at once.
                if (along > 0 && p.id == activePlaylist?.id) { wholeLive?.let { showLive(p, it) }; wholeMovies?.let { showMovies(p, it) }; wholeSeries?.let { showSeries(p, it) } }
                show(if (p.id == activePlaylist?.id) "${p.name} came from your phone again$with." else "Added ${p.name} from your phone$with. Choose it in Playlists to use it.")
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            show("A playlist sent from a phone couldn't be added: ${Errors.friendly(e, listOf(r.password, r.username))}", error = true)
        }
    }

    /** Makes a new QR code / link; the old one stops working. */
    fun resetPhoneLink() {
        val fresh = Pairing.generate()
        pairing = fresh
        pairingSince = ""
        persist { repo.savePairing(fresh, "") }
        show("New phone link created. The old QR code no longer works.")
    }

    // ---------- catch-up ----------

    /** Past programmes for a catch-up channel: from the provider (Xtream) or from the TV guide (M3U). */
    fun catchupFor(ch: Channel): Load<List<Programme>> {
        val p = playlists.firstOrNull { it.id == ch.ref.playlistId } ?: return Load.Failed("This channel's playlist was deleted.")
        if (p.type == PlaylistType.XTREAM) return catchupLists[ch.ref.key] ?: Load.Loading
        return when (val e = epg) {
            is Load.Ready -> Load.Ready(programmesFor(ch))
            is Load.Failed -> Load.Failed("Catch-up for this playlist uses the TV guide, which couldn't be loaded. ${e.message}")
            else -> Load.Loading
        }
    }

    fun ensureCatchup(ch: Channel, force: Boolean = false) {
        val p = playlists.firstOrNull { it.id == ch.ref.playlistId } ?: return
        if (p.type != PlaylistType.XTREAM) { if (force) ensureEpg(force = true); return }
        val key = ch.ref.key
        val current = catchupLists[key]
        val now = android.os.SystemClock.elapsedRealtime()
        // What has just ended is only marked as recorded in a new list.
        val old = current is Load.Ready && now - (catchupAt[key] ?: 0L) > 10 * 60_000L
        if (!force && !old && (current is Load.Ready || current is Load.Loading)) return
        catchupAt[key] = now
        if (force || !old) catchupLists[key] = Load.Loading
        viewModelScope.launch {
            val new = try {
                Load.Ready(repo.catchupListings(p, ch))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                Load.Failed(friendly(e, p))
            }
            if (new is Load.Ready || catchupLists[key] !is Load.Ready) catchupLists[key] = new
        }
    }

    fun openCatchup(ch: Channel) = push(Screen.Catchup(ch))

    fun playCatchup(ch: Channel, prog: Programme) {
        val p = playlists.firstOrNull { it.id == ch.ref.playlistId } ?: return show("This channel's playlist was deleted.", error = true)
        val now = System.currentTimeMillis()
        val ref = if (p.type == PlaylistType.XTREAM) {
            val computed = Catchup.xtreamStartFor(prog.start, repo.serverTimezone(p))
            val start = prog.serverStart.ifBlank { computed }
            MediaRef(p.id, ContentKind.CATCHUP, "${ch.ref.id}|$start|${Catchup.durationMinutes(prog)}|$computed", "ts")
        } else {
            MediaRef(
                p.id, ContentKind.CATCHUP, "${ch.ref.id}|${prog.start}|${prog.stop}", "",
                Catchup.m3uUrl(ch.ref.directUrl, ch.catchupType, ch.catchupSource, prog.start, prog.stop, now),
                ch.ref.userAgent, ch.ref.referrer
            )
        }
        val pattern = if (settings.use24h) "EEE d MMM, HH:mm" else "EEE d MMM, h:mm a"
        val whenText = java.text.SimpleDateFormat(pattern, java.util.Locale.getDefault()).format(java.util.Date(prog.start))
        val item = PlayItem(ref, prog.title, "${Tidy.channel(ch.name).title}, $whenText", ch.logo, airedFrom = prog.start)
        openPlayer(listOf(item), 0, resumePositionFor(item))
    }

    fun channelByRef(ref: MediaRef): Channel? = (live as? Load.Ready)?.data?.channels?.firstOrNull { it.ref.same(ref) }
        ?: (if (lands == null) null else wholeLive?.channels?.firstOrNull { it.ref.same(ref) }?.takeUnless(::isHidden))
    /** It's in a category that was hidden by hand. */
    private fun isHidden(c: Channel): Boolean { val out = hiddenIn(Section.LIVE); return c.group in out && c.also.all { it in out } }

    // ---------- settings ----------

    fun setLiveFormat(f: LiveFormat) {
        settings = settings.copy(liveFormat = f)
        persist { repo.saveSettings(settings) }
        show("Live stream format: ${f.label}")
    }

    fun setUse24h(v: Boolean) {
        settings = settings.copy(use24h = v)
        persist { repo.saveSettings(settings) }
    }

    /** The whole picture, cut off at its edges, stretched, and round again. */
    fun nextPictureSize() {
        val all = com.riggyiptv.app.core.PictureSize.entries
        val next = all[(settings.picture.ordinal + 1) % all.size]
        settings = settings.copy(picture = next)
        playback.say("Picture: ${next.label}")
        persist { repo.saveSettings(settings) }
    }

    override fun lastTouch(): Long = touched
    override fun onSleep() { closePlayer(); show("The sleep timer turned the picture off.") }
    /** Back to where it was chosen. */
    override fun onFinished() {
        val last = playback.current?.ref?.kind == ContentKind.EPISODE && playback.nextEpisode == null && playback.queue.size > 1
        closePlayer()
        if (last) show("That was the last episode.")
    }

    fun setEvenSound(v: Boolean) {
        settings = settings.copy(evenSound = v)
        playback.evenSound = v
        persist { repo.saveSettings(settings) }
    }

    /** Moves the sound of what's playing, or of everything, by so many milliseconds. */
    fun moveSound(by: Int, everything: Boolean) {
        val now = playback.current ?: return
        val key = if (everything) null else soundKey(now.ref, now.parentId)
        settings = settings.withLips(key, (if (key == null) settings.lips else settings.lipsOf[key] ?: 0) + by)
        playback.lipsMoved()
        persist { repo.saveSettings(settings) }
    }
    /** By how much the sound of what's playing is moved, all in all. */
    val soundMoved: Int get() = playback.current?.let { settings.lips + (settings.lipsOf[soundKey(it.ref, it.parentId)] ?: 0) } ?: 0

    fun setAutoplayNext(v: Boolean) {
        settings = settings.copy(autoplayNext = v)
        playback.autoplay = v
        persist { repo.saveSettings(settings) }
    }

    fun setOpenLast(v: Boolean) {
        settings = settings.copy(openLast = v)
        persist { repo.saveSettings(settings) }
    }

    /** Whether the player says what is being played (see Details.kt). */
    var showsDetails by mutableStateOf(false)

    /** Trailers are on YouTube: its app on the TV plays them, or whatever else opens its addresses. */
    fun openTrailer(id: String) {
        val app = getApplication<Application>()
        val watch = android.net.Uri.parse("https://www.youtube.com/watch?v=$id")
        for (name in listOf("com.google.android.youtube.tv", "com.amazon.firetv.youtube", "com.google.android.youtube", null)) {
            val i = android.content.Intent(android.content.Intent.ACTION_VIEW, watch).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK).setPackage(name)
            if (runCatching { app.startActivity(i) }.isSuccess) return
        }
        show("Trailers open in the YouTube app. Install it on this TV first.")
    }

    // ---------- when the app opens ----------

    /** The channel that was on last, if it's still there and not hidden. */
    private fun lastOn(): WatchEntry? = history.firstOrNull { it.ref.kind == ContentKind.LIVE && it.ref.playlistId == activePlaylist?.id }?.takeIf { channelByRef(it.ref) != null }

    /** Whether it's the internet, the provider or the subscription when something stops. */
    val lineCheck by lazy { LineCheck(this, viewModelScope) }
    /** From a channel or film that doesn't play. */
    fun findOutWhy() {
        closePlayer()
        go(Section.SETTINGS); settingsPart = LINE; focus.request("settings:line")
        lineCheck.start(getApplication<Application>())
    }

    /** Which line of the menu in Settings the remote is on; nothing for the first. */
    var settingsPart by mutableStateOf<String?>(null)

    /** Something to tell after an update. Those who have just begun with the app know nothing else. */
    val hasNews: Boolean get() = settings.newsRead != NEWS && playlists.isNotEmpty()
    fun newsRead() {
        settings = settings.copy(newsRead = NEWS)
        persist { repo.saveSettings(settings) }
    }

    private var openedUp = false
    /** The opening is over, for the first time. */
    fun openedUp() {
        if (openedUp) return
        openedUp = true
        if (Update.possible && Update.wasRefused(getApplication())) viewModelScope.launch { if (!goesOn()) begin() } else begin()
    }

    /** With the setting on, the last channel comes on, unless somebody is doing something already. */
    private fun begin() {
        // Told once; it stays in Settings until it has been read.
        if (hasNews && settings.newsRead != "$NEWS?") {
            settings = settings.copy(newsRead = "$NEWS?")
            persist { repo.saveSettings(settings) }
            show("RiggyIPTV was updated. What's new is in Settings.")
        }
        if (!settings.openLast) return
        val since = android.os.SystemClock.elapsedRealtime()
        viewModelScope.launch {
            // With a playlist that is saved it's there already.
            for (i in 0 until 100) { if (live is Load.Ready || live is Load.Failed) break; delay(200) }
            if (playback.isOpen || touched > since || screen != Screen.Top(Section.HOME)) return@launch
            lastOn()?.let { playEntry(it) }
        }
    }

    // ---------- the guide's clock ----------

    /** Something that's on now, to see whether the guide is right: on the channel that was watched last, or on any other. */
    fun guideExample(): Pair<Channel, Programme>? {
        val all = (live as? Load.Ready)?.data?.channels ?: return null
        val seen = history.asSequence().filter { it.ref.kind == ContentKind.LIVE }.mapNotNull { channelByRef(it.ref) }.take(10)
        return (seen + all.asSequence().filterNot { Names.isHeading(it.name) }.take(200)).firstNotNullOfOrNull { c -> nowNext(c).first?.let { c to it } }
    }

    private var guideJob: Job? = null

    /** Some providers' guides say everything an hour early or late: all of it is moved, recordings and reminders too. */
    fun moveGuide(minutes: Int) {
        val old = activePlaylist ?: return
        val to = minutes.coerceIn(-MOST_SHIFT, MOST_SHIFT)
        if (old.guideShift == to) return
        val by = (to - old.guideShift) * 60_000L
        val p = old.copy(guideShift = to)
        playlists = playlists.map { if (it.id == p.id) p else it }
        persist { repo.savePlaylists(playlists) }
        catchupLists.clear(); catchupAt.clear()
        if (reminders.any { it.channel.playlistId == p.id }) {
            reminders = reminders.map { if (it.channel.playlistId == p.id) it.copy(start = it.start + by, stop = it.stop + by) else it }
            persist { repo.saveReminders(reminders) }
        }
        val channels = wholeLive?.takeIf { live is Load.Ready }?.channels ?: return
        if (epg is Load.Loading) { epg = Load.Idle; loadEpg(p, channels); return }
        epgJob?.cancel(); guideJob?.cancel()
        guideJob = viewModelScope.launch {
            // The one that's here shows it at once. It was cut to what's near, so a new one follows when nobody moves it any more.
            runCatching { repo.savedGuide(p) }.getOrNull()?.let { (d, _) -> val m = withContext(Dispatchers.Default) { EpgMatcher.match(channels, d) }; epg = Load.Ready(d); epgMap = m }
            delay(5_000)
            if (activePlaylist?.id == p.id) loadEpg(p, channels)
        }
    }

    private fun speak(s: AppSettings) { settings = s; persist { repo.saveSettings(settings) } }
    /** Sound in several languages begins with the first one again, as it's sent. */
    fun forgetSound() = speak(settings.copy(soundIn = ""))
    fun setWords(v: WordSize) = speak(settings.copy(words = v))
    fun setWordsBoxed(v: Boolean) = speak(settings.copy(wordsBoxed = v))

    fun setPlainSound(v: Boolean) {
        settings = settings.copy(plainSound = v)
        playback.plainSound = v
        persist { repo.saveSettings(settings) }
    }

    fun setMatchPace(v: Boolean) {
        settings = settings.copy(matchPace = v)
        persist { repo.saveSettings(settings) }
    }

    fun clearHistory() {
        history = emptyList(); nexts = emptyMap()
        persist { repo.saveHistory(history); repo.saveNexts(nexts) }
        show("Recently watched cleared")
    }

    fun clearFavourites() {
        favourites = emptyList()
        persist { repo.saveFavourites(favourites) }
        show("Favourites cleared")
    }

    fun eraseEverything() {
        playback.close()
        historyJob?.cancel()
        clearCatalogues()
        persist { repo.eraseEverything() }
        playlists = emptyList(); history = emptyList(); nexts = emptyMap(); favourites = emptyList(); recentSearches = emptyList(); reminders = emptyList(); calling = null; hidden = emptyMap(); comingFavourites = emptyMap(); pin = null; unlocked = false; settings = AppSettings(); playback.plainSound = false; playback.evenSound = false; playback.autoplay = true
        stack = listOf(Screen.Top(Section.HOME))
        focus.request("first:HOME")
        show("All RiggyIPTV data was removed from this device")
    }

    // ---------- favourites ----------

    fun isFavourite(ref: MediaRef) = ref.key in favouriteKeys

    fun toggleFavourite(ref: MediaRef, title: String, image: String, group: String) {
        val added = !isFavourite(ref)
        favourites = Library.toggleFavourite(favourites, Favourite(ref, title, image, group, System.currentTimeMillis()))
        persist { repo.saveFavourites(favourites) }
        val name = shownName(ref, title)
        show(if (added) "Added $name to Favourites" else "Removed $name from Favourites")
    }

    fun toggleFavourite(ch: Channel) = toggleFavourite(ch.ref, ch.name, ch.logo, ch.group)

    /** The favourite channels in an order of their own from now on. New ones come after them. */
    fun sortFavourites(channels: List<Channel>) {
        val id = activePlaylist?.id ?: return
        favourites = Library.inOrder(favourites, channels.map { it.ref.key })
        settings = settings.copy(ownOrder = settings.ownOrder + id)
        persist { repo.saveFavourites(favourites); repo.saveSettings(settings) }
    }
    fun toggleFavourite(m: Movie) = toggleFavourite(m.ref, m.name, m.poster, m.group)
    fun toggleFavourite(s: Series) = toggleFavourite(s.ref, s.name, s.poster, s.group)

    // ---------- search ----------

    /** The search box of a page: what is typed in it, and what of the page's own things was found. */
    inner class PageSearch<T>(private val place: String, private val name: (T) -> String, private val all: () -> List<T>) {
        var query by mutableStateOf(""); private set
        /** Nothing while nothing is looked for. */
        var found by mutableStateOf<List<T>?>(null, referentialEqualityPolicy()); private set
        private var job: Job? = null

        fun look(q: String) {
            if (q.trim() != query.trim()) forgetPlace(place)
            query = q
            job?.cancel()
            if (q.isBlank()) { found = null; done = ""; return }
            job = viewModelScope.launch {
                delay(120)
                // Typing on only leaves fewer of those that were found.
                val list = found?.takeIf { done.length > 1 && q.startsWith(done, ignoreCase = true) } ?: all()
                found = withContext(Dispatchers.Default) { Finder.find(list, q, going = { isActive }, name = name) }
                done = q
            }
        }
        /** What [found] was found for. */
        private var done = ""
        /** The list has changed. */
        fun again() { if (query.isNotBlank()) { done = ""; look(query) } }
    }
    val movieSearch = PageSearch<Movie>("movies:found", { it.name }) { (movies as? Load.Ready)?.data?.movies.orEmpty() }
    val seriesSearch = PageSearch<Series>("series:found", { it.name }) { (series as? Load.Ready)?.data?.series.orEmpty() }

    /** Programmes with these words in their title, the soonest first, each on one channel: a favourite if there is one, or else the first that has it. */
    private suspend fun onTv(guide: EpgData, channels: List<Channel>, q: String): List<OnTv> {
        val map = epgMap; val loved = favouriteKeys; val now = System.currentTimeMillis()
        return withContext(Quiet.context) {
            val by = LinkedHashMap<String, Channel>()
            for (c in channels) { val id = map[c.ref.key] ?: continue; val had = by[id]; if (had == null || had.ref.key !in loved && c.ref.key in loved) by[id] = c }
            val seen = HashSet<String>()
            guide.find(by.keys, q, now, now + 48 * 3_600_000L) { isActive }.sortedWith(compareBy({ it.start }, { by[it.channelId]?.number ?: 0 }))
                .asSequence().mapNotNull { p -> by[p.channelId]?.let { OnTv(it, p) } }
                .filter { seen.add("${it.programme.start}|${Tidy.channel(it.channel.name).title}") }.take(30).toList()
        }
    }

    fun forgetSearches() { recentSearches = emptyList(); persist { repo.saveSearches(emptyList()) } }

    fun updateSearch(q: String) {
        // Something else is shown from its top.
        if (q != searchQuery) listStates.remove("search")
        searchQuery = q
        searchJob?.cancel()
        if (q.isBlank()) { searchResults = SearchResults(); searched = ""; return }
        val liveLib = (live as? Load.Ready)?.data
        val movieLib = (movies as? Load.Ready)?.data
        val seriesLib = (series as? Load.Ready)?.data
        searchJob = viewModelScope.launch {
            delay(250)
            val names = withContext(Dispatchers.Default) {
                SearchResults(
                    channels = Finder.find(liveLib?.channels.orEmpty(), q, 60, { isActive }) { it.name }.filterNot { Names.isHeading(it.name) },
                    movies = Finder.find(movieLib?.movies.orEmpty(), q, 60, { isActive }) { it.name },
                    series = Finder.find(seriesLib?.series.orEmpty(), q, 60, { isActive }) { it.name }
                )
            }
            // What's on, which takes longer to go through, comes after that. Until then what was there for fewer letters stays.
            val guide = (epg as? Load.Ready)?.data?.takeIf { q.trim().length >= 3 }
            val finder = Finder(q)
            searchResults = names.copy(onTv = if (guide == null) emptyList() else searchResults.onTv.filter { finder.matches(it.programme.title) })
            if (guide != null) {
                delay(200)
                val on = onTv(guide, liveLib?.channels.orEmpty(), q)
                searchResults = names.copy(onTv = on)
            }
            searched = q
            delay(1_300)
            if (q.trim().length >= 3 && !searchResults.isEmpty) {
                val t = q.trim()
                // "arena" typed on from "are" takes its place.
                val all = (listOf(t) + recentSearches.filterNot { t.startsWith(it, ignoreCase = true) }).take(8)
                if (all != recentSearches) { recentSearches = all; persist { repo.saveSearches(all) } }
            }
        }
    }

    // ---------- playback ----------

    private fun openPlayer(items: List<PlayItem>, index: Int, startAt: Long, small: Boolean = false) {
        focus.save(PLAYER_SLOT)
        mini = small
        playback.open(items, index, startAt)
    }

    /** Shrinks the player to the corner; the menus come back and playback carries on. */
    fun shrinkPlayer() {
        mini = true
        focus.restore(PLAYER_SLOT)
    }

    fun expandPlayer() {
        if (!playback.isOpen) return
        focus.save(PLAYER_SLOT)
        mini = false
    }

    fun closePlayer() {
        val wasMini = mini
        mini = false
        playback.close()
        if (!wasMini) focus.restore(PLAYER_SLOT)
    }

    /** Channels as things to play, each made when it's asked for: "All channels" can be sixty thousand. */
    private class Lineup(val channels: List<Channel>) : AbstractList<PlayItem>(), RandomAccess {
        override val size: Int get() = channels.size
        override fun get(index: Int): PlayItem = channels[index].let { PlayItem(it.ref, it.name, it.group, it.logo) }
        override fun equals(other: Any?): Boolean = other is Lineup && other.channels === channels
        override fun hashCode(): Int = System.identityHashCode(channels)
    }

    fun playChannel(ch: Channel, context: List<Channel>, small: Boolean = false) {
        // Choosing the channel that's already in the corner opens it up again.
        if (mini && playback.current?.ref?.key == ch.ref.key) { expandPlayer(); return }
        val list = context.ifEmpty { listOf(ch) }
        val idx = list.indexOfFirst { it.ref.same(ch.ref) }.coerceAtLeast(0)
        openPlayer(Lineup(list), idx, 0L, small)
    }

    // ---------- the same channel with another kind of picture ----------

    /** The channel that's on, in every kind of picture that the provider has it in (see [Versions]). Empty when there's only this one. */
    var versions by mutableStateOf<List<ChannelVersion>>(emptyList()); private set
    /** The one that was chosen last: going round them quickly only opens the one it ends on. */
    var version by mutableStateOf<ChannelVersion?>(null); private set
    private var versionsJob: Job? = null
    private var versionJob: Job? = null

    private fun findVersions(item: PlayItem) {
        val known = versions.firstOrNull { it.channel.ref.key == item.ref.key }
        if (known != null) { version = known; return }
        versionsJob?.cancel(); versionJob?.cancel()
        versions = emptyList(); version = null
        if (!item.isLive) return
        versionsJob = viewModelScope.launch {
            // The picture comes first.
            delay(2_500)
            while (live is Load.Loading) delay(1_000)
            val all = (live as? Load.Ready)?.data?.channels ?: return@launch
            val found = withContext(Dispatchers.Default) { all.firstOrNull { it.ref.same(item.ref) }?.let { Versions.of(it, all) } } ?: return@launch
            versions = found
            version = found.firstOrNull { it.channel.ref.key == item.ref.key }
        }
    }

    fun nextVersion() {
        val i = versions.indexOfFirst { it == version }
        val next = versions.getOrNull((i + 1) % versions.size.coerceAtLeast(1)) ?: return
        version = next
        versionJob?.cancel()
        versionJob = viewModelScope.launch { delay(700); play(next) }
    }
    fun play(v: ChannelVersion) { versionJob?.cancel(); version = v; playback.instead(PlayItem(v.channel.ref, v.channel.name, v.channel.group, v.channel.logo)) }

    /** What the line can carry when it can't carry this one, or another one for a TV that can't show it, or when it doesn't play at all. */
    val betterOne: ChannelVersion? get() {
        val on = versions.firstOrNull { it.channel.ref.key == playback.current?.ref?.key }?.channel ?: return null
        return if (playback.ui.error != null || playback.ui.blind != null) Versions.instead(on, versions) else if (playback.struggles) Versions.lighter(on, versions, playback.onScreen?.videoSize?.height ?: 0) else null
    }

    fun playMovie(m: Movie) {
        val item = PlayItem(m.ref, m.name, listOf(m.year.ifBlank { Tidy.film(m.name).year }, Tidy.group(m.group).title).filter { it.isNotBlank() }.joinToString(", "), m.poster)
        openPlayer(listOf(item), 0, resumePositionFor(item))
    }

    internal fun episodes(s: Series, all: List<Season>): List<PlayItem> = all.flatMap { season ->
        season.episodes.map { e ->
            PlayItem(e.ref, e.title, "${Tidy.film(s.name).title}, S${season.number} E${e.number}", e.image.ifBlank { s.poster }, parentId = s.ref.key)
        }
    }

    /** An episode opened by itself ("Continue watching") gets the others of its series, so that it goes on with the next one. */
    private fun findEpisodes(item: PlayItem) {
        val p = playlists.firstOrNull { it.id == item.ref.playlistId } ?: return
        val id = item.parentId.split('|').drop(2).joinToString("|").ifBlank { return }
        viewModelScope.launch {
            // The picture comes first.
            withTimeoutOrNull(12_000L) { while (!playback.ui.playing) delay(250) }
            val all = episodesAround(item) ?: return@launch
            if (playback.current?.ref?.key == item.ref.key) playback.surround(all)
        }
    }

    /** All the episodes of the series that one belongs to, in their order. [anew]: as the provider has them now, not as they were when somebody looked at them. */
    private suspend fun episodesAround(item: PlayItem, anew: Boolean = false): List<PlayItem>? {
        val p = playlists.firstOrNull { it.id == item.ref.playlistId } ?: return null
        val id = item.parentId.split('|').drop(2).joinToString("|").ifBlank { return null }
        val s = wholeSeries?.series?.firstOrNull { it.ref.key == item.parentId }
            ?: Series(MediaRef(p.id, ContentKind.SERIES, id), item.subtitle.substringBeforeLast(", S").ifBlank { item.title }, "", item.image)
        val all = (seasons[item.parentId] as? Load.Ready)?.data?.takeIf { !anew } ?: saved { repo.seasons(p, s) }?.let { (list, more) ->
            if (list.isNotEmpty()) { seasons[item.parentId] = Load.Ready(list); about[item.parentId] = more }
            list
        }
        return all?.takeIf { it.isNotEmpty() }?.let { episodes(s, it) }
    }

    // ---------- what comes next in a series ----------

    /** Something was left or is over. If that was an episode, which one is the next? */
    private fun follows(e: WatchEntry) {
        if (e.ref.kind != ContentKind.EPISODE || e.parentId.isEmpty() || e.progress < Following.END || nexts[e.parentId]?.after == e.ref.key) return
        viewModelScope.launch { ask(e, false, null) }
    }

    private var askJob: Job? = null
    private var askAgain = false
    /** A series that was watched as far as it went may have gone on since. Asked when the provider's list has come. */
    private fun asksForMore() {
        askAgain = true
        if (askJob?.isActive == true) return
        askJob = viewModelScope.launch {
            while (askAgain) {
                // The first page comes first, and what somebody watches.
                while (opening != null || playback.isOpen) delay(2_000)
                delay(3_000)
                askAgain = false
                val all = wholeSeries?.series ?: continue
                val over = Following.last(history).filter { it.progress >= Following.END }.mapTo(HashSet()) { it.parentId }
                if (over.isEmpty()) continue
                val changed = withContext(Dispatchers.Default) { HashMap<String, Int>().apply { for (s in all) { val k = s.ref.key; if (k in over) put(k, s.added) } } }
                for (e in Following.toAsk(history, nexts, System.currentTimeMillis()) { changed[it] }) ask(e, true, changed[e.parentId])
            }
        }
    }

    private suspend fun ask(e: WatchEntry, anew: Boolean, changed: Int?) {
        val all = episodesAround(PlayItem(e.ref, e.title, e.subtitle, e.image, e.parentId), anew) ?: return
        // Meanwhile the next one may have begun by itself.
        if (Following.last(history).firstOrNull { it.parentId == e.parentId }?.ref?.key != e.ref.key) return
        val c = changed ?: wholeSeries?.series?.firstOrNull { it.ref.key == e.parentId }?.added ?: 0
        nexts = nexts + (e.parentId to Following.answer(e, all.map { WatchEntry(it.ref, it.title, it.subtitle, it.image, parentId = it.parentId) }, nexts[e.parentId], c, System.currentTimeMillis()))
        persist { repo.saveNexts(nexts) }
    }

    /** Takes it away from "Continue watching". Where it was left is still known. */
    fun setAside(g: GoingOn) {
        val series = if (g.entry.ref.kind == ContentKind.EPISODE) g.entry.parentId else ""
        val key = if (series.isEmpty()) g.entry.ref.key else Following.last(history).firstOrNull { it.parentId == series }?.ref?.key ?: return
        history = history.map { if (it.ref.key == key) it.copy(aside = true) else it }
        saveHistorySoon()
        show("Removed ${called(g.entry).first} from Continue watching")
    }

    fun playEpisode(s: Series, all: List<Season>, ep: Episode) {
        val items = episodes(s, all)
        val idx = items.indexOfFirst { it.ref.key == ep.ref.key }.coerceAtLeast(0)
        openPlayer(items, idx, resumePositionFor(items[idx]))
    }

    fun playEntry(entry: WatchEntry) {
        val lib = (live as? Load.Ready)?.data
        if (entry.ref.kind == ContentKind.LIVE && lib != null) {
            val ch = lib.channels.firstOrNull { it.ref.same(entry.ref) }
            if (ch != null) {
                playChannel(ch, lib.channels.filter { it.group == ch.group && !Names.isHeading(it.name) })
                return
            }
        }
        val item = PlayItem(entry.ref, entry.title, entry.subtitle, entry.image, entry.parentId)
        openPlayer(listOf(item), 0, resumePositionFor(item))
        if (entry.ref.kind == ContentKind.EPISODE) findEpisodes(item)
    }

    fun playFavourite(f: Favourite) {
        when (f.ref.kind) {
            ContentKind.SERIES -> push(Screen.SeriesDetail(Series(f.ref, f.title, f.group, f.image)))
            ContentKind.MOVIE -> push(Screen.MovieDetail(Movie(f.ref, f.title, f.group, f.image)))
            else -> playEntry(WatchEntry(f.ref, f.title, f.group, f.image))
        }
    }

    // Playback.Host

    override fun resolveUrls(item: PlayItem): List<String> {
        val p = playlists.firstOrNull { it.id == item.ref.playlistId }
            ?: throw UserFacingException("The playlist for this item was deleted.")
        return repo.streamUrls(p, item.ref, settings.liveFormat)
    }

    override fun catchupUrls(item: PlayItem, minute: Int): List<String> {
        if (minute <= 0) return resolveUrls(item)
        if (item.ref.directUrl.isBlank()) return resolveUrls(item.copy(ref = item.ref.copy(id = Catchup.later(item.ref.id, minute))))
        val parts = item.ref.id.split('|')
        val start = parts.getOrNull(parts.size - 2)?.toLongOrNull()
        val stop = parts.lastOrNull()?.toLongOrNull()
        val id = parts.dropLast(2).joinToString("|")
        val ch = (live as? Load.Ready)?.data?.channels?.firstOrNull { it.ref.playlistId == item.ref.playlistId && it.ref.id == id }
        if (parts.size < 3 || start == null || stop == null || ch == null) return resolveUrls(item)
        return listOf(Catchup.m3uUrl(ch.ref.directUrl, ch.catchupType, ch.catchupSource, start + minute * 60_000L, stop, System.currentTimeMillis()))
    }

    override fun resumePositionFor(item: PlayItem): Long =
        if (item.isLive) 0L else Library.resumePosition(history.firstOrNull { it.ref.key == item.ref.key })

    override fun onStarted(item: PlayItem) {
        if (item.isLive && seat?.item?.ref?.key != item.ref.key) { before = seat; seat = Seat(item, playback.queue) }
        findVersions(item)
        val existing = history.firstOrNull { it.ref.key == item.ref.key }
        val entry = WatchEntry(
            ref = item.ref, title = item.title, subtitle = item.subtitle, image = item.image,
            positionMs = existing?.positionMs ?: 0L, durationMs = existing?.durationMs ?: 0L,
            updatedAt = System.currentTimeMillis(), parentId = item.parentId
        )
        history = Library.upsertHistory(history, entry)
        saveHistorySoon()
    }

    override fun onProgress(item: PlayItem, positionMs: Long, durationMs: Long, final: Boolean) {
        val idx = history.indexOfFirst { it.ref.key == item.ref.key }
        if (idx < 0) return
        history = history.toMutableList().also {
            it[idx] = it[idx].copy(positionMs = positionMs, durationMs = durationMs, updatedAt = System.currentTimeMillis())
        }
        if (final) follows(history[idx])
        if (final) saveHistorySoon() else if (System.currentTimeMillis() - lastHistorySave > 30_000L) saveHistorySoon()
    }

    /** A few seconds later, so that going through ten channels saves once. */
    private fun saveHistorySoon() {
        if (historyJob?.isActive == true) return
        lastHistorySave = System.currentTimeMillis()
        historyJob = viewModelScope.launch { delay(2_500); persist { repo.saveHistory(history) } }
    }

    /** The app is leaving the screen: what was still waiting to be saved is saved now. */
    fun flush() {
        if (historyJob?.isActive != true) return
        historyJob?.cancel()
        persist { repo.saveHistory(history) }
    }

    companion object {
        const val ALL = "All"
        const val FAVOURITES = "★ Favourites"
        /** Films or series that somebody is in the middle of, and those that came last. */
        const val BEGUN = "★ Begun"
        const val NEWEST = "★ Newest"
        private const val PLAYER_SLOT = "player"
        /** Goes up when a version has something to tell. */
        const val NEWS = "2.8"
        private const val ORDER = "order"
        /** A guide is moved by half a day at most. */
        const val MOST_SHIFT = 12 * 60
        /** Lists and guides younger than this aren't fetched again by themselves. */
        private const val NEW_ENOUGH = 8 * 3600_000L
        private val keeper = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    }
}
