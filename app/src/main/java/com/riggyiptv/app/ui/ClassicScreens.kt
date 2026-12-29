@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.R
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.Tidy
import com.riggyiptv.app.player.pictureHere
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import java.text.NumberFormat

// The "Classic box" layout: the home (BoxHome.kt), a numbered channel list beside the picture, and channel
// numbers. Chosen in Settings; "Modern" is the other one.

val boxSections = listOf(Section.LIVE, Section.MOVIES, Section.SERIES, Section.GUIDE, Section.CATCHUP, Section.FAVOURITES, Section.SEARCH, Section.SETTINGS)

/** The sections go round and round: place 8 is the first again. */
fun boxSection(place: Int): Section = boxSections[Math.floorMod(place, boxSections.size)]

/** Big metal lettering, for channel numbers. */
@Composable
fun MetalNumber(text: String, size: TextUnit, modifier: Modifier = Modifier) {
    Text(text, style = TextStyle(brush = Riggy.MetalText, fontSize = size, fontFamily = Faces.Wide, fontWeight = FontWeight.SemiBold, letterSpacing = (-0.5).sp), maxLines = 1, modifier = modifier)
}

// ---------- Live TV ----------

/**
 * Numbered channels on the left, the picture and what's on at the right. OK plays a channel in the picture,
 * OK again fills the screen. Left opens the categories.
 */
@Composable
fun ClassicLive(vm: AppViewModel) {
    WithLiveLibrary(vm, "first:LIVE") { lib ->
        val now = rememberNow()
        val channels = remember(lib, vm.liveGroup, vm.favourites) { vm.channelsIn(vm.liveGroup) }
        // What can be played: titles between channels are only for reading.
        val real = remember(channels) { channels.filterNot { Names.isHeading(it.name) } }
        val mixed = vm.liveGroup == AppViewModel.ALL || vm.liveGroup == AppViewModel.FAVOURITES
        var picking by remember { mutableStateOf(false) }
        // The channel the remote is on; until it has been on one, the channel that's playing.
        var shown by remember(real) { mutableStateOf<Channel?>(null) }
        val playing = vm.playback.current?.ref
        val begin = remember(real, playing) { real.firstOrNull { it.ref.same(playing) } ?: real.firstOrNull() }
        val detail = shown ?: begin
        val remote = LocalRemote.current
        val list = vm.listState("box:${vm.liveGroup}")
        val roll = vm.roll("box:${vm.liveGroup}")
        // Arriving here, or coming back from the full screen: to the channel that's playing, or the first.
        LaunchedEffect(vm.focus.pending, channels) {
            if (vm.focus.pending != "first:LIVE") return@LaunchedEffect
            if (real.isEmpty()) { vm.focus.request("box:groups"); return@LaunchedEffect }
            val c = begin ?: real.first()
            if (remote) {
                // What's playing, or else where the remote was.
                val here = channels.getOrNull(roll.at)?.takeIf { playing == null && roll.placed && !Names.isHeading(it.name) }
                vm.focus.request("box:ch:${(here ?: c).ref.key}")
                return@LaunchedEffect
            }
            val i = channels.indexOfFirst { it.ref.same(c.ref) }
            // Coming back to it, it's usually still there.
            if (list.layoutInfo.visibleItemsInfo.none { it.index == i }) list.scrollToItem((i - 3).coerceAtLeast(0))
            vm.focus.request("box:ch:${c.ref.key}")
        }
        // What it says about a channel follows when the remote rests: nothing else is done while the list moves.
        if (remote) LaunchedEffect(roll, channels) {
            snapshotFlow { if (roll.still) roll.carry?.line ?: roll.at else -1 }.collectLatest { at -> if (at >= 0) { delay(30); shown = channels.getOrNull(at)?.takeIf { !Names.isHeading(it.name) } } }
        }
        fun pick(open: Boolean) { picking = open; vm.focus.request(if (open) "box:g:${vm.liveGroup}" else "first:LIVE") }
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val wide = maxWidth > 700.dp
            val right: @Composable (Modifier) -> Unit = { m -> ClassicPicture(vm, detail, real, now, wide, m, carrier(vm, roll, channels, "box:ch")) }
            val left: @Composable (Modifier) -> Unit = { m ->
                Column(m) {
                    CategoryButton(vm.liveGroup, "All channels", real.size, picking, "box:groups") { pick(!picking) }
                    Spacer(Modifier.height(6.dp))
                    if (picking) {
                        CategoryColumn(
                            vm, "box:groups", vm.liveShelves, vm.liveGroup, "box:g",
                            Modifier.fillMaxSize().onPreviewKeyEvent {
                                if (it.key == Key.DirectionRight) { if (it.type == KeyEventType.KeyDown) pick(false); true } else false
                            },
                            favourites = vm.favouriteChannels
                        ) { g -> if (g != vm.liveGroup) { vm.liveGroup = g; vm.forgetPlace("box:$g") }; pick(false) }
                    } else if (channels.isEmpty()) {
                        MessageState("Nothing here yet", "Press the heart beside a channel, or Menu (≡) on your remote, to keep it here.", icon = sectionIcon(Section.FAVOURITES))
                    } else if (remote) {
                        ChannelList(
                            vm, channels, roll, "box:ch", now, playing, mixed, true, Modifier.fillMaxSize().padding(start = 3.dp, top = 3.dp, end = 3.dp),
                            QuickKeys({ i -> vm.playChannel(channels[i], real, small = true) }, onMenu = { i -> vm.toggleFavourite(channels[i]) }, onOrder = order(vm, vm.liveGroup, channels), onLeft = { pick(true) })
                        )
                    } else {
                        LazyColumn(Modifier.fillMaxSize(), state = list, verticalArrangement = Arrangement.spacedBy(2.dp), contentPadding = PaddingValues(start = 3.dp, end = 3.dp, top = 3.dp, bottom = 24.dp)) {
                            itemsIndexed(channels, key = { _, c -> c.ref.key }, contentType = { _, c -> Names.isHeading(c.name) }) { i, c ->
                                if (Names.isHeading(c.name)) ListHeading(c.name)
                                else ClassicRow(vm, c, if (c.number > 0) c.number else i + 1, now, c.ref.same(playing), mixed, { shown = c }, { pick(true) }) {
                                    vm.playChannel(c, real, small = true)
                                }
                            }
                        }
                    }
                }
            }
            if (wide) Row(Modifier.fillMaxSize()) {
                left(Modifier.weight(1f).fillMaxHeight())
                Spacer(Modifier.width(22.dp))
                right(Modifier.weight(1f).fillMaxHeight())
            } else Column(Modifier.fillMaxSize()) { right(Modifier.fillMaxWidth()); Spacer(Modifier.height(8.dp)); left(Modifier.weight(1f).fillMaxWidth()) }
        }
    }
}

