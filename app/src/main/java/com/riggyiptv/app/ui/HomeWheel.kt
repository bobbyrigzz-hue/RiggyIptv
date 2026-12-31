@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.LiveTv
import androidx.compose.material.icons.filled.Movie
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.FileDownload
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.LibraryAdd
import androidx.compose.material.icons.outlined.List
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.NotificationsNone
import androidx.compose.material.icons.outlined.PlayCircle
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Replay
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material.icons.outlined.WbSunny
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.graphics.vector.ImageVector
import com.riggyiptv.app.core.CategoryTree
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.GoingOn
import com.riggyiptv.app.core.Lands
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.Tidy
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.flow.first
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.min

// What the home lists above each section's picture, and how the list turns. How it looks is in BoxHome.kt.

/** A list's categories and how many things each of them holds. Sorted out once, in the background. */
class Shelves(
    val groups: List<String>, val counts: Map<String, Int>, val total: Int,
    /** The list this was made of, and what is in every category of it. */
    private val from: Any? = null, private val lists: Map<String, List<Any>> = emptyMap(),
    /** What came last, and the first ones that there are; both without what isn't for everyone (see [com.riggyiptv.app.core.Fresh]). */
    private val newest: List<Any> = emptyList(), private val first: List<Any> = emptyList()
) {
    val hasNew: Boolean get() = newest.isNotEmpty()
    /** Twenty for a row on the home. */
    val some: List<Any> = newest.ifEmpty { first }.take(20)
    @Suppress("UNCHECKED_CAST")
    fun <T> newest(lib: Any?): List<T> = if (lib != null && lib === from) newest as List<T> else emptyList()

    /** What's in a category, if this was made of [lib]. */
    @Suppress("UNCHECKED_CAST")
    fun <T> of(lib: Any?, group: String): List<T>? = if (lib != null && lib === from) lists[group].orEmpty() as List<T> else null

    val tree = CategoryTree(groups)
}

/** One line of the list above a section's picture. */
class HomeRow(
    val key: String,
    val title: String,
    val count: Int? = null,
    /** A second, smaller line: "Last watched". */
    val under: String = "",
    /** Whose flag it has. */
    val place: String? = null,
    val icon: ImageVector? = null,
    val red: Boolean = false,
    /** A category under its open country. */
    val inside: Boolean = false,
    /** A country, open or not. */
    val opens: Boolean? = null,
    /** Only something to read. */
    val quiet: Boolean = false,
    val go: () -> Unit = {}
)

/** The sections along the bottom of the home, round and round. */
class HomeState {
    /** Goes on counting: eight is the first section again. */
    var spot by mutableIntStateOf(0); private set
    val slide = Glide(0f, 15f)
    private val wheels = HashMap<Section, Wheel>()
    val section: Section get() = boxSection(spot)
    fun wheel(s: Section): Wheel = wheels.getOrPut(s) { Wheel() }

    fun move(by: Int) { spot += by; slide.to(spot.toFloat()) }
    /** Another playlist or layout: back to the beginning. The page may be showing, so it keeps the same wheels. */
    fun reset() { spot = 0; slide.jump(0f); wheels.values.forEach { it.reset() } }
}

/** One section's list. The line in the middle is the chosen one. */
class Wheel {
    var rows by mutableStateOf<List<HomeRow>>(emptyList()); private set
    /** In long lists this goes on counting, so the last line is followed by the first. */
    var at by mutableIntStateOf(0); private set
    /** The country whose categories are showing. */
    var open by mutableStateOf<String?>(null)
    val turn = Glide(0f, 24f)
    /** How far lines that weren't there a moment ago have come up. */
    val reveal = Glide(1f, 13f)
    private var chosen: String? = null

    val round: Boolean get() = rows.size > 8
    fun row(i: Int): HomeRow? = if (round) rows[Math.floorMod(i, rows.size)] else rows.getOrNull(i)
    val current: HomeRow? get() = row(at)

    /** A new list; the chosen line stays in the middle, wherever it is now. */
    fun show(new: List<HomeRow>) {
        if (new === rows) return
        fun find(key: String?) = new.indexOfFirst { it.key == key }.takeIf { it >= 0 }
        // Where the chosen one is gone, a list without "everything" goes on with its neighbour.
        val i = find(chosen) ?: find(HOME_ALL) ?: if (rows.isEmpty()) 0 else Math.floorMod(at, rows.size).coerceIn(0, new.lastIndex.coerceAtLeast(0))
        val by = i - at
        if (rows.isNotEmpty() && rows.size != new.size) { reveal.jump(0f); reveal.to(1f) }
        rows = new
        at = i
        turn.shift(by.toFloat())
        if (chosen != null && new.none { it.key == chosen }) chosen = null
    }

