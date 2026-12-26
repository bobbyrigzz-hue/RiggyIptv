@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.riggyiptv.app.R
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.player.VideoSurface
import java.text.NumberFormat
import kotlin.math.abs
import kotlin.math.min

// The "Classic box" layout: one row of big pictures to move along with the remote, a numbered channel
// list beside the picture, and channel numbers. Chosen in Settings; "Modern" is the other one.

val boxSections = listOf(Section.LIVE, Section.MOVIES, Section.SERIES, Section.GUIDE, Section.CATCHUP, Section.FAVOURITES, Section.SEARCH, Section.SETTINGS)

/** The row goes round and round: place 8 is the first picture again. */
fun boxSection(place: Int): Section = boxSections[Math.floorMod(place, boxSections.size)]

private fun boxPicture(s: Section): Int = when (s) {
    Section.LIVE -> R.drawable.box_live
    Section.MOVIES -> R.drawable.box_movies
    Section.SERIES -> R.drawable.box_series
    Section.GUIDE -> R.drawable.box_guide
    Section.CATCHUP -> R.drawable.box_catchup
    Section.FAVOURITES -> R.drawable.box_favourites
    Section.SEARCH -> R.drawable.box_search
    else -> R.drawable.box_settings
}

/** Big metal lettering, for channel numbers. */
@Composable
fun MetalNumber(text: String, size: TextUnit, modifier: Modifier = Modifier) {
    Text(text, style = TextStyle(brush = Riggy.MetalText, fontSize = size, fontWeight = FontWeight.Bold), maxLines = 1, modifier = modifier)
}

@Composable
fun ClassicHome(vm: AppViewModel) {
    val now = rememberNow()
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val side = min(maxHeight.value * 0.46f, maxWidth.value * 0.5f).dp
        val width = maxWidth
        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
            Row(Modifier.fillMaxWidth().height(50.dp), verticalAlignment = Alignment.CenterVertically) {
                Image(painterResource(R.drawable.logo), null, Modifier.size(38.dp))
                Spacer(Modifier.width(11.dp))
                Wordmark(21.sp)
                Spacer(Modifier.weight(1f))
                Clock(vm.settings.use24h)
            }
            Spacer(Modifier.weight(1f))
            BoxRow(vm, side, width)
            Spacer(Modifier.height(10.dp))
            val s = boxSection(vm.boxSpot)
            Text(s.label, color = Color.White, fontSize = 30.sp, lineHeight = 36.sp, fontWeight = FontWeight.Bold)
            Text(boxDetail(vm, s), color = Riggy.Muted, fontSize = 15.sp)
            Spacer(Modifier.weight(1f))
            if (vm.activePlaylist == null) {
                TvButton("Add a playlist", { vm.push(Screen.EditPlaylist(null)) }, focusKey = "box:add", style = ButtonStyle.Primary)
            } else if (vm.history.isNotEmpty()) {
                Text("Last watched", color = Riggy.Dim, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, modifier = Modifier.align(Alignment.Start).padding(start = 6.dp))
                LazyRow(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = PaddingValues(horizontal = 4.dp, vertical = 8.dp)) {
                    items(vm.history.take(8), key = { it.ref.key }) { ChannelCard(vm, it, now) }
                }
            }
            Spacer(Modifier.height(14.dp))
        }
    }
}

private fun boxDetail(vm: AppViewModel, s: Section): String {
    fun n(v: Int?, word: String, none: String) = if (v == null || v == 0) none else "${NumberFormat.getIntegerInstance().format(v)} $word"
    return when (s) {
        Section.LIVE -> n((vm.live as? Load.Ready)?.data?.channels?.size, "channels", "Watch now")
        Section.MOVIES -> n((vm.movies as? Load.Ready)?.data?.movies?.size, "films", "Films")
        Section.SERIES -> n((vm.series as? Load.Ready)?.data?.series?.size, "series", "Box sets")
        Section.GUIDE -> "What's on now and next"
        Section.CATCHUP -> "Programmes you missed"
        Section.FAVOURITES -> n(vm.favourites.size, "saved", "Nothing saved yet")
        Section.SEARCH -> "Channels, films and series"
        else -> "Playlists, layout and more"
    }
}