/** The name of the category that's showing; OK lists all of them. */
@Composable
fun CategoryButton(group: String, all: String, count: Int, open: Boolean, focusKey: String, modifier: Modifier = Modifier.fillMaxWidth(), onClick: () -> Unit) {
    TvSurface(onClick, modifier.height(42.dp), focusKey = focusKey, shape = RoundedCornerShape(11.dp), color = Color(0xFF141112), scaleOnFocus = 1f) { _ ->
        Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            if (open) Text("Choose a category", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, modifier = Modifier.weight(1f))
            else {
                val p = Tidy.group(group).takeIf { group != AppViewModel.ALL && group != AppViewModel.FAVOURITES }
                val sign = p?.let { signFor(it) }
                if (sign != null) { Icon(sign, null, tint = Riggy.Muted, modifier = Modifier.size(19.dp)); Spacer(Modifier.width(10.dp)) }
                else if (p != null && Names.pin(p).isNotEmpty()) { PlacePin(Names.pin(p), 19.dp); Spacer(Modifier.width(10.dp)) }
                Text(groupTitle(group, all), color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                Text(NumberFormat.getIntegerInstance().format(count), color = Riggy.Dim, fontSize = 13.sp)
            }
            Spacer(Modifier.width(12.dp))
            OpenMark(open, Riggy.Muted)
        }
    }
}