    fun reset() {
        open = null
        chosen = null
        at = rows.indexOfFirst { it.key == HOME_ALL }.coerceAtLeast(0)
        turn.jump(at.toFloat())
    }

    /** Puts a line in the middle without turning there. */
    fun choose(key: String) {
        chosen = key
        val i = rows.indexOfFirst { it.key == key }
        if (i >= 0) { at = i; turn.jump(i.toFloat()) }
    }

    /** Back, on a category: closes its country and stays on that. */
    fun fold(): Boolean {
        val here = current ?: return false
        if (!here.inside || open == null) return false
        chosen = "c:$open"
        open = null
        return true
    }

    fun step(by: Int) {
        if (rows.isEmpty()) return
        at = if (round) at + by else (at + by).coerceIn(0, rows.lastIndex)
        chosen = current?.key
        turn.to(at.toFloat())
    }
}

/**
 * A value that glides to where it is sent, and can be sent on before it gets there without a jolt: a spring
 * that never swings past. It is only read while drawing, so nothing is laid out again while it moves.
 */
class Glide(start: Float, private val pull: Float) {
    var value by mutableFloatStateOf(start); private set
    private var target by mutableFloatStateOf(start)
    private var speed = 0f

    /** It has arrived. */
    val still: Boolean get() = value == target

    fun to(t: Float) { target = t }
    fun jump(t: Float) { target = t; value = t; speed = 0f }
    fun shift(by: Float) { if (by != 0f) { target += by; value += by } }

    suspend fun run() {
        while (true) {
            snapshotFlow { target != value }.first { it }
            // Animations are off in the device's settings.
            if (currentCoroutineContext()[MotionDurationScale]?.scaleFactor == 0f) { jump(target); continue }
            var last = 0L
            while (value != target) withFrameNanos { t ->
                // By the clock, however few pictures the TV manages: it's there in the same time.
                move(if (last == 0L) 1f / 60 else min((t - last) / 1e9f, 0.1f))
                last = t
            }
        }
    }

    private fun move(dt: Float) {
        val y = value - target
        val c = speed + pull * y
        val e = exp(-pull * dt)
        val to = (y + c * dt) * e
        speed = (speed - pull * c * dt) * e
        if (abs(to) < 0.0012f && abs(speed) < 0.03f) { value = target; speed = 0f } else value = target + to
    }
}

// ---------- what each section lists ----------

const val HOME_ALL = "all"

fun homeRows(vm: AppViewModel, s: Section, wheel: Wheel): List<HomeRow> = when (s) {
    Section.LIVE -> liveRows(vm, wheel)
    Section.MOVIES -> shelfRows(vm, s, wheel, vm.movies, vm.movieShelves, "All movies", "Loading movies…", ContentKind.MOVIE) { vm.ensureMovies(force = true) }
    Section.SERIES -> shelfRows(vm, s, wheel, vm.series, vm.seriesShelves, "All series", "Loading series…", ContentKind.EPISODE) { vm.ensureSeries(force = true) }
    Section.GUIDE -> channelRows(vm, wheel, { vm.liveShelves }, "All channels", Icons.Outlined.DateRange, then = { evening(vm) }) { vm.openShelf(Section.GUIDE, it) }
    Section.CATCHUP -> channelRows(vm, wheel, { vm.catchupShelves }, "All channels", Icons.Outlined.Replay) { vm.openShelf(Section.CATCHUP, it) }
    Section.FAVOURITES -> favouriteRows(vm)
    Section.SEARCH -> searchRows(vm)
    else -> settingsRows(vm)
}

private fun addPlaylist(vm: AppViewModel) = listOf(HomeRow("add", "Add a playlist", icon = Icons.Outlined.Add) { vm.push(Screen.EditPlaylist(null)) })

private fun failed(vm: AppViewModel, what: String, retry: () -> Unit) = listOf(
    HomeRow("again", "Try again", under = "Couldn't load your $what", icon = Icons.Outlined.Refresh, go = retry),
    HomeRow("edit", "Edit the playlist", icon = Icons.Outlined.Edit) { vm.activePlaylist?.let { vm.push(Screen.EditPlaylist(it.id)) } }
)

