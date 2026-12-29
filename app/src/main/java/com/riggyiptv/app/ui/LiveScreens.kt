@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.material.icons.outlined.Notifications
import androidx.compose.material.icons.filled.Notifications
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
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Replay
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
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.draw.drawBehind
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
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.Programme
import com.riggyiptv.app.core.Tidy
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest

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
        MessageState("No playlist yet", "Add a playlist from your provider to see channels here.", icon = sectionIcon(Section.LIVE)) {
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
        is Load.Ready -> if (l.data.channels.isEmpty() && vm.wholeLive?.channels?.isNotEmpty() == true) AllHidden(vm, "channels", firstKey)
        else if (l.data.channels.isEmpty()) {
            MessageState("No live channels", "${p.name} doesn't contain any live channels.", icon = sectionIcon(Section.LIVE)) {
                TvButton("Update content", { vm.updateContent(p) }, focusKey = firstKey)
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
        val channels = remember(lib, vm.liveGroup, vm.favourites) { vm.channelsIn(vm.liveGroup) }
        val real = remember(channels) { channels.filterNot { Names.isHeading(it.name) } }
        val mixed = vm.liveGroup == AppViewModel.ALL || vm.liveGroup == AppViewModel.FAVOURITES
        // The channel the remote is on: its details fill the right-hand side.
        var shown by remember(real) { mutableStateOf<Channel?>(null) }
        val detail = shown ?: real.firstOrNull()
        val remote = LocalRemote.current
        val roll = vm.roll("live:${vm.liveGroup}")
        if (remote) {
            LaunchedEffect(vm.focus.pending, channels) {
                if (vm.focus.pending != "first:LIVE") return@LaunchedEffect
                val c = channels.getOrNull(roll.at)?.takeIf { !Names.isHeading(it.name) } ?: real.firstOrNull()
                vm.focus.request(if (c == null) "live:group:${vm.liveGroup}" else "live:ch:${c.ref.key}")
            }
            // Its details come when the remote rests.
            LaunchedEffect(roll, channels) {
                snapshotFlow { if (roll.still) roll.carry?.line ?: roll.at else -1 }.collectLatest { at -> if (at >= 0) { delay(30); shown = channels.getOrNull(at)?.takeIf { !Names.isHeading(it.name) } } }
            }
        }
        BoxWithConstraints(Modifier.fillMaxSize()) {
            val wide = maxWidth > 700.dp
            Column(Modifier.fillMaxSize()) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    ScreenTitle("Live TV", Section.LIVE)
                    Spacer(Modifier.width(12.dp))
                    Text(counted(real.size, "channel"), color = Riggy.Dim, fontSize = 14.sp)
                }
                Spacer(Modifier.height(10.dp))
                Row(Modifier.fillMaxSize()) {
                    CategoryColumn(vm, "live:groups", vm.liveShelves, vm.liveGroup, "live:group", Modifier.width(if (wide) 226.dp else 130.dp).fillMaxHeight(), favourites = vm.favouriteChannels) { vm.liveGroup = it }
                    Spacer(Modifier.width(12.dp))
                    if (channels.isEmpty()) {
                        MessageState("Nothing here yet", "Press the heart beside a channel, or Menu (≡) on your remote, to keep it here.", Modifier.weight(1f), icon = sectionIcon(Section.FAVOURITES))
                    } else if (remote) {
                        LogoList(
                            vm, channels, roll, "live:ch", now, vm.playback.current?.ref, mixed, Modifier.weight(1.15f).fillMaxHeight().padding(start = 4.dp, end = 8.dp, top = 4.dp),
                            QuickKeys({ i -> vm.playChannel(channels[i], real) }, onMenu = { i -> vm.toggleFavourite(channels[i]) }, onOrder = order(vm, vm.liveGroup, channels))
                        )
                    } else {
                        LazyColumn(
                            state = vm.listState("live:channels:${vm.liveGroup}"),
                            modifier = Modifier.weight(1.15f).fillMaxHeight(),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                            contentPadding = PaddingValues(start = 4.dp, end = 8.dp, top = 4.dp, bottom = 24.dp)
                        ) {
                            items(channels, key = { it.ref.key }, contentType = { Names.isHeading(it.name) }) { ch ->
                                if (Names.isHeading(ch.name)) ListHeading(ch.name)
                                else ChannelRow(vm, ch, now, if (ch === real.first()) "first:LIVE" else "live:ch:${ch.ref.key}", buttons = !wide, onFocus = { shown = ch }, flag = mixed) { vm.playChannel(ch, real) }
                            }
                        }
                    }
                    if (channels.isNotEmpty() && wide && detail != null) {
                        Spacer(Modifier.width(12.dp))
                        ChannelDetail(vm, detail, now, Modifier.weight(1f).fillMaxHeight().padding(bottom = 20.dp), carrier(vm, roll, channels, "live:ch")) { vm.playChannel(detail, real) }
                    }
                }
            }
        }
    }
}

