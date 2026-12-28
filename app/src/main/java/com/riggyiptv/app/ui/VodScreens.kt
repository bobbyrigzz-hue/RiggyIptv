package com.riggyiptv.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Movie
import com.riggyiptv.app.core.Series
import com.riggyiptv.app.core.Tidy

/** Loading / error / empty handling shared by the Movies and Series sections. */
@Composable
private fun <T> WithCatalogue(
    vm: AppViewModel,
    load: Load<T>,
    noun: String,
    firstKey: String,
    isEmpty: (T) -> Boolean,
    retry: () -> Unit,
    content: @Composable (T) -> Unit
) {
    val p = vm.activePlaylist
    val section = if (noun == "movies") Section.MOVIES else Section.SERIES
    if (p == null) {
        MessageState("No playlist yet", "Add a playlist from your provider to see $noun here.", icon = sectionIcon(section)) {
            TvButton("Add playlist", { vm.push(Screen.EditPlaylist(null)) }, focusKey = firstKey, style = ButtonStyle.Primary)
        }
        return
    }
    when (load) {
        is Load.Loading, Load.Idle -> LoadingState("Loading $noun from ${p.name}. Large catalogues can take a little while…")
        is Load.Failed -> MessageState("Couldn't load $noun", load.message, isError = true) {
            TvButton("Try again", retry, icon = Icons.Filled.Refresh, focusKey = firstKey, style = ButtonStyle.Primary)
        }
        is Load.Ready -> if (isEmpty(load.data) && (if (section == Section.MOVIES) vm.wholeMovies?.movies else vm.wholeSeries?.series)?.isNotEmpty() == true) AllHidden(vm, noun, firstKey)
        else if (isEmpty(load.data)) {
            MessageState(
                "No $noun",
                "${p.name} doesn't include any $noun. Xtream Codes playlists usually include movies and series; plain M3U playlists often only have live channels.",
                icon = sectionIcon(section)
            ) { TvButton("Refresh", retry, focusKey = firstKey) }
        } else {
            content(load.data)
        }
    }
}

@Composable
fun categoryWidth() = if (LocalConfiguration.current.screenWidthDp > 700) 246.dp else 168.dp

@Composable
fun PosterCard(title: String, subtitle: String, image: String, focusKey: String, favourite: Boolean, modifier: Modifier = Modifier.fillMaxWidth(), onClick: () -> Unit) {
    TvSurface(onClick = onClick, focusKey = focusKey, modifier = modifier, shape = RoundedCornerShape(10.dp), scaleOnFocus = 1.06f) { focused ->
        Column {
            Box(Modifier.fillMaxWidth().aspectRatio(2f / 3f)) {
                Artwork(image, title, Modifier.fillMaxSize())
                if (favourite) {
                    androidx.compose.material3.Icon(
                        Icons.Filled.Favorite, "Favourite", tint = Riggy.AccentBright,
                        modifier = Modifier.align(Alignment.TopEnd).padding(6.dp).size(18.dp)
                    )
                }
            }
            Column(Modifier.background(if (focused) Riggy.Panel2 else Riggy.Panel).padding(horizontal = 8.dp, vertical = 6.dp)) {
                Text(Tidy.film(title).title, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, lineHeight = 17.sp, minLines = 2, maxLines = 2, overflow = TextOverflow.Ellipsis)
                if (subtitle.isNotBlank()) Text(subtitle, color = Riggy.Dim, fontSize = 13.sp, maxLines = 1)
            }
        }
    }
}

/** The page's name, how many there are, and the box to look for one of them. Back leaves the search before it leaves the page. */
@Composable
private fun PageHead(vm: AppViewModel, title: String, section: Section, count: Int, what: String, search: AppViewModel.PageSearch<*>, key: String) {
    BackHandler(enabled = search.query.isNotBlank()) { search.look(""); vm.focus.request("first:${section.name}") }
    Row(verticalAlignment = Alignment.CenterVertically) {
        ScreenTitle(title, section)
        Spacer(Modifier.width(12.dp))
        Text(counted(count, what.removeSuffix("s"), what), color = Riggy.Dim, fontSize = 14.sp, maxLines = 1)
        Spacer(Modifier.width(16.dp))
        Box(Modifier.weight(1f).padding(end = 12.dp), contentAlignment = Alignment.CenterEnd) {
            SearchBar(search.query, search::look, "Search ${title.lowercase()}", key, Modifier.widthIn(max = 330.dp).fillMaxWidth(), vm.typing == key, { vm.typing = null }) { if (search.found?.isEmpty() == false) vm.focus.request("first:${section.name}") else vm.focus.request(key) }
        }
    }
}

@Composable
private fun NothingFound(query: String, what: String, modifier: Modifier) {
    MessageState(if (query.isBlank()) "Nothing here yet" else "Nothing found", if (query.isBlank()) "This category has no $what." else "No $what with \"$query\" in the name. Fewer letters find more.", modifier, icon = Icons.Outlined.Search)
}

/** "2024  ★ 7.2" */
internal fun underPoster(year: String, name: String, rating: String): String =
    listOf(year.ifBlank { Tidy.film(name).year }, if (rating.isNotBlank()) "★ $rating" else "").filter { it.isNotBlank() }.joinToString("  ")

