package com.riggyiptv.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Folder
import androidx.compose.material.icons.outlined.LockOpen
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VisibilityOff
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
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Lands
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.Tidy
import com.riggyiptv.app.core.tally
import java.text.NumberFormat
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private class HideLine(
    val key: String, val title: String, val groups: List<String>, val count: Int, val place: String?, val icon: ImageVector?,
    /** A country whose own categories stand below it when it's open. */
    val branch: String? = null, val inside: Boolean = false
)

/** Instead of "there are no channels", when that's only because all of them are hidden, or from somewhere else. */
@Composable
fun AllHidden(vm: AppViewModel, what: String, key: String) {
    val lands = vm.lands
    if (lands != null) MessageState("Nothing from there", "This playlist has no $what from ${Lands.words(lands)}.", icon = Icons.Outlined.Public) {
        TvButton("Choose countries", { vm.push(Screen.LandsChoice) }, focusKey = key, style = ButtonStyle.Primary)
    }
    else MessageState("Everything is hidden", "You've hidden every category of your $what.", icon = Icons.Outlined.VisibilityOff) {
        TvButton("Choose what you see", { vm.push(Screen.CategoryChoice) }, focusKey = key, style = ButtonStyle.Primary)
    }
}

/** Which countries and categories are shown. OK hides a line or shows it again; the arrow beside a country opens it. */
@Composable
fun CategoryChoiceScreen(vm: AppViewModel) {
    var kind by remember { mutableStateOf(Section.LIVE) }
    LaunchedEffect(kind) { if (kind == Section.MOVIES) vm.ensureMovies() else if (kind == Section.SERIES) vm.ensureSeries() }
    val whole: Any? = when (kind) { Section.LIVE -> vm.wholeLive; Section.MOVIES -> vm.wholeMovies; else -> vm.wholeSeries }
    // Everything there is, whether it's hidden or not.
    val all by produceState<Pair<Section, Shelves>?>(null, kind, whole) {
        val live = vm.wholeLive; val films = vm.wholeMovies; val shows = vm.wholeSeries
        value = withContext(Dispatchers.Default) {
            when (kind) {
                Section.LIVE -> live?.let { l -> l.channels.filterNot { Names.isHeading(it.name) }.let { c -> Shelves(l.groups, tally(c, { it.group }, { it.also }), c.size) } }
                Section.MOVIES -> films?.let { l -> Shelves(l.groups, tally(l.movies, { it.group }, { it.also }), l.movies.size) }
                else -> shows?.let { l -> Shelves(l.groups, tally(l.series, { it.group }, { it.also }), l.series.size) }
            }
        }?.let { kind to it }
    }
    val sh = all?.takeIf { it.first == kind }?.second
    val hidden = vm.hiddenIn(kind)
    val open = remember(kind) { androidx.compose.runtime.mutableStateMapOf<String, Boolean>() }
    val lines = remember(sh, open.toMap()) {
        val out = ArrayList<HideLine>()
        val tree = sh?.tree
        if (sh != null && tree != null) {
            fun line(g: String, title: String, inside: Boolean) { val p = Tidy.group(g); val sign = signFor(p); out += HideLine(g, title, listOf(g), sh.counts[g] ?: 0, Names.pin(p).takeIf { sign == null }, sign, inside = inside) }
            if (tree.flat) sh.groups.forEach { line(it, tree.title(it), false) }
            else for (b in tree.branches) {
                val only = b.only
                if (only != null) { line(only, b.title, false); continue }
                out += HideLine("c:${b.place}", b.title, b.groups, b.groups.sumOf { sh.counts[it] ?: 0 }, b.place, premium(b.place), branch = b.place)
                if (open[b.place] == true) b.groups.forEach { line(it, tree.title(it, b), true) }
            }
        }
        out
    }

    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            ScreenTitle("What you see", Section.SETTINGS)
            Spacer(Modifier.width(12.dp))
            Text(if (sh?.tree?.flat == false) "OK hides a line, or shows it again. The arrow beside a country opens it." else "OK hides a line, or shows it again.", color = Riggy.Dim, fontSize = 14.sp, maxLines = 1)
        }
        Spacer(Modifier.height(8.dp))
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            for (s in listOf(Section.LIVE, Section.MOVIES, Section.SERIES)) GroupPill(s.label, kind == s, { kind = s }, focusKey = if (s == Section.LIVE) "first:${Screen.CategoryChoice.key}" else "hide:${s.name}")
            Spacer(Modifier.weight(1f))
            if (vm.pin != null) TvButton("Remove the PIN", { vm.removePin(); vm.focus.request("first:${Screen.CategoryChoice.key}") }, icon = Icons.Outlined.LockOpen, focusKey = "hide:pin")
            if (hidden.isNotEmpty()) TvButton("Show everything", { vm.hide(kind, hidden, false); vm.focus.request("first:${Screen.CategoryChoice.key}") }, icon = Icons.Outlined.Visibility, focusKey = "hide:none")
        }
        Spacer(Modifier.height(8.dp))
        if (sh == null) { LoadingState("Loading ${kind.label.lowercase()}…"); return@Column }
        if (lines.isEmpty()) { MessageState("No categories", "There's nothing to hide here.", icon = Icons.Outlined.Folder); return@Column }
        LazyColumn(Modifier.fillMaxSize(), remember(kind) { LazyListState() }, verticalArrangement = Arrangement.spacedBy(3.dp), contentPadding = PaddingValues(start = 4.dp, end = 8.dp, top = 4.dp, bottom = 28.dp)) {
            items(lines, key = { (if (it.inside) "i:" else "") + it.key }) { l -> HideRow(vm, kind, l, hidden, l.branch?.let { open[it] == true }) { l.branch?.let { b -> open[b] = open[b] != true } } }
        }
    }
}

