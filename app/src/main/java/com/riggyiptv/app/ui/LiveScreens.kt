@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.History
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Catchup
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.core.EpgMatcher
import com.riggyiptv.app.core.LiveLibrary
import com.riggyiptv.app.core.Programme
import kotlinx.coroutines.delay

/** Ticks every 30 seconds so now/next information stays current. */
@Composable
fun rememberNow(): Long {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(30_000)
            now = System.currentTimeMillis()
        }
    }
    return now
}

/** Shared handling for the active playlist's live catalogue: no playlist, loading, error. */
@Composable
fun WithLiveLibrary(vm: AppViewModel, firstKey: String, content: @Composable (LiveLibrary) -> Unit) {
    val p = vm.activePlaylist
    val l = vm.live
    if (p == null) {
        MessageState("No playlist yet", "Add a playlist from your provider to see channels here.") {
            TvButton("Add playlist", { vm.push(Screen.EditPlaylist(null)) }, focusKey = firstKey, style = ButtonStyle.Primary)
        }
        return
    }
    when (l) {
        is Load.Loading, Load.Idle -> LoadingState("Loading channels from ${p.name}…")
        is Load.Failed -> MessageState("Couldn't load ${p.name}", l.message, isError = true) {
            TvButton("Try again", { vm.retryLive() }, icon = Icons.Filled.Refresh, focusKey = firstKey, style = ButtonStyle.Primary)
            TvButton("Edit playlist", { vm.push(Screen.EditPlaylist(p.id)) }, icon = Icons.Outlined.Edit)
        }
        is Load.Ready -> if (l.data.channels.isEmpty()) {
            MessageState("No live channels", "${p.name} doesn't contain any live channels.") {
                TvButton("Refresh playlist", { vm.refreshPlaylist(p) }, focusKey = firstKey)
            }
        } else {
            content(l.data)
        }
    }
}

@Composable
fun LiveScreen(vm: AppViewModel) {
    WithLiveLibrary(vm, "first:LIVE") { lib ->
        val now = rememberNow()
        val groups = remember(lib) { listOf(AppViewModel.FAVOURITES, AppViewModel.ALL) + lib.groups }
        val counts = remember(lib) { lib.channels.groupingBy { it.group }.eachCount() + (AppViewModel.ALL to lib.channels.size) }
        val channels = remember(lib, vm.liveGroup, vm.favouriteKeys) {
            when (vm.liveGroup) {
                AppViewModel.ALL -> lib.channels
                AppViewModel.FAVOURITES -> lib.channels.filter { it.ref.key in vm.favouriteKeys }
                else -> lib.channels.filter { it.group == vm.liveGroup }
            }
        }
        // The channel the remote is on: its details fill the right-hand side.
        var shown by remember { mutableStateOf<Channel?>(null) }
        val detail = shown?.takeIf { c -> channels.any { it.ref.key == c.ref.key } } ?: channels.firstOrNull()
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val wide = maxWidth > 700.dp
            Column(Modifier.fillMaxSize()) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ScreenTitle("Live TV", Section.LIVE)
                    Spacer(Modifier.width(12.dp))
                    Text("${channels.size} channels", color = Riggy.Dim, fontSize = 14.sp)
                }
                Spacer(Modifier.height(10.dp))
                Row(Modifier.fillMaxSize()) {
                    LazyColumn(
                        state = vm.listState("live:groups"),
                        modifier = Modifier.width(if (wide) 214.dp else 110.dp).fillMaxHeight(),
                        verticalArrangement = Arrangement.spacedBy(3.dp),
                        contentPadding = PaddingValues(start = 4.dp, end = 4.dp, top = 4.dp, bottom = 24.dp)
                    ) {
                        items(groups, key = { "g:$it" }) { g ->
                            GroupPill(g, g == vm.liveGroup, { vm.liveGroup = g }, focusKey = "live:group:$g", modifier = Modifier.fillMaxWidth(), count = if (wide) counts[g] else null)
                        }
                    }
                    Spacer(Modifier.width(12.dp))
                    if (channels.isEmpty()) {
                        MessageState("Nothing here yet", "Press the Menu (≡) button on a channel to keep it in Favourites.", Modifier.weight(1f))
                    } else {
                        LazyColumn(
                            state = vm.listState("live:channels:${vm.liveGroup}"),
                            modifier = Modifier.weight(1.15f).fillMaxHeight(),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                            contentPadding = PaddingValues(start = 4.dp, end = 8.dp, top = 4.dp, bottom = 24.dp)
                        ) {
                            items(channels, key = { it.ref.key }) { ch ->
                                val first = ch === channels.first()
                                ChannelRow(vm, ch, now, if (first) "first:LIVE" else "live:ch:${ch.ref.key}", buttons = !wide, onFocus = { shown = ch }) { vm.playChannel(ch, channels) }
                            }
                        }
                        if (wide && detail != null) {
                            Spacer(Modifier.width(12.dp))
                            ChannelDetail(vm, detail, now, Modifier.weight(1f).fillMaxHeight().padding(bottom = 20.dp)) { vm.playChannel(detail, channels) }
                        }
                    }
                }
            }
        }
    }
}

