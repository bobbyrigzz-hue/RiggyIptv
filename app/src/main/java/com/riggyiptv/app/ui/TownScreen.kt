package com.riggyiptv.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Town
import com.riggyiptv.app.core.Towns
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.Locale

/** Which town the weather is for: a country on the left, its towns on the right, the largest first. */
@Composable
fun TownScreen(vm: AppViewModel) {
    val all by produceState<Map<String, List<Town>>?>(null) { value = withContext(Dispatchers.IO) { runCatching { vm.repo.towns() }.getOrDefault(emptyMap()) } }
    val now by produceState(Town.load(vm.settings.town) ?: vm.town) { if (value == null) value = withContext(Dispatchers.IO) { runCatching { vm.repo.townOfTimeZone() }.getOrNull() } }
    var text by remember { mutableStateOf("") }
    var country by remember { mutableStateOf<String?>(null) }
    val towns = all
    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            ScreenTitle("Weather", Section.SETTINGS)
            Spacer(Modifier.width(14.dp))
            Text(if (!vm.settings.weather) "It's turned off. Choose a town to turn it on." else now?.let { "Now for ${it.name}. Choose another town here." } ?: "Choose your town.", color = Riggy.Dim, fontSize = 14.sp, maxLines = 1, modifier = Modifier.weight(1f))
            TvButton(if (vm.settings.weather) "Turn it off" else "Turn it on", { vm.setWeather(!vm.settings.weather) }, focusKey = "town:off")
        }
        Spacer(Modifier.height(10.dp))
        TvTextField(value = text, onValueChange = { text = it }, label = "Find a town", placeholder = "The first few letters", focusKey = "town:find", imeAction = ImeAction.Search, modifier = Modifier.width(420.dp))
        Spacer(Modifier.height(10.dp))
        if (towns == null) { LoadingState("Opening the list of towns…"); return@Column }
        if (text.isNotBlank()) {
            val hits = remember(text, towns) { Towns.find(towns, text) }
            if (hits.isEmpty()) Text("No town with this name. Try a larger one nearby.", color = Riggy.Muted, fontSize = 15.sp, modifier = Modifier.padding(8.dp))
            else TownGrid(vm, hits, now, true, Modifier.fillMaxSize())
            return@Column
        }
        val codes = remember(towns) { towns.keys.sortedBy { Towns.fold(Locale("", it).displayCountry) } }
        val here = country ?: now?.country?.takeIf { it in towns } ?: Locale.getDefault().country.takeIf { it in towns } ?: "GB"
        Row(Modifier.fillMaxSize()) {
            val list = rememberLazyListState((codes.indexOf(here) - 3).coerceAtLeast(0))
            val door = remember { Door() }
            LazyColumn(Modifier.width(250.dp).fillMaxHeight().door(door), list, verticalArrangement = Arrangement.spacedBy(3.dp), contentPadding = PaddingValues(start = 4.dp, end = 4.dp, top = 4.dp, bottom = 24.dp)) {
                items(codes, key = { it }) { cc ->
                    ListLine(Locale("", cc).displayCountry, cc == here, { country = cc; vm.focus.request("first:town") }, "town:c:$cc", if (cc == here) Modifier.fillMaxWidth().behind(door) else Modifier.fillMaxWidth(), place = cc)
                }
            }
            Spacer(Modifier.width(16.dp))
            TownGrid(vm, towns.getValue(here), now, false, Modifier.weight(1f).fillMaxHeight())
        }
    }
}

@Composable
private fun TownGrid(vm: AppViewModel, towns: List<Town>, now: Town?, countries: Boolean, modifier: Modifier) {
    val grid = rememberLazyGridState()
    val at = towns.indexOfFirst { it == now }.coerceAtLeast(0)
    LaunchedEffect(towns) { grid.scrollToItem((at - 6).coerceAtLeast(0)) }
    LazyVerticalGrid(
        GridCells.Adaptive(if (countries) 250.dp else 190.dp), modifier, grid, contentPadding = PaddingValues(start = 4.dp, end = 12.dp, top = 4.dp, bottom = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        items(towns.size, key = { towns[it].saved() }) { i ->
            val t = towns[i]
            TvSurface(
                { vm.chooseTown(t) }, Modifier.fillMaxWidth().height(if (countries) 50.dp else 40.dp), focusKey = if (i == at) "first:town" else "town:t:${t.saved()}", shape = RoundedCornerShape(11.dp),
                color = Color(0x0BFFFFFF), brush = if (t == now && vm.settings.weather) Riggy.Lacquer else null, scaleOnFocus = 1f, idleBorder = Color.Transparent
            ) { _ ->
                Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (countries) { PlacePin(t.country, 20.dp); Spacer(Modifier.width(11.dp)) }
                    Column {
                        Text(t.name, color = Color.White, fontSize = 15.5.sp, lineHeight = 19.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (countries) Text(t.countryName, color = Riggy.Dim, fontSize = 12.5.sp, lineHeight = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
    }
}