@Composable
fun MoviesScreen(vm: AppViewModel) {
    WithCatalogue(vm, vm.movies, "movies", "first:MOVIES", { it.movies.isEmpty() }, { vm.ensureMovies(force = true) }) { lib ->
        val search = vm.movieSearch
        val found = search.found
        val visible = found ?: remember(lib, vm.movieGroup, when (vm.movieGroup) { AppViewModel.BEGUN -> vm.begunMovies; AppViewModel.NEWEST -> vm.movieShelves; else -> null }) { vm.moviesIn(vm.movieGroup) }
        val own = remember(vm.movieShelves, vm.begunMovies) { ownShelves(vm, Section.MOVIES) }
        val begun = vm.begun
        val shelf = if (found != null) "movies:found" else "movies:${vm.movieGroup}"
        LaunchedEffect(lib) { search.again() }
        Column(Modifier.fillMaxSize()) {
            PageHead(vm, "Movies", Section.MOVIES, visible.size, if (found != null) "found" else "titles", search, "movies:search")
            Spacer(Modifier.height(8.dp))
            Row(Modifier.fillMaxSize()) {
                CategoryColumn(vm, "movies:groups", vm.movieShelves, if (found != null) "" else vm.movieGroup, "movies:group", Modifier.width(categoryWidth()).fillMaxHeight(), "All movies", Icons.Outlined.Movie, own = own) { search.look(""); vm.movieGroup = it }
                Spacer(Modifier.width(12.dp))
                if (visible.isEmpty()) NothingFound(search.query, "movies", Modifier.weight(1f))
                else if (LocalRemote.current) {
                    val hand = remember(visible) { posters(visible.size, { visible[it].ref.key }, { visible[it].poster }, { visible[it].name }) { val m = visible[it]; underPoster(m.year, m.name, m.rating) } }
                    PosterField(vm, hand, vm.field(shelf), "movie", "first:MOVIES", Modifier.weight(1f).fillMaxHeight(), { vm.toggleFavourite(visible[it]) }, { begun[visible[it].ref.id] ?: 0f }) { vm.push(Screen.MovieDetail(visible[it])) }
                } else LazyVerticalGrid(
                    columns = GridCells.Adaptive(108.dp),
                    state = vm.gridState(shelf),
                    modifier = Modifier.weight(1f),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                    contentPadding = GridPadding
                ) {
                    items(visible, key = { it.ref.key }) { m ->
                        PosterCard(
                            m.name, underPoster(m.year, m.name, m.rating),
                            m.poster, if (m === visible.first()) "first:MOVIES" else "movie:${m.ref.key}", vm.isFavourite(m.ref)
                        ) { vm.push(Screen.MovieDetail(m)) }
                    }
                }
            }
        }
    }
}

@Composable
fun SeriesScreen(vm: AppViewModel) {
    WithCatalogue(vm, vm.series, "series", "first:SERIES", { it.series.isEmpty() }, { vm.ensureSeries(force = true) }) { lib ->
        val search = vm.seriesSearch
        val found = search.found
        val visible = found ?: remember(lib, vm.seriesGroup, when (vm.seriesGroup) { AppViewModel.BEGUN -> vm.begunSeries; AppViewModel.NEWEST -> vm.seriesShelves; else -> null }) { vm.seriesIn(vm.seriesGroup) }
        val own = remember(vm.seriesShelves, vm.begunSeries) { ownShelves(vm, Section.SERIES) }
        val shelf = if (found != null) "series:found" else "series:${vm.seriesGroup}"
        LaunchedEffect(lib) { search.again() }
        Column(Modifier.fillMaxSize()) {
            PageHead(vm, "Series", Section.SERIES, visible.size, if (found != null) "found" else "shows", search, "series:search")
            Spacer(Modifier.height(8.dp))
            Row(Modifier.fillMaxSize()) {
                CategoryColumn(vm, "series:groups", vm.seriesShelves, if (found != null) "" else vm.seriesGroup, "series:group", Modifier.width(categoryWidth()).fillMaxHeight(), "All series", Icons.Outlined.VideoLibrary, own = own) { search.look(""); vm.seriesGroup = it }
                Spacer(Modifier.width(12.dp))
                if (visible.isEmpty()) NothingFound(search.query, "series", Modifier.weight(1f))
                else if (LocalRemote.current) {
                    val hand = remember(visible) { posters(visible.size, { visible[it].ref.key }, { visible[it].poster }, { visible[it].name }) { val s = visible[it]; underPoster(s.year, s.name, s.rating) } }
                    PosterField(vm, hand, vm.field(shelf), "show", "first:SERIES", Modifier.weight(1f).fillMaxHeight(), { vm.toggleFavourite(visible[it]) }) { vm.push(Screen.SeriesDetail(visible[it])) }
                } else LazyVerticalGrid(
                    columns = GridCells.Adaptive(108.dp),
                    state = vm.gridState(shelf),
                    modifier = Modifier.weight(1f),
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                    contentPadding = GridPadding
                ) {
                    items(visible, key = { it.ref.key }) { s ->
                        PosterCard(
                            s.name, underPoster(s.year, s.name, s.rating),
                            s.poster, if (s === visible.first()) "first:SERIES" else "show:${s.ref.key}", vm.isFavourite(s.ref)
                        ) { vm.push(Screen.SeriesDetail(s)) }
                    }
                }
            }
        }
    }
}