/** The row itself is one control: left and right move the pictures along, OK opens the one in the middle. */
@Composable
private fun BoxRow(vm: AppViewModel, side: Dp, width: Dp) {
    var focused by remember { mutableStateOf(false) }
    // Read only while drawing: the pictures slide without anything being composed or laid out again.
    val place = animateFloatAsState(vm.boxSpot.toFloat(), spring(dampingRatio = 1f, stiffness = Spring.StiffnessLow), label = "box")
    val step = with(LocalDensity.current) { (side * 0.84f).toPx() }
    val reach = width / side / 2 + 1.4f
    fun open(i: Int) { vm.boxSpot = i; vm.go(boxSection(i), focusContent = true) }
    Box(
        Modifier.fillMaxWidth().height(side)
            .focusKey("first:HOME")
            .onFocusChanged { focused = it.isFocused }
            .onPreviewKeyEvent {
                val by = when (it.key) { Key.DirectionLeft -> -1; Key.DirectionRight -> 1; else -> return@onPreviewKeyEvent false }
                if (it.type == KeyEventType.KeyDown) vm.boxSpot += by
                true
            }
            .clickable(remember { MutableInteractionSource() }, indication = null) { open(vm.boxSpot) },
        contentAlignment = Alignment.Center
    ) {
        // The shelf the pictures stand on.
        val edge = Brush.horizontalGradient(listOf(Color.Transparent, Color(0x73ECE6E2), Color.Transparent))
        Column(Modifier.fillMaxWidth().height(side * 0.62f).background(Brush.horizontalGradient(listOf(Color.Transparent, Color(0xE61D1113), Color.Transparent)))) {
            Box(Modifier.fillMaxWidth().height(1.dp).background(edge)); Spacer(Modifier.weight(1f)); Box(Modifier.fillMaxWidth().height(1.dp).background(edge))
        }
        // The places near the middle, and those just left, so nothing vanishes while it's still sliding out.
        val spot = vm.boxSpot
        for (i in spot - 5..spot + 5) key(i) {
            val shape = RoundedCornerShape(side * 0.13f)
            val lit = i == spot && focused
            Box(
                Modifier.size(side).zIndex(10f - abs(i - spot))
                    .graphicsLayer {
                        val d = i - place.value
                        val far = min(1f, abs(d))
                        translationX = d * step
                        val z = 1f - 0.36f * far
                        scaleX = z; scaleY = z
                        alpha = if (abs(d) < reach) 1f - 0.42f * far else 0f
                        this.shape = shape; clip = true
                    }
                    .background(Color.Black)
                    .pointerInput(i) { detectTapGestures { open(i) } }
            ) {
                Image(painterResource(boxPicture(boxSection(i))), boxSection(i).label, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                Box(Modifier.fillMaxSize().border(if (lit) 3.dp else 1.dp, if (lit) SolidColor(Color.White) else Riggy.Metal, shape))
            }
        }
    }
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
        val groups = remember(lib) { listOf(AppViewModel.FAVOURITES, AppViewModel.ALL) + lib.groups }
        val counts = remember(lib) { lib.channels.groupingBy { it.group }.eachCount() + (AppViewModel.ALL to lib.channels.size) }
        val channels = remember(lib, vm.liveGroup, vm.favouriteKeys) { vm.channelsIn(vm.liveGroup) }
        var picking by remember { mutableStateOf(false) }
        var shown by remember { mutableStateOf<Channel?>(null) }
        val playing = vm.playback.current?.ref?.key
        val detail = shown?.takeIf { c -> channels.any { it.ref.key == c.ref.key } } ?: channels.firstOrNull { it.ref.key == playing } ?: channels.firstOrNull()
        val list = vm.listState("box:${vm.liveGroup}")
        // Arriving here, or coming back from the full screen: to the channel that's playing, or the first.
        LaunchedEffect(vm.focus.pending, channels) {
            if (vm.focus.pending != "first:LIVE") return@LaunchedEffect
            if (channels.isEmpty()) { vm.focus.request("box:groups"); return@LaunchedEffect }
            val i = channels.indexOfFirst { it.ref.key == playing }
            if (i >= 0) list.scrollToItem((i - 3).coerceAtLeast(0))
            vm.focus.request("box:ch:${channels[i.coerceAtLeast(0)].ref.key}")
        }
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val wide = maxWidth > 700.dp
            val right: @Composable (Modifier) -> Unit = { m -> ClassicPicture(vm, detail, channels, now, wide, m) }
            val left: @Composable (Modifier) -> Unit = { m ->
                Column(m) {
                    TvSurface(
                        onClick = { picking = !picking; vm.focus.request(if (picking) "box:g:${vm.liveGroup}" else "first:LIVE") }, focusKey = "box:groups",
                        modifier = Modifier.fillMaxWidth().height(42.dp), shape = RoundedCornerShape(9.dp), scaleOnFocus = 1f
                    ) { _ ->
                        Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(if (picking) "Choose a category" else "◀  " + vm.liveGroup, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                            if (!picking) Text("${channels.size}", color = Riggy.Dim, fontSize = 13.sp)
                        }
                    }
                    Spacer(Modifier.height(6.dp))
                    if (picking) {
                        val gs = vm.listState("box:groups")
                        LaunchedEffect(Unit) { gs.scrollToItem((groups.indexOf(vm.liveGroup) - 3).coerceAtLeast(0)) }
                        LazyColumn(Modifier.fillMaxSize(), state = gs, verticalArrangement = Arrangement.spacedBy(2.dp), contentPadding = PaddingValues(start = 3.dp, end = 3.dp, top = 3.dp, bottom = 24.dp)) {
                            items(groups, key = { it }) { g ->
                                GroupPill(g, g == vm.liveGroup, { vm.liveGroup = g; picking = false; vm.focus.request("first:LIVE") }, focusKey = "box:g:$g",
                                    modifier = Modifier.fillMaxWidth().onPreviewKeyEvent {
                                        if (it.key == Key.DirectionRight) { if (it.type == KeyEventType.KeyDown) { picking = false; vm.focus.request("first:LIVE") }; true } else false
                                    }, count = counts[g] ?: vm.channelsIn(g).size)
                            }
                        }
                    } else if (channels.isEmpty()) {
                        MessageState("Nothing here yet", "Press the Menu (≡) button on a channel to keep it in Favourites.")
                    } else {
                        LazyColumn(Modifier.fillMaxSize(), state = list, verticalArrangement = Arrangement.spacedBy(2.dp), contentPadding = PaddingValues(start = 3.dp, end = 3.dp, top = 3.dp, bottom = 24.dp)) {
                            itemsIndexed(channels, key = { _, c -> c.ref.key }) { i, c ->
                                ClassicRow(vm, c, if (c.number > 0) c.number else i + 1, now, c.ref.key == playing, { shown = c }, { picking = true; vm.focus.request("box:g:${vm.liveGroup}") }) {
                                    vm.playChannel(c, channels, small = true)
                                }
                            }
                        }
                    }
                }
            }
            if (wide) Row(Modifier.fillMaxSize()) {
                left(Modifier.weight(1f).fillMaxHeight())
                Spacer(Modifier.width(20.dp))
                right(Modifier.weight(1f).fillMaxHeight())
            } else Column(Modifier.fillMaxSize()) { right(Modifier.fillMaxWidth()); Spacer(Modifier.height(8.dp)); left(Modifier.weight(1f).fillMaxWidth()) }
        }
    }
}