/** What's on the chosen channel, with its actions: press right from the list to reach them. */
@Composable
private fun ChannelDetail(vm: AppViewModel, ch: Channel, now: Long, modifier: Modifier, onPlay: () -> Unit) {
    val (cur, _) = vm.nowNext(ch, now)
    val use24 = vm.settings.use24h
    val later = remember(ch, vm.epg, now) { vm.programmesFor(ch).filter { it.start > now }.take(4) }
    val fav = vm.isFavourite(ch.ref)
    Column(modifier.background(Riggy.Panel, RoundedCornerShape(20.dp)).verticalScroll(rememberScrollState()).padding(18.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Artwork(ch.logo, ch.name, Modifier.size(width = 72.dp, height = 50.dp).clip(RoundedCornerShape(10.dp)), contentScale = androidx.compose.ui.layout.ContentScale.Fit)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(ch.name, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(ch.group, color = Riggy.Dim, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        Spacer(Modifier.height(14.dp))
        if (cur != null) {
            Text(cur.title, color = Color.White, fontSize = 20.sp, lineHeight = 24.sp, fontWeight = FontWeight.ExtraBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text("${formatClock(cur.start, use24)} – ${formatClock(cur.stop, use24)}", color = Riggy.AccentBright, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(7.dp))
            ProgressLine(cur.progressAt(now), Modifier.fillMaxWidth())
            if (cur.description.isNotBlank()) {
                Spacer(Modifier.height(9.dp))
                Text(cur.description, color = Riggy.Muted, fontSize = 13.sp, lineHeight = 18.sp, maxLines = 4, overflow = TextOverflow.Ellipsis)
            }
        } else {
            Text("No programme information", color = Riggy.Dim, fontSize = 14.sp)
        }
        Spacer(Modifier.height(14.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            TvButton("Watch", onPlay, icon = Icons.Filled.PlayArrow, focusKey = "live:detail:watch", style = ButtonStyle.Primary)
            if (ch.hasCatchup) TvButton("Catch-up", { vm.openCatchup(ch) }, focusKey = "live:detail:catchup")
            RoundIconButton(
                if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder, if (fav) "Remove from favourites" else "Add to favourites",
                focusKey = "live:detail:fav", size = 40.dp
            ) { vm.toggleFavourite(ch) }
        }
        if (later.isNotEmpty()) {
            Spacer(Modifier.height(16.dp))
            Text("Later", color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Bold)
            for (p in later) Row(Modifier.padding(top = 6.dp)) {
                Text(formatClock(p.start, use24), color = Riggy.Dim, fontSize = 13.sp, modifier = Modifier.width(62.dp), maxLines = 1)
                Text(p.title, color = Riggy.Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
fun ChannelRow(vm: AppViewModel, ch: Channel, now: Long, focusKey: String, buttons: Boolean = true, onFocus: () -> Unit = {}, number: Int = 0, onPlay: () -> Unit) {
    val cur = vm.nowNext(ch, now).first
    val fav = vm.isFavourite(ch.ref)
    val playing = vm.playback.current?.ref?.key == ch.ref.key
    Row(
        Modifier
            .fillMaxWidth()
            .onPreviewKeyEvent {
                // The Menu (≡) key on Fire TV / Android TV remotes toggles the favourite.
                if (it.type == KeyEventType.KeyDown && it.key == Key.Menu) { vm.toggleFavourite(ch); true } else false
            },
        verticalAlignment = Alignment.CenterVertically
    ) {
        TvSurface(
            onClick = onPlay, focusKey = focusKey, scaleOnFocus = 1.015f, shape = RoundedCornerShape(14.dp),
            modifier = Modifier.weight(1f).height(66.dp).onFocusChanged { if (it.isFocused) onFocus() },
            color = if (playing) Color(0x47D3142D) else Color.Transparent, idleBorder = Color.Transparent
        ) { _ ->
            Row(Modifier.fillMaxSize().padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                if (number > 0) Text("$number", color = Riggy.AccentBright, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, modifier = Modifier.width(48.dp))
                Artwork(ch.logo, ch.name, Modifier.size(width = 54.dp, height = 40.dp).clip(RoundedCornerShape(8.dp)), contentScale = androidx.compose.ui.layout.ContentScale.Fit)
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(ch.name, color = Color.White, fontSize = 15.sp, lineHeight = 19.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                        if (fav) { Spacer(Modifier.width(6.dp)); Icon(Icons.Filled.Favorite, "Favourite", tint = Riggy.AccentBright, modifier = Modifier.size(12.dp)) }
                    }
                    Text(cur?.title ?: ch.group, color = Riggy.Dim, fontSize = 12.5.sp, lineHeight = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (cur != null) {
                        Spacer(Modifier.height(3.dp))
                        ProgressLine(cur.progressAt(now), Modifier.fillMaxWidth(), height = 2.5.dp)
                    }
                }
            }
        }
        if (buttons) {
            if (ch.hasCatchup) RowButton(Icons.Outlined.History, "Catch-up (${ch.catchupDays} days)", Riggy.AccentBright, "$focusKey:catchup") { vm.openCatchup(ch) }
            RowButton(
                if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder, if (fav) "Remove from favourites" else "Add to favourites",
                if (fav) Riggy.AccentBright else Riggy.Muted, "$focusKey:fav"
            ) { vm.toggleFavourite(ch) }
        }
    }
}

@Composable
private fun RowButton(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, tint: Color, key: String, onClick: () -> Unit) {
    Spacer(Modifier.width(6.dp))
    TvSurface(onClick = onClick, focusKey = key, modifier = Modifier.size(44.dp), shape = RoundedCornerShape(12.dp), color = Color.Transparent, idleBorder = Color.Transparent) { _ ->
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { Icon(icon, contentDescription = label, tint = tint, modifier = Modifier.size(22.dp)) }
    }
}

// ---------- catch-up: every channel that keeps recordings ----------

@Composable
fun CatchupChannelsScreen(vm: AppViewModel) {
    WithLiveLibrary(vm, "first:CATCHUP") { lib ->
        val all = remember(lib) { lib.channels.filter { it.hasCatchup } }
        if (all.isEmpty()) {
            MessageState("No catch-up in this playlist", "Your provider doesn't keep recordings for these channels.") {
                TvButton("Go to Live TV", { vm.go(Section.LIVE, focusContent = true) }, focusKey = "first:CATCHUP", style = ButtonStyle.Primary)
            }
            return@WithLiveLibrary
        }
        val groups = remember(all) { listOf(AppViewModel.ALL) + all.map { it.group }.distinct() }
        val channels = remember(all, vm.catchupGroup) { if (vm.catchupGroup == AppViewModel.ALL) all else all.filter { it.group == vm.catchupGroup } }
        Column(Modifier.fillMaxSize()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ScreenTitle("Catch-up", Section.CATCHUP)
                Spacer(Modifier.width(12.dp))
                Text("Pick a channel, then a day, then a programme", color = Riggy.Dim, fontSize = 14.sp)
            }
            Spacer(Modifier.height(10.dp))
            Row(Modifier.fillMaxSize()) {
                GroupColumn(vm, "catchup:groups", groups, vm.catchupGroup, "catchup:group") { vm.catchupGroup = it }
                Spacer(Modifier.width(12.dp))
                LazyVerticalGrid(
                    columns = GridCells.Adaptive(210.dp), state = vm.gridState("catchup:${vm.catchupGroup}"), modifier = Modifier.weight(1f),
                    horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp), contentPadding = GridPadding
                ) {
                    items(channels.size, key = { channels[it].ref.key }) { i ->
                        val ch = channels[i]
                        TvSurface(onClick = { vm.openCatchup(ch) }, focusKey = if (i == 0) "first:CATCHUP" else "catchup:ch:${ch.ref.key}", modifier = Modifier.fillMaxWidth().height(74.dp), shape = RoundedCornerShape(16.dp), scaleOnFocus = 1.03f) { _ ->
                            Row(Modifier.fillMaxSize().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                                Artwork(ch.logo, ch.name, Modifier.size(width = 58.dp, height = 44.dp).clip(RoundedCornerShape(9.dp)), contentScale = androidx.compose.ui.layout.ContentScale.Fit)
                                Spacer(Modifier.width(12.dp))
                                Column {
                                    Text(ch.name, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text("Last ${ch.catchupDays} day" + if (ch.catchupDays == 1) "" else "s", color = Riggy.Dim, fontSize = 13.sp)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

// ---------- TV guide ----------

private const val SLOT_MS = 30 * 60_000L
private const val WINDOW_MS = 3 * 3600_000L

@Composable
fun GuideScreen(vm: AppViewModel) {
    WithLiveLibrary(vm, "first:GUIDE") { lib ->
        val now = rememberNow()
        var offsetSlots by remember { mutableIntStateOf(0) }
        val windowStart = (now / SLOT_MS) * SLOT_MS + offsetSlots * SLOT_MS
        val windowEnd = windowStart + WINDOW_MS
        var focusedProgramme by remember { mutableStateOf<Pair<Channel, Programme?>?>(null) }
        val groups = remember(lib) { listOf(AppViewModel.ALL) + lib.groups }
        val channels = remember(lib, vm.guideGroup) {
            if (vm.guideGroup == AppViewModel.ALL) lib.channels else lib.channels.filter { it.group == vm.guideGroup }
        }

        Column(Modifier.fillMaxSize()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ScreenTitle("TV Guide", Section.GUIDE)
                Spacer(Modifier.width(12.dp))
                val epgState = vm.epg
                Text(
                    when (epgState) {
                        is Load.Ready -> "${epgState.data.programmeCount} programmes · ${vm.epgMap.size} channels matched"
                        is Load.Loading -> "Loading guide…"
                        is Load.Failed -> "Guide unavailable"
                        Load.Idle -> ""
                    },
                    color = Riggy.Dim, fontSize = 13.sp
                )
                Spacer(Modifier.weight(1f))
                TvButton("Earlier", { offsetSlots = (offsetSlots - 4).coerceAtLeast(-6) }, focusKey = "first:GUIDE")
                Spacer(Modifier.width(6.dp))
                TvButton("Now", { offsetSlots = 0 }, focusKey = "guide:now")
                Spacer(Modifier.width(6.dp))
                TvButton("Later", { offsetSlots = (offsetSlots + 4).coerceAtMost(60) }, focusKey = "guide:later")
                Spacer(Modifier.width(6.dp))
                TvButton("Refresh", { vm.ensureEpg(force = true) }, icon = Icons.Filled.Refresh, focusKey = "guide:refresh")
            }
            Spacer(Modifier.height(8.dp))
            LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp), contentPadding = PaddingValues(horizontal = 4.dp, vertical = 4.dp)) {
                items(groups, key = { "gg:$it" }) { g ->
                    GroupPill(g, g == vm.guideGroup, { vm.guideGroup = g }, focusKey = "guide:group:$g")
                }
            }
            Spacer(Modifier.height(6.dp))
            ProgrammeDetail(focusedProgramme, vm.settings.use24h, Modifier.fillMaxWidth().height(72.dp))
            Spacer(Modifier.height(6.dp))

            when (val e = vm.epg) {
                is Load.Failed -> MessageState("TV guide unavailable", e.message, isError = true) {
                    TvButton("Try again", { vm.ensureEpg(force = true) }, icon = Icons.Filled.Refresh, focusKey = "guide:retry", style = ButtonStyle.Primary)
                    val p = vm.activePlaylist
                    if (p != null) TvButton("Edit playlist", { vm.push(Screen.EditPlaylist(p.id)) }, icon = Icons.Outlined.Edit)
                }
                is Load.Loading -> LoadingState("Downloading and reading the TV guide. Large guides can take a minute on TV sticks…")
                else -> GuideGrid(vm, channels, windowStart, windowEnd, now) { ch, prog -> focusedProgramme = ch to prog }
            }
        }
    }
}

@Composable
private fun ProgrammeDetail(sel: Pair<Channel, Programme?>?, use24h: Boolean, modifier: Modifier) {
    Box(modifier.background(Riggy.Panel, RoundedCornerShape(12.dp)).padding(horizontal = 14.dp, vertical = 8.dp)) {
        if (sel == null) {
            Text("Move through the guide to see programme details. Press OK to watch what's on now, or an earlier programme on a catch-up channel.", color = Riggy.Muted, fontSize = 14.sp)
        } else {
            val (ch, p) = sel
            Column {
                Text(
                    if (p != null) "${p.title}   ${formatClock(p.start, use24h)} – ${formatClock(p.stop, use24h)}" else ch.name,
                    color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis
                )
                Text(
                    if (p != null) "${ch.name}  ·  ${p.description.ifBlank { "No description" }}" else "No guide information for this channel",
                    color = Riggy.Muted, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}

@Composable
private fun GuideGrid(
    vm: AppViewModel,
    channels: List<Channel>,
    windowStart: Long,
    windowEnd: Long,
    now: Long,
    onFocus: (Channel, Programme?) -> Unit
) {
    val channelColumn = 150.dp
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val stripWidth = maxWidth - channelColumn - 14.dp
        val span = (windowEnd - windowStart).toFloat()
        Column(Modifier.fillMaxSize()) {
            // Time ruler
            Box(Modifier.fillMaxWidth().height(22.dp)) {
                for (i in 0 until (WINDOW_MS / SLOT_MS).toInt()) {
                    val t = windowStart + i * SLOT_MS
                    Text(
                        formatClock(t, vm.settings.use24h), color = Riggy.Muted, fontSize = 13.sp,
                        modifier = Modifier.offset(x = channelColumn + 10.dp + stripWidth * (i * SLOT_MS / span))
                    )
                }
            }
            LazyColumn(
                state = vm.listState("guide:${vm.guideGroup}"),
                verticalArrangement = Arrangement.spacedBy(4.dp),
                contentPadding = PaddingValues(bottom = 24.dp, top = 2.dp, start = 2.dp, end = 4.dp)
            ) {
                items(channels, key = { it.ref.key }) { ch ->
                    val programmes = EpgMatcher.inWindow(vm.programmesFor(ch), windowStart, windowEnd)
                    Row(Modifier.fillMaxWidth().height(48.dp), verticalAlignment = Alignment.CenterVertically) {
                        Row(Modifier.width(channelColumn).fillMaxHeight().background(Riggy.Panel, RoundedCornerShape(8.dp)).padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                            Artwork(ch.logo, ch.name, Modifier.size(width = 40.dp, height = 28.dp).clip(RoundedCornerShape(4.dp)), contentScale = androidx.compose.ui.layout.ContentScale.Fit)
                            Spacer(Modifier.width(6.dp))
                            Text(ch.name, color = Color.White, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        }
                        Spacer(Modifier.width(10.dp))
                        Box(Modifier.width(stripWidth).fillMaxHeight()) {
                            if (programmes.isEmpty()) {
                                GuideCell(
                                    "No guide information", false, Modifier.fillMaxSize(), "guide:${ch.ref.key}:none",
                                    onFocus = { onFocus(ch, null) }, onClick = { vm.playChannel(ch, channels) }
                                )
                            } else {
                                for (p in programmes) {
                                    val from = maxOf(p.start, windowStart)
                                    val to = minOf(p.stop, windowEnd)
                                    val x = stripWidth * ((from - windowStart) / span)
                                    val w = (stripWidth * ((to - from) / span) - 3.dp).coerceAtLeast(6.dp)
                                    val onNow = p.isOnAt(now)
                                    GuideCell(
                                        p.title, onNow, Modifier.offset(x = x).width(w).fillMaxHeight(),
                                        "guide:${ch.ref.key}:${p.start}",
                                        onFocus = { onFocus(ch, p) },
                                        onClick = {
                                            when {
                                                onNow -> vm.playChannel(ch, channels)
                                                p.start > now -> vm.show("${p.title} starts at ${formatClock(p.start, vm.settings.use24h)}")
                                                ch.hasCatchup && Catchup.isWatchable(p, ch.catchupDays, now, trustArchiveFlag = false) -> vm.playCatchup(ch, p)
                                                else -> vm.show("${p.title} has finished. This channel doesn't offer catch-up for it.")
                                            }
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        // "Now" marker
        if (now in windowStart until windowEnd) {
            Box(
                Modifier
                    .offset(x = channelColumn + 10.dp + stripWidth * ((now - windowStart) / span))
                    .width(2.dp)
                    .fillMaxHeight()
                    .background(Riggy.AccentBright)
            )
        }
    }
}

@Composable
private fun GuideCell(title: String, onNow: Boolean, modifier: Modifier, key: String, onFocus: () -> Unit, onClick: () -> Unit) {
    TvSurface(
        onClick = onClick, focusKey = key,
        modifier = modifier.onFocusChanged { if (it.isFocused) onFocus() },
        shape = RoundedCornerShape(8.dp),
        color = if (onNow) Color(0xFF4A0E18) else Riggy.Panel, focusedColor = Riggy.Accent, scaleOnFocus = 1f
    ) { _ ->
        Text(
            title, color = Color.White, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis,
            fontWeight = if (onNow) FontWeight.SemiBold else FontWeight.Normal,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp)
        )
    }
}
