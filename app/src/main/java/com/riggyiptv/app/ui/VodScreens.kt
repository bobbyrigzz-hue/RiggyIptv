package com.riggyiptv.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Episode
import com.riggyiptv.app.core.Library
import com.riggyiptv.app.core.Movie
import com.riggyiptv.app.core.Season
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
private fun underPoster(year: String, name: String, rating: String): String =
    listOf(year.ifBlank { Tidy.film(name).year }, if (rating.isNotBlank()) "★ $rating" else "").filter { it.isNotBlank() }.joinToString("  ")

@Composable
fun MoviesScreen(vm: AppViewModel) {
    WithCatalogue(vm, vm.movies, "movies", "first:MOVIES", { it.movies.isEmpty() }, { vm.ensureMovies(force = true) }) { lib ->
        val search = vm.movieSearch
        val found = search.found
        val visible = found ?: remember(lib, vm.movieGroup) { vm.moviesIn(vm.movieGroup) }
        val shelf = if (found != null) "movies:found" else "movies:${vm.movieGroup}"
        LaunchedEffect(lib) { search.again() }
        Column(Modifier.fillMaxSize()) {
            PageHead(vm, "Movies", Section.MOVIES, visible.size, if (found != null) "found" else "titles", search, "movies:search")
            Spacer(Modifier.height(8.dp))
            Row(Modifier.fillMaxSize()) {
                CategoryColumn(vm, "movies:groups", vm.movieShelves, if (found != null) "" else vm.movieGroup, "movies:group", Modifier.width(categoryWidth()).fillMaxHeight(), "All movies", Icons.Outlined.Movie) { search.look(""); vm.movieGroup = it }
                Spacer(Modifier.width(12.dp))
                if (visible.isEmpty()) NothingFound(search.query, "movies", Modifier.weight(1f))
                else if (LocalRemote.current) {
                    val hand = remember(visible) { posters(visible.size, { visible[it].ref.key }, { visible[it].poster }, { visible[it].name }) { val m = visible[it]; underPoster(m.year, m.name, m.rating) } }
                    PosterField(vm, hand, vm.field(shelf), "movie", "first:MOVIES", Modifier.weight(1f).fillMaxHeight(), { vm.toggleFavourite(visible[it]) }) { vm.push(Screen.MovieDetail(visible[it])) }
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
        val visible = found ?: remember(lib, vm.seriesGroup) { vm.seriesIn(vm.seriesGroup) }
        val shelf = if (found != null) "series:found" else "series:${vm.seriesGroup}"
        LaunchedEffect(lib) { search.again() }
        Column(Modifier.fillMaxSize()) {
            PageHead(vm, "Series", Section.SERIES, visible.size, if (found != null) "found" else "shows", search, "series:search")
            Spacer(Modifier.height(8.dp))
            Row(Modifier.fillMaxSize()) {
                CategoryColumn(vm, "series:groups", vm.seriesShelves, if (found != null) "" else vm.seriesGroup, "series:group", Modifier.width(categoryWidth()).fillMaxHeight(), "All series", Icons.Outlined.VideoLibrary) { search.look(""); vm.seriesGroup = it }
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

// ---------- details ----------

/** The film's own artwork, faint, behind its page. */
@Composable
private fun DetailBackdrop(image: String) {
    if (image.isBlank()) return
    Box(Modifier.fillMaxSize()) {
        coil.compose.AsyncImage(model = image, contentDescription = null, contentScale = androidx.compose.ui.layout.ContentScale.Crop, alpha = 0.22f, modifier = Modifier.fillMaxSize())
        Box(Modifier.fillMaxSize().background(Brush.horizontalGradient(listOf(Riggy.BgDeep, Color.Transparent))))
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Riggy.Bg, Color.Transparent, Riggy.BgDeep))))
    }
}

@Composable
private fun DetailHeader(title: String, meta: String, plot: String, image: String, actions: @Composable () -> Unit) {
    Row(Modifier.fillMaxWidth()) {
        Artwork(image, title, Modifier.width(168.dp).aspectRatio(2f / 3f).clip(RoundedCornerShape(16.dp)))
        Spacer(Modifier.width(22.dp))
        Column(Modifier.weight(1f)) {
            Text(Tidy.film(title).title, color = Color.White, fontSize = 31.sp, lineHeight = 36.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            if (meta.isNotBlank()) {
                Spacer(Modifier.height(4.dp))
                Text(meta, color = Riggy.Muted, fontSize = 14.sp)
            }
            Spacer(Modifier.height(10.dp))
            Text(plot.ifBlank { "No description from your provider." }, color = Riggy.Muted, fontSize = 15.sp, maxLines = 5, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(14.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { actions() }
        }
    }
}

@Composable
fun MovieDetailScreen(vm: AppViewModel, movie: Movie) {
    LaunchedEffect(movie.ref.key) { vm.ensureMovieInfo(movie) }
    val m = vm.movieInfo[movie.ref.key] ?: movie
    val entry = vm.history.firstOrNull { it.ref.key == m.ref.key }
    val resume = Library.resumePosition(entry)
    val screenKey = Screen.MovieDetail(movie).key
    val fav = vm.isFavourite(m.ref)
    DetailBackdrop(m.poster)
    Column(Modifier.fillMaxSize().padding(top = 26.dp)) {
        DetailHeader(
            m.name,
            listOf(m.year.ifBlank { Tidy.film(m.name).year }, if (m.rating.isNotBlank()) "★ ${m.rating}" else "", Tidy.group(m.group).title).filter { it.isNotBlank() }.joinToString("     "),
            m.plot, m.poster
        ) {
            TvButton(
                if (resume > 0) "Resume from ${formatDuration(resume)}" else "Play",
                { vm.playMovie(m) }, icon = Icons.Filled.PlayArrow, focusKey = "first:$screenKey", style = ButtonStyle.Primary
            )
            if (resume > 0) {
                TvButton("Play from start", {
                    vm.onProgress(com.riggyiptv.app.player.PlayItem(m.ref, m.name), 0L, entry?.durationMs ?: 0L, final = true)
                    vm.playMovie(m)
                }, focusKey = "movie:restart")
            }
            TvButton(
                if (fav) "Remove favourite" else "Add to favourites", { vm.toggleFavourite(m) },
                icon = if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder, focusKey = "movie:fav"
            )
        }
        if (entry != null && entry.durationMs > 0) {
            Spacer(Modifier.height(14.dp))
            ProgressLine(entry.progress, Modifier.width(320.dp))
        }
    }
}

@Composable
fun SeriesDetailScreen(vm: AppViewModel, series: Series) {
    LaunchedEffect(series.ref.key) { vm.ensureSeasons(series) }
    val screenKey = Screen.SeriesDetail(series).key
    val load = vm.seasons[series.ref.key] ?: Load.Loading
    val fav = vm.isFavourite(series.ref)
    val seasons = (load as? Load.Ready)?.data.orEmpty()
    val nextUp = remember(seasons, vm.history) { nextEpisode(vm, series, seasons) }

    DetailBackdrop(series.poster)
    Column(Modifier.fillMaxSize().padding(top = 6.dp)) {
        DetailHeader(
            series.name,
            listOf(series.year.ifBlank { Tidy.film(series.name).year }, if (series.rating.isNotBlank()) "★ ${series.rating}" else "", Tidy.group(series.group).title,
                if (seasons.isNotEmpty()) "${seasons.size} season" + (if (seasons.size == 1) "" else "s") else "")
                .filter { it.isNotBlank() }.joinToString("     "),
            vm.seriesPlots[series.ref.key] ?: if (load is Load.Loading) " " else series.plot, series.poster
        ) {
            TvButton(
                when {
                    load is Load.Loading -> "Loading episodes…"
                    nextUp == null -> "Play"
                    else -> "${if (vm.history.any { it.parentId == series.ref.key }) "Continue" else "Play"} S${nextUp.season} E${nextUp.number}"
                },
                {
                    if (nextUp != null) vm.playEpisode(series, seasons, nextUp)
                    else if (load is Load.Failed) vm.ensureSeasons(series, force = true)
                },
                icon = Icons.Filled.PlayArrow, focusKey = "first:$screenKey", style = ButtonStyle.Primary
            )
            TvButton(
                if (fav) "Remove favourite" else "Add to favourites", { vm.toggleFavourite(series) },
                icon = if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder, focusKey = "series:fav"
            )
        }
        Spacer(Modifier.height(12.dp))
        when (load) {
            is Load.Loading, Load.Idle -> LoadingState("Loading seasons and episodes…")
            is Load.Failed -> MessageState("Couldn't load episodes", load.message, isError = true) {
                TvButton("Try again", { vm.ensureSeasons(series, force = true) }, icon = Icons.Filled.Refresh, focusKey = "series:retry")
            }
            is Load.Ready -> EpisodeBrowser(vm, series, load.data, nextUp?.season)
        }
    }
}

private fun nextEpisode(vm: AppViewModel, series: Series, seasons: List<Season>): Episode? {
    val all = seasons.flatMap { it.episodes }
    if (all.isEmpty()) return null
    val last = vm.history.firstOrNull { it.parentId == series.ref.key } ?: return all.first()
    val idx = all.indexOfFirst { it.ref.key == last.ref.key }
    if (idx < 0) return all.first()
    val finished = last.durationMs > 0 && last.positionMs > last.durationMs * 95 / 100
    return if (finished) all.getOrNull(idx + 1) ?: all[idx] else all[idx]
}

@Composable
private fun EpisodeBrowser(vm: AppViewModel, series: Series, seasons: List<Season>, next: Int?) {
    // It opens at the season that is being watched.
    val selectedNumber = vm.selectedSeason[series.ref.key] ?: next ?: seasons.first().number
    val season = seasons.firstOrNull { it.number == selectedNumber } ?: seasons.first()
    Column(Modifier.fillMaxSize()) {
        LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp), contentPadding = PaddingValues(4.dp)) {
            items(seasons, key = { "s:${it.number}" }) { s ->
                GroupPill(s.name, s.number == season.number, { vm.selectedSeason[series.ref.key] = s.number }, focusKey = "season:${series.ref.key}:${s.number}")
            }
        }
        Spacer(Modifier.height(6.dp))
        LazyColumn(
            state = vm.listState("episodes:${series.ref.key}:${season.number}"),
            verticalArrangement = Arrangement.spacedBy(6.dp),
            contentPadding = PaddingValues(start = 4.dp, end = 8.dp, top = 4.dp, bottom = 24.dp)
        ) {
            items(season.episodes, key = { it.ref.key }) { ep ->
                val entry = vm.history.firstOrNull { it.ref.key == ep.ref.key }
                TvSurface(
                    onClick = { vm.playEpisode(series, seasons, ep) },
                    focusKey = "ep:${ep.ref.key}",
                    modifier = Modifier.fillMaxWidth().height(74.dp),
                    scaleOnFocus = 1.02f
                ) { _ ->
                    Row(Modifier.fillMaxSize().padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.width(96.dp).height(54.dp).clip(RoundedCornerShape(6.dp))) {
                            Artwork(ep.image.ifBlank { series.poster }, ep.title, Modifier.fillMaxSize())
                            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color(0x99000000)))))
                            Text("E${ep.number}", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold, modifier = Modifier.align(Alignment.BottomStart).padding(5.dp))
                        }
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(ep.title, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            val meta = listOfNotNull(
                                if (ep.durationSecs > 0) "${ep.durationSecs / 60} min" else null,
                                ep.plot.takeIf { it.isNotBlank() }
                            ).joinToString("  ·  ")
                            if (meta.isNotBlank()) Text(meta, color = Riggy.Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            if (entry != null && entry.durationMs > 0) {
                                Spacer(Modifier.height(4.dp))
                                ProgressLine(entry.progress, Modifier.width(200.dp), height = 3.dp)
                            }
                        }
                    }
                }
            }
        }
    }
}