/** Favourites have the order they are put in; all other lists are as the provider has them. */
fun order(vm: AppViewModel, group: String, channels: List<Channel>): ((List<Int>) -> Unit)? =
    if (group == AppViewModel.FAVOURITES) { lines -> vm.sortFavourites(lines.map { channels[it] }) } else null

/** Picks a favourite up in its list, for a button beside it: not every remote has a Menu key. */
@Composable
fun carrier(vm: AppViewModel, roll: Roll, channels: List<Channel>, prefix: String): ((Channel) -> Unit)? {
    if (!LocalRemote.current || vm.liveGroup != AppViewModel.FAVOURITES || channels.size < 2) return null
    return { c -> roll.pickUp(channels.indexOfFirst { it.ref.key == c.ref.key }, channels.size); vm.focus.request("$prefix:${c.ref.key}") }
}

/** What's on the chosen channel, with its actions: press right from the list to reach them. */
@Composable
private fun ChannelDetail(vm: AppViewModel, ch: Channel, now: Long, modifier: Modifier, carry: ((Channel) -> Unit)?, onPlay: () -> Unit) {
    val (cur, _) = vm.nowNext(ch, now)
    val use24 = vm.settings.use24h
    val later = remember(ch, vm.epg, now) { vm.programmesFor(ch).filter { it.start > now }.take(4) }
    val fav = vm.isFavourite(ch.ref)
    Column(modifier.background(Riggy.Panel, RoundedCornerShape(20.dp)).verticalScroll(rememberScrollState()).padding(18.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Artwork(ch.logo, ch.name, Modifier.size(width = 72.dp, height = 50.dp).clip(RoundedCornerShape(10.dp)), contentScale = androidx.compose.ui.layout.ContentScale.Fit)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                ChannelTitle(ch.name, 16.5.sp, weight = FontWeight.Bold, tag = false, lines = 2)
                GroupLine(ch.group, Modifier.padding(top = 2.dp))
            }
        }
        Spacer(Modifier.height(14.dp))
        if (cur != null) {
            Text(cur.title, color = Color.White, fontSize = 20.sp, lineHeight = 24.sp, fontWeight = FontWeight.ExtraBold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text("${formatClock(cur.start, use24)} – ${formatClock(cur.stop, use24)}", color = Riggy.AccentBright, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(7.dp))
            ProgressLine(cur.progressAt(now), Modifier.fillMaxWidth())
            val about = remember(cur) { vm.about(cur) }
            if (about.isNotBlank()) {
                Spacer(Modifier.height(9.dp))
                Text(about, color = Riggy.Muted, fontSize = 13.sp, lineHeight = 18.sp, maxLines = 4, overflow = TextOverflow.Ellipsis)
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
            if (carry != null) RoundIconButton(Icons.Filled.SwapVert, "Move it in the list", focusKey = "live:detail:move", size = 40.dp) { carry(ch) }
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
fun ChannelRow(vm: AppViewModel, ch: Channel, now: Long, focusKey: String, buttons: Boolean = true, onFocus: () -> Unit = {}, number: Int = 0, flag: Boolean = false, onPlay: () -> Unit) {
    val cur = vm.nowNext(ch, now).first
    val fav = vm.isFavourite(ch.ref)
    val playing = ch.ref.same(vm.playback.current?.ref)
    Row(
        Modifier
            .fillMaxWidth()
            .menuOrHold(vm) { vm.toggleFavourite(ch) },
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
                        ChannelTitle(ch.name, 14.5.sp, Modifier.weight(1f, fill = false), flag = flag, lines = 2)
                        if (fav) { Spacer(Modifier.width(6.dp)); Icon(Icons.Filled.Favorite, "Favourite", tint = Riggy.AccentBright, modifier = Modifier.size(12.dp)) }
                    }
                    Text(cur?.title ?: Tidy.group(ch.group).title, color = Riggy.Dim, fontSize = 12.5.sp, lineHeight = 17.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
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
        val all = remember(lib) { lib.channels.filter { it.hasCatchup && !Names.isHeading(it.name) } }
        if (all.isEmpty()) {
            MessageState("No catch-up in this playlist", "Your provider doesn't keep recordings for these channels.", icon = sectionIcon(Section.CATCHUP)) {
                TvButton("Go to Live TV", { vm.go(Section.LIVE, focusContent = true) }, focusKey = "first:CATCHUP", style = ButtonStyle.Primary)
            }
            return@WithLiveLibrary
        }
        val channels = remember(all, vm.catchupGroup) { if (vm.catchupGroup == AppViewModel.ALL) all else all.filter { it.isIn(vm.catchupGroup) } }
        Column(Modifier.fillMaxSize()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ScreenTitle("Catch-up", Section.CATCHUP)
                Spacer(Modifier.width(12.dp))
                val most = remember(all) { all.maxOf { it.catchupDays } }
                Text("${if (most == 1) "The last day" else "Up to $most days back"}. Pick a channel, then a day, then a programme.", color = Riggy.Dim, fontSize = 14.sp)
            }
            Spacer(Modifier.height(10.dp))
            Row(Modifier.fillMaxSize()) {
                CategoryColumn(vm, "catchup:groups", vm.catchupShelves, vm.catchupGroup, "catchup:group", Modifier.width(categoryWidth()).fillMaxHeight(), allIcon = Icons.Outlined.Replay) { vm.catchupGroup = it }
                Spacer(Modifier.width(12.dp))
                if (LocalRemote.current) KeeperField(vm, channels, vm.catchupGroup == AppViewModel.ALL, vm.field("catchup:${vm.catchupGroup}"), "catchup:ch", "first:CATCHUP", Modifier.weight(1f).fillMaxHeight()) { vm.openCatchup(it) }
                else LazyVerticalGrid(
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
                                    ChannelTitle(ch.name, 14.5.sp, flag = vm.catchupGroup == AppViewModel.ALL, lines = 2, tag = false)
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Text("Last ${ch.catchupDays} day" + if (ch.catchupDays == 1) "" else "s", color = Riggy.Dim, fontSize = 13.sp, lineHeight = 18.sp)
                                        Tidy.channel(ch.name).mark?.let { PictureTag(it) }
                                    }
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

private const val WINDOW_MS = 3 * 3600_000L

@Composable
fun GuideScreen(vm: AppViewModel) {
    WithLiveLibrary(vm, "first:GUIDE") { lib ->
        val now = rememberNow()
        val remote = LocalRemote.current
        // The hours start at the present each time the page is opened.
        val place = remember(vm.guideGroup) { vm.guidePlace("guide:${vm.guideGroup}").also { it.slot = 0 } }
        val base = (now / SLOT_MS) * SLOT_MS
        val windowStart = base + place.slot * SLOT_MS
        val windowEnd = windowStart + WINDOW_MS
        var focusedProgramme by remember { mutableStateOf<Pair<Channel, Programme?>?>(null) }
        val channels = remember(lib, vm.guideGroup) { vm.channelsIn(vm.guideGroup).filterNot { Names.isHeading(it.name) } }
        var picking by remember { mutableStateOf(false) }
        val ready = vm.epg !is Load.Loading && vm.epg !is Load.Failed
        // Arriving goes straight to what's on now on the first channel.
        LaunchedEffect(vm.focus.pending, channels, ready, picking) {
            if (vm.focus.pending != "first:GUIDE" || picking) return@LaunchedEffect
            val ch = channels.firstOrNull()
            if (ch == null || !ready) { vm.focus.request("guide:groups"); return@LaunchedEffect }
            if (remote) return@LaunchedEffect // it finds its own way
            val p = EpgMatcher.inWindow(vm.programmesFor(ch), windowStart, windowEnd).firstOrNull { it.isOnAt(now) || it.start > now }
            vm.focus.request("guide:${ch.ref.key}:${p?.start ?: "none"}")
        }

        Column(Modifier.fillMaxSize()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                ScreenTitle("TV Guide", Section.GUIDE)
                Spacer(Modifier.width(12.dp))
                val epgState = vm.epg
                Text(
                    when (epgState) {
                        is Load.Ready -> "Guide for ${counted(vm.epgMap.size, "channel")}"
                        is Load.Loading -> "Loading guide…"
                        is Load.Failed -> "Guide unavailable"
                        Load.Idle -> ""
                    },
                    color = Riggy.Dim, fontSize = 13.sp
                )
                Spacer(Modifier.weight(1f))
                TvButton("Earlier", { place.slot = (place.slot - 4).coerceAtLeast(FIRST_SLOT) }, focusKey = "guide:earlier")
                Spacer(Modifier.width(6.dp))
                TvButton("Now", { place.slot = 0 }, focusKey = "guide:now")
                Spacer(Modifier.width(6.dp))
                TvButton("Later", { place.slot = (place.slot + 4).coerceAtMost(LAST_SLOT) }, focusKey = "guide:later")
                Spacer(Modifier.width(6.dp))
                TvButton("Refresh", { vm.ensureEpg(force = true) }, icon = Icons.Filled.Refresh, focusKey = "guide:refresh")
            }
            Spacer(Modifier.height(8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                CategoryButton(vm.guideGroup, "All channels", channels.size, picking, "guide:groups", Modifier.width(300.dp)) {
                    picking = !picking
                    vm.focus.request(if (picking) "guide:g:${vm.guideGroup}" else "first:GUIDE")
                }
                ProgrammeDetail(vm, { focusedProgramme }, vm.settings.use24h, Modifier.weight(1f).height(66.dp))
            }
            Spacer(Modifier.height(6.dp))

            if (picking) {
                CategoryColumn(vm, "guide:groups", vm.liveShelves, vm.guideGroup, "guide:g", Modifier.width(300.dp).fillMaxHeight(), favourites = vm.favouriteChannels) { g ->
                    if (g != vm.guideGroup) vm.forgetPlace("guide:$g")
                    vm.guideGroup = g; picking = false
                    vm.focus.request("first:GUIDE")
                }
                return@Column
            }
            when (val e = vm.epg) {
                is Load.Failed -> MessageState("TV guide unavailable", e.message, isError = true) {
                    TvButton("Try again", { vm.ensureEpg(force = true) }, icon = Icons.Filled.Refresh, focusKey = "guide:retry", style = ButtonStyle.Primary)
                    val p = vm.activePlaylist
                    if (p != null) TvButton("Edit playlist", { vm.push(Screen.EditPlaylist(p.id)) }, icon = Icons.Outlined.Edit)
                }
                is Load.Loading -> LoadingState("Downloading and reading the TV guide. Large guides can take a minute on TV sticks…")
                else -> if (remote) GuideField(vm, channels, place, base, now, Modifier.fillMaxSize(), { ch, prog -> focusedProgramme = ch to prog }) { ch, prog -> openProgramme(vm, ch, prog, channels, now) }
                else GuideGrid(vm, channels, windowStart, windowEnd, now) { ch, prog -> focusedProgramme = ch to prog }
            }
        }
    }
}

/** OK on a programme: watches what's on, or a recording of what has been. */
private fun openProgramme(vm: AppViewModel, ch: Channel, p: Programme?, channels: List<Channel>, now: Long) = when {
    p == null || p.isOnAt(now) -> vm.playChannel(ch, channels)
    p.start > now -> vm.remind(ch, p)
    ch.hasCatchup && Catchup.isWatchable(p, ch.catchupDays, now, trustArchiveFlag = false) -> vm.playCatchup(ch, p)
    else -> vm.show("${p.title} has finished. This channel doesn't offer catch-up for it.")
}

@Composable
private fun ProgrammeDetail(vm: AppViewModel, chosen: () -> Pair<Channel, Programme?>?, use24h: Boolean, modifier: Modifier) {
    val sel = chosen()
    Box(modifier.background(Riggy.Panel, RoundedCornerShape(12.dp)).padding(horizontal = 14.dp, vertical = 8.dp)) {
        if (sel == null) {
            Text("Move through the guide to see programme details. Press OK to watch what's on now or an earlier programme on a catch-up channel, or to be reminded of a later one.", color = Riggy.Muted, fontSize = 14.sp)
        } else {
            val (ch, p) = sel
            Row(verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) {
                Text(
                    if (p != null) "${p.title}   ${formatClock(p.start, use24h)} – ${formatClock(p.stop, use24h)}" else Tidy.channel(ch.name).title,
                    color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis
                )
                Text(
                    if (p != null) "${Tidy.channel(ch.name).title}. ${remember(p) { vm.about(p) }}" else "No guide information for this channel",
                    color = Riggy.Muted, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis
                )
            }
                // What OK does with it, when it hasn't begun.
                if (p != null && p.start > rememberNow()) {
                    val set = vm.isReminded(ch, p)
                    Spacer(Modifier.width(14.dp))
                    Icon(if (set) Icons.Filled.Notifications else Icons.Outlined.Notifications, contentDescription = null, tint = if (set) Riggy.AccentBright else Riggy.Dim, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(6.dp))
                    Text(if (set) "Reminder set" else "OK to be reminded", color = if (set) Color.White else Riggy.Dim, fontSize = 13.sp)
                }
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
        // The line of the present runs behind the programmes, so it never crosses their names; each one
        // that is on carries it on inside.
        if (now in windowStart until windowEnd) {
            Box(Modifier.offset(x = channelColumn + 11.dp + stripWidth * ((now - windowStart) / span), y = 21.dp).width(2.dp).fillMaxHeight().background(Riggy.AccentBright))
        }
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
                            Text(Tidy.channel(ch.name).title, color = Color.White, fontSize = 13.sp, lineHeight = 16.sp, fontWeight = FontWeight.Medium, maxLines = 2, overflow = TextOverflow.Ellipsis)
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
                                        gone = if (onNow) stripWidth * ((now - from) / span) else null,
                                        reminded = vm.isReminded(ch, p),
                                        onFocus = { onFocus(ch, p) },
                                        onClick = { openProgramme(vm, ch, p, channels, now) }
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun GuideCell(title: String, onNow: Boolean, modifier: Modifier, key: String, gone: Dp? = null, reminded: Boolean = false, onFocus: () -> Unit, onClick: () -> Unit) {
    TvSurface(
        onClick = onClick, focusKey = key,
        modifier = modifier.onFocusChanged { if (it.isFocused) onFocus() },
        shape = RoundedCornerShape(8.dp),
        color = if (onNow) Color(0xFF3A0C14) else Riggy.Panel, focusedColor = Riggy.Accent, scaleOnFocus = 1f
    ) { focused ->
        // What has already been shown is lighter.
        Box(if (gone == null) Modifier.fillMaxSize() else Modifier.fillMaxSize().drawBehind {
            val x = gone.toPx()
            drawRect(if (focused) Color(0x24FFFFFF) else Color(0x38E8364C), size = Size(x, size.height))
            drawRect(if (focused) Color(0xCCFFFFFF) else Riggy.AccentBright, Offset(x, 0f), Size(2.dp.toPx(), size.height), alpha = if (focused) 0.55f else 0.7f)
        }) {
            Text(
                title, color = Color.White, fontSize = 13.sp, maxLines = 2, overflow = TextOverflow.Ellipsis,
                fontWeight = if (onNow) FontWeight.SemiBold else FontWeight.Normal,
                modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp)
            )
            if (reminded) Icon(Icons.Filled.Notifications, "Reminder set", tint = Color.White, modifier = Modifier.align(Alignment.BottomEnd).padding(4.dp).size(14.dp))
        }
    }
}