/** The categories, or the countries they belong to when there are many. */
private fun categories(shelves: Shelves?, wheel: Wheel, go: (String) -> Unit): List<HomeRow> {
    val sh = shelves ?: return emptyList()
    fun row(g: String, inside: Boolean, title: String): HomeRow {
        val p = Tidy.group(g)
        return HomeRow("g:$g", title, sh.counts[g], place = Names.pin(p), icon = signFor(p), inside = inside) { go(g) }
    }
    if (sh.tree.flat) return sh.groups.map { row(it, false, sh.tree.title(it)) }
    return sh.tree.branches.flatMap { b ->
        b.only?.let { g -> return@flatMap listOf(row(g, false, b.title)) }
        val open = wheel.open == b.place
        listOf(HomeRow("c:${b.place}", b.title, b.groups.sumOf { sh.counts[it] ?: 0 }, place = b.place, icon = premium(b.place), opens = open) { wheel.open = if (open) null else b.place }) +
            if (open) b.groups.map { row(it, true, sh.tree.title(it, b)) } else emptyList()
    }
}

/** Whose channels and films are shown. It's asked above the categories of a huge playlist, and stands below them once it was answered. */
fun landsRows(vm: AppViewModel, slim: Boolean = false): List<HomeRow> = when {
    vm.asksForLands -> listOf(HomeRow(LANDS, "Choose your countries", under = "From ${vm.landsThere} countries", icon = Icons.Outlined.Public) { vm.push(Screen.LandsChoice) })
    vm.lands != null -> listOf(HomeRow(LANDS, "Countries", if (slim) vm.lands.orEmpty().count { it != Lands.REST } else null, if (slim) "" else Lands.words(vm.lands.orEmpty()), icon = Icons.Outlined.Public) { vm.push(Screen.LandsChoice) })
    else -> emptyList()
}
const val LANDS = "lands"

private fun liveRows(vm: AppViewModel, wheel: Wheel): List<HomeRow> {
    val rows = ArrayList<HomeRow>()
    val on = vm.playback.current?.takeIf { vm.playback.isOpen }
    if (on != null) rows += HomeRow("on", if (on.isLive) Tidy.channel(on.title).title else on.title, under = "Playing now", icon = Icons.Filled.PlayArrow, red = true) { vm.expandPlayer() }
    else vm.history.firstOrNull { it.ref.kind == ContentKind.LIVE }?.let { e ->
        rows += HomeRow("on", Tidy.channel(e.title).title, under = "Last watched", icon = Icons.Filled.PlayArrow, red = true) { vm.playEntry(e) }
    }
    val list = channelRows(vm, wheel, { vm.liveShelves }, "All channels", Icons.Outlined.Tv, first = {
        listOf(HomeRow("fav", "Favourites", vm.favouriteChannels, icon = Icons.Filled.Favorite, red = true) { vm.openShelf(Section.LIVE, AppViewModel.FAVOURITES) })
    }) { vm.openShelf(Section.LIVE, it) }
    return rows + list
}

/** What's on tonight: OK sets a reminder, or takes it away again. */
private fun evening(vm: AppViewModel): List<HomeRow> = vm.tonight.take(6).map { e ->
    val set = vm.isReminded(e.channel, e.programme)
    HomeRow("t:${e.key}", "${formatClock(e.programme.start, vm.settings.use24h)}  ${e.programme.title}", under = Tidy.channel(e.channel.name).title + if (set) ", reminder set" else "", icon = if (set) Icons.Filled.NotificationsActive else Icons.Outlined.NotificationsNone, red = set) { vm.remind(e.channel, e.programme) }
}

private fun channelRows(vm: AppViewModel, wheel: Wheel, shelves: () -> Shelves?, all: String, icon: ImageVector, first: () -> List<HomeRow> = { emptyList() }, then: () -> List<HomeRow> = { emptyList() }, go: (String) -> Unit): List<HomeRow> {
    if (vm.activePlaylist == null) return addPlaylist(vm)
    return when (vm.live) {
        is Load.Failed -> failed(vm, "channels") { vm.retryLive() }
        is Load.Ready -> {
            val sh = shelves()
            first() + HomeRow(HOME_ALL, all, sh?.total, icon = icon) { go(AppViewModel.ALL) } + then() + (if (vm.asksForLands) landsRows(vm) else emptyList()) + categories(sh, wheel, go) + (if (vm.asksForLands) emptyList() else landsRows(vm))
        }
        else -> listOf(HomeRow("wait", "Loading channels…", quiet = true))
    }
}

