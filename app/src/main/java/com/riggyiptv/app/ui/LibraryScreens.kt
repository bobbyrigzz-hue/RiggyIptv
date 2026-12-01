package com.riggyiptv.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.Favourite

@Composable
fun FavouritesScreen(vm: AppViewModel) {
    val favs = vm.favourites
    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Favourites", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.width(12.dp))
            Text("Press OK to watch. Press the Menu (≡) button on your remote to remove one.", color = Riggy.Dim, fontSize = 12.sp)
        }
        Spacer(Modifier.height(10.dp))
        if (favs.isEmpty()) {
            MessageState(
                "No favourites yet",
                "Add channels with the heart next to them in Live TV, or use \"Add to favourites\" on a movie or series."
            ) { TvButton("Go to Live TV", { vm.go(Section.LIVE, focusContent = true) }, focusKey = "first:FAVOURITES", style = ButtonStyle.Primary) }
            return@Column
        }
        LazyVerticalGrid(
            columns = GridCells.Adaptive(150.dp),
            state = vm.gridState("favourites"),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            contentPadding = GridPadding
        ) {
            items(favs, key = { it.ref.key }) { f ->
                FavouriteCard(vm, f, favKey(favs, f)) {
                    val i = favs.indexOf(f)
                    val neighbour = favs.getOrNull(i + 1) ?: favs.getOrNull(i - 1)
                    vm.toggleFavourite(f.ref, f.title, f.image, f.group)
                    vm.focus.request(if (neighbour != null) favKey(favs - f, neighbour) else "first:FAVOURITES")
                }
            }
        }
    }
}

private fun favKey(list: List<Favourite>, f: Favourite) = if (f.ref.key == list.firstOrNull()?.ref?.key) "first:FAVOURITES" else "fav:${f.ref.key}"