@Composable
private fun ClassicRow(vm: AppViewModel, c: Channel, number: Int, now: Long, playing: Boolean, onFocus: () -> Unit, onLeft: () -> Unit, onPlay: () -> Unit) {
    val cur = vm.nowNext(c, now).first
    TvSurface(
        onClick = onPlay, focusKey = "box:ch:${c.ref.key}", shape = RoundedCornerShape(9.dp), scaleOnFocus = 1f, idleBorder = Color.Transparent,
        color = Color(0x0BFFFFFF), brush = if (playing) Riggy.Selected else null,
        modifier = Modifier.fillMaxWidth().height(46.dp).onFocusChanged { if (it.isFocused) onFocus() }.onPreviewKeyEvent {
            when {
                it.key == Key.Menu -> { if (it.type == KeyEventType.KeyDown) vm.toggleFavourite(c); true }
                it.key == Key.DirectionLeft -> { if (it.type == KeyEventType.KeyDown) onLeft(); true }
                else -> false
            }
        }
    ) { focused ->
        Row(Modifier.fillMaxSize().padding(end = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("$number", color = if (playing || focused) Color.White else Riggy.AccentBright, fontSize = if (number > 99_999) 13.sp else 17.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.End, maxLines = 1, modifier = Modifier.width(58.dp))
            Spacer(Modifier.width(13.dp))
            Column(Modifier.weight(1f)) {
                Text(c.name, color = Color.White, fontSize = 15.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (cur != null) Text(cur.title, color = if (playing) Color.White.copy(alpha = 0.85f) else Riggy.Dim, fontSize = 12.sp, lineHeight = 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (vm.isFavourite(c.ref)) Icon(Icons.Filled.Favorite, "Favourite", tint = if (playing) Color.White else Riggy.AccentBright, modifier = Modifier.size(13.dp))
        }
    }
}

/** The picture (or the button to start it), what's on, and the channel's buttons. */
@Composable
private fun ClassicPicture(vm: AppViewModel, detail: Channel?, channels: List<Channel>, now: Long, wide: Boolean, modifier: Modifier) {
    val on = vm.playback.isOpen && vm.playback.current?.isLive == true
    var keys by remember { mutableStateOf(false) }
    Column(modifier) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(Color.Black).border(1.dp, Riggy.Metal, RoundedCornerShape(0.dp)), contentAlignment = Alignment.Center) {
            if (on) {
                VideoSurface(vm.playback, Modifier.fillMaxSize().padding(1.dp)) { vm.expandPlayer() }
                val ui = vm.playback.ui
                if (ui.buffering && ui.error == null) CircularProgressIndicator(color = Color.White, strokeWidth = 3.dp, modifier = Modifier.size(40.dp))
                ui.error?.let { Text(it, color = Color.White, fontSize = 14.sp, textAlign = TextAlign.Center, modifier = Modifier.background(Color(0xCC000000)).padding(14.dp)) }
            } else {
                Image(painterResource(R.drawable.card_live_wide), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = 0.5f)
                Text("Press OK on a channel to watch it here", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        if (detail == null) return@Column
        val (cur, next) = vm.nowNext(detail, now)
        val use24 = vm.settings.use24h
        Spacer(Modifier.height(10.dp))
        Text(cur?.title ?: detail.name, color = Color.White, fontSize = 18.sp, lineHeight = 22.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
        Text(if (cur == null) detail.group else detail.name, color = Riggy.Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (cur != null) {
            Spacer(Modifier.height(5.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(formatClock(cur.start, use24), color = Riggy.Muted, fontSize = 13.sp)
                ProgressLine(cur.progressAt(now), Modifier.weight(1f).padding(horizontal = 10.dp))
                Text(formatClock(cur.stop, use24), color = Riggy.Muted, fontSize = 13.sp)
            }
        }
        if (next != null && !keys) Text("Next at ${formatClock(next.start, use24)}: ${next.title}", color = Riggy.Dim, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 4.dp))
        if (!wide) return@Column
        Spacer(Modifier.height(9.dp))
        val fav = vm.isFavourite(detail.ref)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
            TvButton(if (on) "Full screen" else "Watch", { if (on) vm.expandPlayer() else vm.playChannel(detail, channels, small = true) }, focusKey = "box:watch", style = ButtonStyle.Primary,
                // Back to the channel you came from, not whichever row is level with the button.
                modifier = Modifier.onPreviewKeyEvent { if (it.key == Key.DirectionLeft) { if (it.type == KeyEventType.KeyDown) vm.focus.request("box:ch:${detail.ref.key}"); true } else false })
            TvButton("Number", { keys = !keys }, focusKey = "box:number")
            if (detail.hasCatchup) TvButton("Catch-up", { vm.openCatchup(detail) }, focusKey = "box:catchup")
            RoundIconButton(if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder, if (fav) "Remove from favourites" else "Add to favourites", focusKey = "box:fav", size = 40.dp) { vm.toggleFavourite(detail) }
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
        kotlinx.coroutines.delay(1_900)
        vm.tuneTyped()
    }
    if (typed.isEmpty()) return
    val c = remember(typed) { vm.channelNumbered(typed.toInt()) }
    Column(modifier.background(Color(0xE60A0808), RoundedCornerShape(12.dp)).border(1.dp, Riggy.Metal, RoundedCornerShape(12.dp)).padding(horizontal = 22.dp, vertical = 10.dp), horizontalAlignment = Alignment.End) {
        MetalNumber(typed, 44.sp)
        Text(c?.name ?: "No channel with this number", color = if (c == null) Riggy.Dim else Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
    }
}