private fun shelfRows(vm: AppViewModel, s: Section, wheel: Wheel, load: Load<*>, shelves: Shelves?, all: String, waiting: String, kind: ContentKind, retry: () -> Unit): List<HomeRow> {
    if (vm.activePlaylist == null) return addPlaylist(vm)
    val icon = if (s == Section.MOVIES) Icons.Outlined.Movie else Icons.Outlined.VideoLibrary
    return when (load) {
        is Load.Failed -> failed(vm, s.label.lowercase(), retry)
        is Load.Ready -> {
            val begun = vm.goingOn.firstOrNull { it.entry.ref.kind == kind }
            val rows = ArrayList<HomeRow>()
            if (begun != null) rows += HomeRow("on", called(begun.entry).first, under = if (begun.why == GoingOn.Why.BEGUN) "Continue watching" else begun.short(), icon = Icons.Filled.PlayArrow, red = true) { vm.playEntry(begun.entry) }
            rows += HomeRow("find", "Search ${s.label.lowercase()}", icon = Icons.Outlined.Search) { vm.findOn(s) }
            rows += HomeRow(HOME_ALL, all, shelves?.total, icon = icon) { vm.openShelf(s, AppViewModel.ALL) }
            if (shelves?.hasNew == true) rows += HomeRow("new", newName(s), icon = NewSign) { vm.openShelf(s, AppViewModel.NEWEST) }
            rows + categories(shelves, wheel) { vm.openShelf(s, it) }
        }
        else -> listOf(HomeRow("wait", waiting, quiet = true))
    }
}

/** A series is new again with every episode that's added to it. */
fun newName(s: Section): String = if (s == Section.MOVIES) "Recently added" else "Recently updated"
val NewSign: ImageVector get() = Icons.Outlined.LibraryAdd

/** The lines above the provider's own categories: what was begun, and what has just come. */
fun ownShelves(vm: AppViewModel, s: Section): List<HomeRow> {
    val sh = if (s == Section.MOVIES) vm.movieShelves else vm.seriesShelves
    val begun = if (s == Section.MOVIES) vm.begunMovies.size else vm.begunSeries.size
    return listOfNotNull(
        if (begun > 0) HomeRow(AppViewModel.BEGUN, "Continue watching", begun, icon = Icons.Outlined.PlayCircle) else null,
        if (sh?.hasNew == true) HomeRow(AppViewModel.NEWEST, newName(s), icon = NewSign) else null
    )
}

private fun favouriteRows(vm: AppViewModel): List<HomeRow> {
    if (vm.favourites.isEmpty()) return listOf(HomeRow("none", "Nothing saved yet", icon = Icons.Filled.Favorite, red = true) { vm.go(Section.FAVOURITES, focusContent = true) })
    return vm.favourites.map { f ->
        val (icon, word) = when (f.ref.kind) {
            ContentKind.MOVIE -> Icons.Filled.Movie to "Movie"
            ContentKind.SERIES, ContentKind.EPISODE -> Icons.Filled.VideoLibrary to "Series"
            else -> Icons.Filled.LiveTv to "Channel"
        }
        val name = if (f.ref.kind == ContentKind.LIVE) Tidy.channel(f.title).title else Tidy.film(f.title).title
        HomeRow("f:${f.ref.key}", name, under = word, icon = icon) { vm.playFavourite(f) }
    } + HomeRow("allf", "All favourites", vm.favourites.size, icon = Icons.Filled.Favorite, red = true) { vm.go(Section.FAVOURITES, focusContent = true) }
}

private fun searchRows(vm: AppViewModel): List<HomeRow> =
    listOf(HomeRow("search", "Search by name", icon = Icons.Outlined.Search) { vm.updateSearch(""); vm.go(Section.SEARCH, focusContent = true) }) +
        vm.recentSearches.map { q -> HomeRow("q:$q", q, icon = Icons.Outlined.History) { vm.updateSearch(q); vm.go(Section.SEARCH, focusContent = true) } }

private fun settingsRows(vm: AppViewModel): List<HomeRow> = listOfNotNull(
    vm.newer?.let { v ->
        HomeRow("newer", "Update to ${v.name}", icon = Icons.Outlined.FileDownload, red = true) {
            vm.go(Section.SETTINGS, focusContent = true); vm.settingsPart = NEWER; vm.focus.request("settings:newer")
            if (vm.coming !is AppViewModel.Coming.Part) vm.update()
        }
    },
    HomeRow("playlists", "Playlists", under = vm.activePlaylist?.name ?: "Add your first one", icon = Icons.Outlined.List) { vm.openFromHome(Section.PLAYLISTS) },
    vm.activePlaylist?.let { p -> HomeRow("refresh", "Update content", icon = Icons.Outlined.Refresh) { vm.updateContent(p) } },
    HomeRow("recent", "Recently watched", icon = Icons.Outlined.History) { vm.openFromHome(Section.RECENT) },
    HomeRow("weather", "Weather", under = if (vm.settings.weather) vm.town?.name ?: "Choose your town" else "Off", icon = Icons.Outlined.WbSunny) { vm.push(Screen.TownChoice) },
    HomeRow("vpn", "VPN", icon = Icons.Outlined.Shield) { vm.openFromHome(Section.VPN) },
    HomeRow("settings", "All settings", icon = Icons.Outlined.Settings) { vm.go(Section.SETTINGS, focusContent = true) }
)