@Composable
private fun FavouriteCard(vm: AppViewModel, f: Favourite, key: String, onRemove: () -> Unit) {
    val kind = when (f.ref.kind) {
        ContentKind.LIVE -> "Channel"
        ContentKind.MOVIE -> "Movie"
        ContentKind.SERIES -> "Series"
        ContentKind.EPISODE -> "Episode"
        ContentKind.CATCHUP -> "Catch-up"
    }
    val playlistName = vm.playlists.firstOrNull { it.id == f.ref.playlistId }?.name.orEmpty()
    TvSurface(
        onClick = { vm.playFavourite(f) }, focusKey = key,
        modifier = Modifier
            .fillMaxWidth()
            .onPreviewKeyEvent {
                if (it.type == KeyEventType.KeyDown && it.key == Key.Menu) { onRemove(); true } else false
            },
        shape = RoundedCornerShape(12.dp), scaleOnFocus = 1.05f
    ) { _ ->
        Column {
            Box(Modifier.fillMaxWidth().aspectRatio(16f / 10f)) {
                Artwork(f.image, f.title, Modifier.fillMaxSize(), contentScale = if (f.ref.kind == ContentKind.LIVE) androidx.compose.ui.layout.ContentScale.Fit else androidx.compose.ui.layout.ContentScale.Crop)
            }
            Column(Modifier.padding(horizontal = 10.dp, vertical = 7.dp)) {
                Text(f.title, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(listOf(kind, playlistName).filter { it.isNotBlank() }.joinToString("  ·  "), color = Riggy.Dim, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
fun RecentScreen(vm: AppViewModel) {
    val entries = vm.history
    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Recently Watched", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.weight(1f))
            if (entries.isNotEmpty()) TvButton("Clear history", { vm.clearHistory(); vm.focus.request("first:RECENT") }, icon = Icons.Filled.Delete, focusKey = "recent:clear", style = ButtonStyle.Danger)
        }
        Spacer(Modifier.height(10.dp))
        if (entries.isEmpty()) {
            MessageState("Nothing watched yet", "Channels, movies and episodes you play will appear here, with your place saved for movies and episodes.") {
                TvButton("Go to Live TV", { vm.go(Section.LIVE, focusContent = true) }, focusKey = "first:RECENT", style = ButtonStyle.Primary)
            }
            return@Column
        }
        LazyVerticalGrid(
            columns = GridCells.Adaptive(180.dp),
            state = vm.gridState("recent"),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            contentPadding = GridPadding
        ) {
            items(entries, key = { it.ref.key }) { e ->
                Box(Modifier.fillMaxWidth()) {
                    RecentCard(vm, e, focusKey = if (e === entries.first()) "first:RECENT" else "recent:${e.ref.key}", width = 180)
                }
            }
        }
    }
}

@Composable
fun SearchScreen(vm: AppViewModel) {
    val results = vm.searchResults
    val p = vm.activePlaylist
    LaunchedEffect(vm.live, vm.movies, vm.series) { if (vm.searchQuery.isNotBlank()) vm.updateSearch(vm.searchQuery) }
    Column(Modifier.fillMaxSize()) {
        Text("Search", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(8.dp))
        TvTextField(
            value = vm.searchQuery, onValueChange = { vm.updateSearch(it) },
            label = if (p != null) "Search ${p.name}" else "Search", placeholder = "Channel, movie or series name",
            focusKey = "first:SEARCH", imeAction = ImeAction.Search, modifier = Modifier.width(520.dp)
        )
        Spacer(Modifier.height(6.dp))
        val loadingNote = listOfNotNull(
            if (vm.movies is Load.Loading) "movies" else null,
            if (vm.series is Load.Loading) "series" else null
        )
        if (loadingNote.isNotEmpty()) Text("Still loading ${loadingNote.joinToString(" and ")}; results will include them when ready.", color = Riggy.Dim, fontSize = 12.sp)
        Spacer(Modifier.height(8.dp))
        if (vm.searchQuery.isNotBlank() && results.channels.isEmpty() && results.movies.isEmpty() && results.series.isEmpty()) {
            Text("No matches for \"${vm.searchQuery}\".", color = Riggy.Muted, fontSize = 14.sp)
        }
        LazyColumn(verticalArrangement = Arrangement.spacedBy(6.dp), contentPadding = PaddingValues(bottom = 24.dp, end = 8.dp, start = 4.dp)) {
            if (results.channels.isNotEmpty()) {
                item(key = "h:ch") { SectionTitle("Channels", trailing = "${results.channels.size}") }
                items(results.channels, key = { "c:" + it.ref.key }) { ch ->
                    ChannelRow(vm, ch, System.currentTimeMillis(), "search:ch:${ch.ref.key}") { vm.playChannel(ch, results.channels) }
                }
            }
            if (results.movies.isNotEmpty()) {
                item(key = "h:mv") { SectionTitle("Movies", trailing = "${results.movies.size}") }
                item(key = "row:mv") {
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(6.dp)) {
                        items(results.movies, key = { it.ref.key }) { m ->
                            SmallPoster(m.name, m.poster, "search:mv:${m.ref.key}") { vm.push(Screen.MovieDetail(m)) }
                        }
                    }
                }
            }
            if (results.series.isNotEmpty()) {
                item(key = "h:sr") { SectionTitle("Series", trailing = "${results.series.size}") }
                item(key = "row:sr") {
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(6.dp)) {
                        items(results.series, key = { it.ref.key }) { s ->
                            SmallPoster(s.name, s.poster, "search:sr:${s.ref.key}") { vm.push(Screen.SeriesDetail(s)) }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SmallPoster(title: String, image: String, key: String, onClick: () -> Unit) {
    TvSurface(onClick = onClick, focusKey = key, modifier = Modifier.width(112.dp), shape = RoundedCornerShape(10.dp), scaleOnFocus = 1.06f) { _ ->
        Column {
            Box(Modifier.fillMaxWidth().aspectRatio(2f / 3f)) {
                Artwork(image, title, Modifier.fillMaxSize())
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xCC000000)))))
                Text(
                    title, color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.align(Alignment.BottomStart).padding(6.dp)
                )
            }
        }
    }
}