@Composable
private fun ClassicRow(vm: AppViewModel, c: Channel, number: Int, now: Long, playing: Boolean, flag: Boolean, onFocus: () -> Unit, onLeft: () -> Unit, onPlay: () -> Unit) {
    val cur = vm.nowNext(c, now).first
    TvSurface(
        onClick = onPlay, focusKey = "box:ch:${c.ref.key}", shape = RoundedCornerShape(11.dp), scaleOnFocus = 1f, idleBorder = Color.Transparent,
        color = Color(0x0BFFFFFF), brush = if (playing) Riggy.Lacquer else null,
        modifier = Modifier.fillMaxWidth().height(46.dp).onFocusChanged { if (it.isFocused) onFocus() }.onPreviewKeyEvent {
            when {
                it.key == Key.Menu -> { if (it.type == KeyEventType.KeyDown) vm.toggleFavourite(c); true }
                it.key == Key.DirectionLeft -> { if (it.type == KeyEventType.KeyDown) onLeft(); true }
                else -> false
            }
        }
    ) { focused ->
        Row(Modifier.fillMaxSize().padding(end = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                "$number", color = if (playing || focused) Color.White else Riggy.AccentBright, fontSize = if (number > 99_999) 12.sp else if (number > 9_999) 14.sp else 16.sp,
                fontFamily = Faces.Wide, fontWeight = FontWeight.SemiBold, textAlign = TextAlign.End, maxLines = 1, softWrap = false, modifier = Modifier.width(60.dp)
            )
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                ChannelTitle(c.name, 15.sp, flag = flag, bright = playing)
                if (cur != null) Text(cur.title, color = if (playing) Color(0xE6FFFFFF) else Riggy.Dim, fontSize = 12.5.sp, lineHeight = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (vm.isFavourite(c.ref)) { Spacer(Modifier.width(8.dp)); Icon(Icons.Filled.Favorite, "Favourite", tint = if (playing) Color.White else Riggy.AccentBright, modifier = Modifier.size(13.dp)) }
        }
    }
}

/** The picture (or the button to start it), what's on, and the channel's buttons. */
@Composable
private fun ClassicPicture(vm: AppViewModel, detail: Channel?, channels: List<Channel>, now: Long, wide: Boolean, modifier: Modifier, carry: ((Channel) -> Unit)? = null) {
    val on = vm.playback.isOpen && vm.playback.current?.isLive == true
    var keys by remember { mutableStateOf(false) }
    Column(modifier) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(Color.Black).border(1.dp, Riggy.Metal, RoundedCornerShape(0.dp)), contentAlignment = Alignment.Center) {
            Box(Modifier.fillMaxSize().padding(1.dp).pictureHere(vm.picturePlace))
            if (!on) {
                Image(painterResource(R.drawable.card_live_wide), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = 0.55f)
                Text("Press OK on a channel to watch it here", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        if (detail == null) return@Column
        val (cur, next) = vm.nowNext(detail, now)
        val use24 = vm.settings.use24h
        Spacer(Modifier.height(11.dp))
        Row(verticalAlignment = Alignment.CenterVertically) {
            ChannelTitle(detail.name, 18.sp, Modifier.weight(1f, fill = false), FontWeight.Bold, wide = true)
            Spacer(Modifier.width(12.dp))
            GroupLine(detail.group)
        }
        if (cur != null) {
            Text(cur.title, color = Color.White, fontSize = 16.sp, lineHeight = 21.sp, fontWeight = FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 5.dp))
            Row(Modifier.padding(top = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(formatClock(cur.start, use24), color = Riggy.Muted, fontSize = 13.sp)
                ProgressLine(cur.progressAt(now), Modifier.weight(1f).padding(horizontal = 10.dp))
                Text(formatClock(cur.stop, use24), color = Riggy.Muted, fontSize = 13.sp)
            }
        }
        if (next != null && !keys) Text("Next at ${formatClock(next.start, use24)}: ${next.title}", color = Riggy.Dim, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 4.dp))
        if (!wide) return@Column
        Spacer(Modifier.height(11.dp))
        val fav = vm.isFavourite(detail.ref)
        val here = on && detail.ref.same(vm.playback.current?.ref)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            TvButton(if (here) "Full screen" else "Watch", { if (here) vm.expandPlayer() else vm.playChannel(detail, channels, small = true) }, focusKey = "box:watch", style = ButtonStyle.Primary,
                // Back to the channel you came from, not whichever row is level with the button.
                modifier = Modifier.onPreviewKeyEvent { if (it.key == Key.DirectionLeft) { if (it.type == KeyEventType.KeyDown) vm.focus.request("box:ch:${detail.ref.key}"); true } else false })
            TvButton("Number", { keys = !keys }, focusKey = "box:number")
            if (detail.hasCatchup) TvButton("Catch-up", { vm.openCatchup(detail) }, focusKey = "box:catchup")
            RoundIconButton(if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder, if (fav) "Remove from favourites" else "Add to favourites", focusKey = "box:fav", size = 40.dp) { vm.toggleFavourite(detail) }
            if (carry != null) RoundIconButton(Icons.Filled.SwapVert, "Move it in the list", focusKey = "box:move", size = 40.dp) { carry(detail) }
        }
        if (keys) {
            // For remotes without number buttons.
            Spacer(Modifier.height(8.dp))
            for (row in listOf(1..5, 6..10)) Row(Modifier.padding(bottom = 6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                for (n in row) TvSurface(onClick = { vm.typeDigit(n % 10) }, focusKey = "box:key:${n % 10}", modifier = Modifier.weight(1f).height(38.dp), shape = RoundedCornerShape(9.dp), color = Riggy.Panel2) { _ ->
                    Text("${n % 10}", color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.align(Alignment.Center))
                }
            }
        }
    }
}

/** The number being typed, with the channel it belongs to. It changes channel after a short pause. */
@Composable
fun TypedNumber(vm: AppViewModel, modifier: Modifier) {
    val typed = vm.typed
    LaunchedEffect(typed) {
        if (typed.isEmpty()) return@LaunchedEffect
        delay(1_900)
        vm.tuneTyped()
    }
    if (typed.isEmpty()) return
    val c = remember(typed) { vm.channelNumbered(typed.toInt()) }
    Column(modifier.background(Color(0xF20A0808), RoundedCornerShape(16.dp)).border(1.dp, Riggy.Metal, RoundedCornerShape(16.dp)).padding(horizontal = 22.dp, vertical = 10.dp), horizontalAlignment = Alignment.End) {
        MetalNumber(typed, 42.sp)
        if (c == null) Text("No channel with this number", color = Riggy.Dim, fontSize = 15.sp, maxLines = 1) else ChannelTitle(c.name, 15.sp)
    }
}
