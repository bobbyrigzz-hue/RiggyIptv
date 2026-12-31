@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.outlined.Tv
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.Following
import com.riggyiptv.app.core.GoingOn
import com.riggyiptv.app.core.MediaRef
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.Tidy
import com.riggyiptv.app.core.WatchEntry
import java.text.NumberFormat

/** What a category is called on the screen. */
fun groupTitle(group: String, all: String = "All channels"): String = when (group) {
    AppViewModel.ALL -> all
    AppViewModel.FAVOURITES -> "Favourites"
    else -> Tidy.group(group).title
}

/** Down when there is more to open, up when it is open. */
@Composable
fun OpenMark(open: Boolean, colour: Color, modifier: Modifier = Modifier) {
    Canvas(modifier.size(10.dp, 6.dp)) {
        val s = 1.8.dp.toPx()
        val (a, b) = if (open) size.height - s / 2 to s / 2 else s / 2 to size.height - s / 2
        drawLine(colour, Offset(s / 2, a), Offset(size.width / 2, b), s, StrokeCap.Round)
        drawLine(colour, Offset(size.width / 2, b), Offset(size.width - s / 2, a), s, StrokeCap.Round)
    }
}

/** One line in a column of choices: a flag or a sign, the name, and how many. The chosen one is red lacquer. */
@Composable
fun ListLine(
    text: String, selected: Boolean, onClick: () -> Unit, focusKey: String, modifier: Modifier = Modifier.fillMaxWidth(),
    place: String? = null, icon: ImageVector? = null, red: Boolean = false, count: Int? = null, inside: Boolean = false, opens: Boolean? = null
) {
    TvSurface(
        onClick, modifier, focusKey = focusKey, shape = RoundedCornerShape(11.dp), color = Color.Transparent, focusedColor = Riggy.Panel2,
        brush = if (selected) Riggy.Lacquer else null, scaleOnFocus = 1f, idleBorder = Color.Transparent
    ) { focused ->
        val bright = selected || focused
        Row(Modifier.fillMaxWidth().heightIn(min = 38.dp).padding(start = if (inside) 24.dp else 12.dp, end = 12.dp, top = 6.dp, bottom = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            if (place != null && !(inside && place.isEmpty())) { PlacePin(place, 19.dp); Spacer(Modifier.width(11.dp)) }
            else if (icon != null) { Icon(icon, null, tint = if (bright) Color.White else if (red) Riggy.AccentBright else Riggy.Muted, modifier = Modifier.size(19.dp)); Spacer(Modifier.width(11.dp)) }
            Text(text, color = if (bright) Color.White else Riggy.Muted, fontSize = 15.sp, lineHeight = 18.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
            if (count != null) { Spacer(Modifier.width(8.dp)); Text(NumberFormat.getIntegerInstance().format(count), color = if (bright) Color(0xE0FFFFFF) else Riggy.Dim, fontSize = 12.sp, maxLines = 1) }
            if (opens != null) { Spacer(Modifier.width(9.dp)); OpenMark(opens, if (bright) Color.White else Riggy.Dim) }
        }
    }
}

/** Leads the remote to the chosen line whenever it comes into a list from the side. */
class Door { val chosen = FocusRequester(); var there = false }

@OptIn(ExperimentalComposeUiApi::class)
fun Modifier.door(d: Door): Modifier = focusProperties { enter = { if (d.there) d.chosen else FocusRequester.Default } }.focusGroup()

@Composable
fun Modifier.behind(d: Door): Modifier {
    DisposableEffect(d) { d.there = true; onDispose { d.there = false } }
    return focusRequester(d.chosen)
}

/**
 * A section's categories down the side: everything, the favourites where there are any, and then the categories,
 * gathered by country when there are many. The chosen one is in view when the list appears.
 */
@Composable
fun CategoryColumn(
    vm: AppViewModel, stateKey: String, shelves: Shelves?, selected: String, keyPrefix: String, modifier: Modifier,
    all: String = "All channels", allIcon: ImageVector = Icons.Outlined.Tv, favourites: Int? = null, own: List<HomeRow> = emptyList(), onSelect: (String) -> Unit
) {
    val sh = shelves
    val tree = sh?.tree
    val open = vm.openCountry.getOrElse(stateKey) { tree?.branchOf(selected)?.place }
    val lands = landsRows(vm, slim = true)
    val lines = remember(sh, open, favourites, all, own, vm.lands, vm.asksForLands) {
        val out = ArrayList<HomeRow>()
        if (favourites != null) out += HomeRow(AppViewModel.FAVOURITES, "Favourites", favourites, icon = Icons.Filled.Favorite, red = true)
        out += HomeRow(AppViewModel.ALL, all, sh?.total, icon = allIcon)
        out += own
        if (vm.asksForLands) out += lands
        if (sh != null && tree != null) {
            fun row(g: String, title: String, inside: Boolean) { val p = Tidy.group(g); val sign = signFor(p); out += HomeRow(g, title, sh.counts[g], place = Names.pin(p).takeIf { sign == null }, icon = sign, inside = inside) }
            if (tree.flat) sh.groups.forEach { row(it, tree.title(it), false) }
            else for (b in tree.branches) {
                val only = b.only
                if (only != null) { row(only, b.title, false); continue }
                out += HomeRow("c:${b.place}", b.title, b.groups.sumOf { sh.counts[it] ?: 0 }, place = b.place, icon = premium(b.place), opens = b.place == open)
                if (b.place == open) b.groups.forEach { row(it, tree.title(it, b), true) }
            }
        }
        if (!vm.asksForLands) out += lands
        out
    }
    fun pick(r: HomeRow) { if (r.key == LANDS) r.go() else if (r.opens != null) vm.openCountry[stateKey] = if (r.opens) null else r.place else onSelect(r.key) }
    if (LocalRemote.current) { ChoiceList(vm, lines, vm.roll(stateKey), keyPrefix, selected, modifier.padding(start = 4.dp, top = 4.dp, end = 4.dp)) { pick(it) }; return }
    val list = vm.listState(stateKey)
    // On a phone the names need all the room there is.
    val narrow = LocalConfiguration.current.screenWidthDp < 700
    LaunchedEffect(sh != null) {
        val i = lines.indexOfFirst { it.key == selected }
        if (i > 0 && list.layoutInfo.visibleItemsInfo.none { it.index == i }) list.scrollToItem((i - 3).coerceAtLeast(0))
    }
    val door = remember { Door() }
    LazyColumn(modifier.door(door), list, verticalArrangement = Arrangement.spacedBy(2.dp), contentPadding = PaddingValues(start = 4.dp, end = 4.dp, top = 4.dp, bottom = 24.dp)) {
        items(lines, key = { it.key }) { r ->
            ListLine(
                r.title, r.key == selected, { pick(r) }, "$keyPrefix:${r.key}",
                if (r.key == selected) Modifier.fillMaxWidth().behind(door) else Modifier.fillMaxWidth(), place = r.place, icon = r.icon, red = r.red, count = if (narrow) null else r.count, inside = r.inside, opens = r.opens
            )
        }
    }
}

/** A saved thing's name as it's shown: channels and films are written differently by providers. */
/** A film by its name, an episode by its series' name and which one it is: "Signal Lost" and "S1 E4, Static". */
fun called(e: WatchEntry): Pair<String, String> {
    val p = (if (e.ref.kind == ContentKind.EPISODE) Following.which(e.subtitle) else null) ?: return shownName(e.ref, e.title) to e.subtitle
    val own = Following.named(e.title, p.first, p.third)
    return p.first to "S${p.second} E${p.third}" + if (own == "Episode ${p.third}") "" else ", $own"
}

/** "58 min left", or which episode comes next. */
fun GoingOn.left(): String = when (why) {
    GoingOn.Why.NEW -> "New episode"
    GoingOn.Why.NEXT -> "Next episode"
    GoingOn.Why.BEGUN -> if (entry.durationMs <= 0) "" else ((entry.durationMs - entry.positionMs) / 60_000).toInt().coerceAtLeast(1).let { if (it >= 60) "${it / 60} h ${it % 60} min left" else "$it min left" }
}

/** The same with the episode it's about, in one line. */
fun GoingOn.short(): String {
    val p = (if (entry.ref.kind == ContentKind.EPISODE) Following.which(entry.subtitle) else null) ?: return left().ifEmpty { entry.subtitle }
    val which = "S${p.second} E${p.third}"
    return if (why == GoingOn.Why.BEGUN) listOf(which, left()).filter { it.isNotEmpty() }.joinToString(", ") else "${left()}: $which"
}

fun shownName(ref: MediaRef, title: String): String =
    if (ref.kind == ContentKind.LIVE) Tidy.channel(title).title else if (ref.kind == ContentKind.CATCHUP) title else Tidy.film(title).title

/** Where a channel is from and what kind it is: "Sports", with its flag. */
@Composable
fun GroupLine(group: String, modifier: Modifier = Modifier, colour: Color = Riggy.Dim, size: TextUnit = 13.sp) {
    val p = Tidy.group(group)
    val pin = Names.pin(p)
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        if (Names.flag(pin) != null) { PlacePin(pin, 14.dp); Spacer(Modifier.width(7.dp)) }
        Text(p.title, color = colour, fontSize = size, lineHeight = size * 1.3f, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A channel's name without the provider's decoration, and the kind of picture beside it. */
@Composable
fun ChannelTitle(name: String, size: TextUnit, modifier: Modifier = Modifier, weight: FontWeight = FontWeight.SemiBold, flag: Boolean = false, bright: Boolean = false, wide: Boolean = false, tag: Boolean = true, lines: Int = 1) {
    val p = Tidy.channel(name)
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        if (flag && Names.flag(p.place) != null) { PlacePin(p.place, 14.dp); Spacer(Modifier.width(7.dp)) }
        Text(
            p.title, color = Color.White, fontSize = size, lineHeight = size * 1.27f, fontWeight = weight, fontFamily = if (wide) Faces.Wide else Faces.Text,
            maxLines = lines, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false)
        )
        if (tag) p.mark?.let { PictureTag(it, bright) }
    }
}

/** A title the provider put between its channels. The remote passes over it. */
@Composable
fun ListHeading(name: String, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth().padding(start = 12.dp, end = 12.dp, top = 9.dp, bottom = 5.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(Names.calm(Tidy.channel(name).title), color = Riggy.Dim, fontSize = 12.5.sp, lineHeight = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Spacer(Modifier.width(10.dp))
        Box(Modifier.weight(1f).height(1.dp).background(Color(0x1FFFFFFF)))
    }
}

/** A channel's kind of picture, small, beside its name. */
@Composable
fun PictureTag(text: String, bright: Boolean = false) {
    Box(Modifier.padding(start = 7.dp)) {
        Text(
            text, color = if (bright) Color.White else Color(0xFFCFC6C2), fontSize = 10.sp, lineHeight = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1,
            modifier = Modifier.tagEdge(bright).padding(horizontal = 5.dp, vertical = 1.dp)
        )
    }
}

private fun Modifier.tagEdge(bright: Boolean): Modifier = border(0.8.dp, if (bright) Color(0x99FFFFFF) else Color(0x59D6CFCB), RoundedCornerShape(4.dp))