@Composable
private fun HideRow(vm: AppViewModel, kind: Section, l: HideLine, hidden: Set<String>, opened: Boolean?, onOpen: () -> Unit) {
    val gone = l.groups.count { it in hidden }
    val none = gone == l.groups.size
    Row(Modifier.padding(start = if (l.inside) 34.dp else 0.dp), verticalAlignment = Alignment.CenterVertically) {
        TvSurface(
            // A country of which a part is hidden is hidden as a whole first.
            onClick = { vm.hide(kind, l.groups, !none) }, focusKey = "hide:${if (l.inside) "i:" else ""}${l.key}", modifier = Modifier.weight(1f).height(48.dp),
            shape = RoundedCornerShape(12.dp), scaleOnFocus = 1.01f, color = if (l.inside) Color.Transparent else Riggy.Panel, idleBorder = Color.Transparent
        ) { focused ->
            Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(22.dp), contentAlignment = Alignment.Center) {
                    if (l.icon == null && l.place != null) PlacePin(l.place, 20.dp) else Icon(l.icon ?: Icons.Outlined.Folder, null, tint = Riggy.Muted, modifier = Modifier.size(20.dp))
                }
                Spacer(Modifier.width(13.dp))
                Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        l.title, color = if (none) Riggy.Dim else Color.White, fontSize = 15.sp, lineHeight = 18.sp, fontWeight = if (focused) FontWeight.Bold else FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                    Spacer(Modifier.width(12.dp))
                    Text(NumberFormat.getIntegerInstance().format(l.count), color = Riggy.Dim, fontSize = 13.sp, maxLines = 1)
                    Spacer(Modifier.width(16.dp))
                }
                Text(
                    if (gone == 0) "Shown" else if (none) "Hidden" else "$gone of ${l.groups.size} hidden",
                    color = if (gone == 0) Riggy.Muted else if (none) Riggy.Dim else Riggy.Amber, fontSize = 13.sp, maxLines = 1
                )
                Spacer(Modifier.width(10.dp))
                Icon(if (none) Icons.Outlined.VisibilityOff else Icons.Outlined.Visibility, null, tint = if (none) Riggy.Dim else Riggy.AccentBright, modifier = Modifier.size(19.dp))
            }
        }
        if (opened != null) {
            Spacer(Modifier.width(8.dp))
            TvSurface(onClick = onOpen, focusKey = "hide:open:${l.branch}", modifier = Modifier.size(48.dp), shape = RoundedCornerShape(12.dp), color = Riggy.Panel, idleBorder = Color.Transparent) { focused ->
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { OpenMark(opened, if (focused) Color.White else Riggy.Muted) }
            }
        }
    }
}
