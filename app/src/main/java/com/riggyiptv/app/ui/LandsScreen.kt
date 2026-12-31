package com.riggyiptv.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Lands
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.tally
import java.text.NumberFormat
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

// Only the countries somebody watches (see Lands.kt). The largest playlists have channels from a hundred of them.

/** All of them with their flags, those that are likely first. OK chooses one, and the lists follow. */
@Composable
fun LandsScreen(vm: AppViewModel) {
    LaunchedEffect(Unit) { vm.ensureMovies(); vm.ensureSeries() }
    val live = vm.wholeLive; val films = vm.wholeMovies; val shows = vm.wholeSeries
    val watched = remember(live != null) { vm.landsWatched() }
    val had = remember { vm.lands.orEmpty() }
    /** All there are, in the order they stand in: it stays, whatever is chosen. */
    val all by produceState<List<Lands.Land>?>(null, live, films, shows) {
        val l = live ?: return@produceState
        value = withContext(Dispatchers.Default) {
            fun count(groups: List<String>, n: Map<String, Int>) = groups.map { it to (n[it] ?: 0) }
            val there = Lands.all(
                count(l.groups, tally(l.channels.filterNot { Names.isHeading(it.name) }, { it.group }, { it.also })),
                films?.let { f -> count(f.groups, tally(f.movies, { it.group }, { it.also })) }.orEmpty(),
                shows?.let { s -> count(s.groups, tally(s.series, { it.group }, { it.also })) }.orEmpty()
            )
            val here = Locale.getDefault()
            val first = (had.filter { it != Lands.REST } + Lands.likely(there, here.country, listOf(here.toLanguageTag()), watched)).distinct()
            // What only has films comes last: the films are counted later than the channels, and nothing should move then.
            there.sortedWith(compareBy({ first.indexOf(it.code).takeIf { i -> i >= 0 } ?: first.size }, { it.channels == 0 }, { Lands.name(it.code) }))
        }
    }
    val chosen = vm.lands?.filter { it != Lands.REST }.orEmpty()
    // Categories that don't say where they're from.
    var rest by remember { mutableStateOf(vm.lands?.contains(Lands.REST) ?: true) }
    fun choose(codes: List<String>, others: Boolean) = vm.chooseLands(if (codes.isEmpty()) null else codes + if (others) listOf(Lands.REST) else emptyList())

    Column(Modifier.fillMaxSize()) {
        val list = all
        val tiles = remember(list) { list?.filter { !it.along && it.code != Lands.REST } }
        val others = remember(list) { list?.firstOrNull { it.code == Lands.REST } }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).padding(end = 14.dp)) {
                ScreenTitle("Which countries do you watch?", vm.screen.section)
                Spacer(Modifier.height(3.dp))
                val text = if (chosen.isEmpty() || list == null) "OK chooses one. What's from the others stays out of your lists, the guide and search."
                else {
                    val s = Lands.sum(list, Lands.Choice(vm.lands.orEmpty()))
                    val much = listOf(s.channels to ("channel" to "channels"), s.films to ("film" to "films"), s.series to ("series" to "series")).filter { it.first > 0 }.joinToString(", ") { (n, w) -> counted(n, w.first, w.second) }
                    val first = "${Lands.words(chosen)}: ${much.ifEmpty { "nothing" }}."
                    first + (if (first.length < 76) "\n" else " ") + "Your favourites always stay."
                }
                Text(text, color = Riggy.Muted, fontSize = 14.sp, lineHeight = 18.sp, maxLines = 2, minLines = 2, overflow = TextOverflow.Ellipsis)
            }
            if (chosen.isNotEmpty()) {
                if (others != null) {
                    GroupPill(if (rest) "Everything else: shown" else "Everything else: hidden", rest, { rest = !rest; choose(chosen, rest) }, focusKey = "lands:rest")
                    Spacer(Modifier.width(8.dp))
                }
                TvButton("Show all countries", { choose(emptyList(), rest); vm.focus.request("first:${Screen.LandsChoice.key}") }, icon = Icons.Outlined.Public, focusKey = "lands:all")
            }
        }
        Spacer(Modifier.height(10.dp))
        if (tiles == null) { LoadingState("Counting…"); return@Column }
        if (tiles.isEmpty()) { MessageState("No countries", "The categories of this playlist don't say where they're from.", icon = Icons.Outlined.Public); return@Column }
        LazyVerticalGrid(GridCells.Adaptive(136.dp), Modifier.fillMaxSize(), rememberLazyGridState(), contentPadding = PaddingValues(start = 4.dp, end = 8.dp, top = 5.dp, bottom = 30.dp), horizontalArrangement = Arrangement.spacedBy(9.dp), verticalArrangement = Arrangement.spacedBy(9.dp)) {
            items(tiles, key = { it.code }) { l ->
                val on = l.code in chosen
                LandTile(l, on, if (l.code == tiles.first().code) "first:${Screen.LandsChoice.key}" else "lands:${l.code}") { choose(if (on) chosen - l.code else chosen + l.code, rest) }
            }
        }
    }
}

@Composable
private fun LandTile(l: Lands.Land, on: Boolean, key: String, onClick: () -> Unit) {
    TvSurface(onClick, Modifier.height(112.dp).semantics { selected = on }, focusKey = key, shape = RoundedCornerShape(16.dp), brush = if (on) Riggy.Lacquer else null, scaleOnFocus = 1.03f, idleBorder = if (on) Color.Transparent else Color.Unspecified) { focused ->
        Column(Modifier.fillMaxSize().padding(horizontal = 8.dp, vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Box {
                PlacePin(Lands.place(l.code), 38.dp)
                if (on) Box(Modifier.align(Alignment.BottomEnd).offset(6.dp, 3.dp).size(18.dp).background(Color.White, CircleShape), contentAlignment = Alignment.Center) { Icon(Icons.Filled.Check, null, tint = Riggy.Accent, modifier = Modifier.size(14.dp)) }
            }
            Spacer(Modifier.weight(1f))
            Text(Lands.name(l.code), color = if (on || focused) Color.White else Riggy.Muted, fontSize = 14.5.sp, lineHeight = 17.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, textAlign = TextAlign.Center)
            val n = NumberFormat.getIntegerInstance()
            Text(
                if (l.channels > 0) counted(l.channels, "channel", "channels") else if (l.films > 0) counted(l.films, "film", "films") else "${n.format(l.series)} series",
                color = if (on) Color(0xD9FFFFFF) else Riggy.Dim, fontSize = 12.5.sp, lineHeight = 16.sp, maxLines = 1
            )
        }
    }
}
