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
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Search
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
        val groups = remember(lib) { listOf(AppViewModel.ALL) + lib.groups }
        val channels = remember(lib, vm.liveGroup) {
            if (vm.liveGroup == AppViewModel.ALL) lib.channels else lib.channels.filter { it.group == vm.liveGroup }
        }
        Column(Modifier.fillMaxSize()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("Live TV", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                Spacer(Modifier.width(12.dp))
                Text("${channels.size} channels", color = Riggy.Dim, fontSize = 13.sp)
                Spacer(Modifier.weight(1f))
                TvButton("Search", { vm.go(Section.SEARCH, focusContent = true) }, icon = Icons.Outlined.Search, focusKey = "live:search")
                Spacer(Modifier.width(8.dp))
                TvButton("TV Guide", { vm.go(Section.GUIDE, focusContent = true) }, icon = Icons.Outlined.DateRange, focusKey = "live:guide")
            }
            Spacer(Modifier.height(10.dp))
            Row(Modifier.fillMaxSize()) {
                LazyColumn(
                    state = vm.listState("live:groups"),
                    modifier = Modifier.width(200.dp).fillMaxHeight(),
                    verticalArrangement = Arrangement.spacedBy(3.dp),
                    contentPadding = PaddingValues(vertical = 4.dp, horizontal = 4.dp)
                ) {
                    items(groups, key = { "g:$it" }) { g ->
                        GroupPill(g, g == vm.liveGroup, { vm.liveGroup = g }, focusKey = "live:group:$g", modifier = Modifier.fillMaxWidth())
                    }
                }
                Spacer(Modifier.width(12.dp))
                LazyColumn(
                    state = vm.listState("live:channels:${vm.liveGroup}"),
                    modifier = Modifier.weight(1f).fillMaxHeight(),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                    contentPadding = PaddingValues(start = 4.dp, end = 8.dp, top = 4.dp, bottom = 24.dp)
                ) {
                    items(channels, key = { it.ref.key }) { ch ->
                        val first = ch === channels.first()
                        ChannelRow(vm, ch, now, if (first) "first:LIVE" else "live:ch:${ch.ref.key}") { vm.playChannel(ch, channels) }
                    }
                }
            }
        }
    }
}

@Composable
fun ChannelRow(vm: AppViewModel, ch: Channel, now: Long, focusKey: String, onPlay: () -> Unit) {
    val (cur, next) = vm.nowNext(ch, now)
    val fav = vm.isFavourite(ch.ref)
    Row(
        Modifier
            .fillMaxWidth()
            .onPreviewKeyEvent {
                // The Menu (≡) key on Fire TV / Android TV remotes toggles the favourite.
                if (it.type == KeyEventType.KeyDown && it.key == Key.Menu) { vm.toggleFavourite(ch); true } else false
            },
        verticalAlignment = Alignment.CenterVertically
    ) {
        TvSurface(onClick = onPlay, focusKey = focusKey, modifier = Modifier.weight(1f).height(62.dp), scaleOnFocus = 1.02f) { focused ->
            Row(Modifier.fillMaxSize().padding(horizontal = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (ch.number > 0) ch.number.toString() else "", color = Riggy.Dim, fontSize = 12.sp,
                    modifier = Modifier.width(34.dp), maxLines = 1
                )
                Artwork(ch.logo, ch.name, Modifier.size(width = 64.dp, height = 42.dp).clip(RoundedCornerShape(6.dp)), contentScale = androidx.compose.ui.layout.ContentScale.Fit)
                Spacer(Modifier.width(12.dp))
                Column(Modifier.weight(1f)) {
                    Text(ch.name, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (cur != null) {
                        Text(
                            "Now: ${cur.title}" + (if (next != null) "   ·   Next: ${next.title}" else ""),
                            color = if (focused) Color(0xFFDCE6FA) else Riggy.Muted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis
                        )
                        Spacer(Modifier.height(3.dp))
                        ProgressLine(((now - cur.start).toFloat() / (cur.stop - cur.start).coerceAtLeast(1)), Modifier.width(180.dp), height = 3.dp)
                    } else {
                        Text(
                            ch.group + if (ch.hasCatchup) "   ·   Catch-up ${ch.catchupDays} days" else "",
                            color = Riggy.Dim, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        }
        if (ch.hasCatchup) {
            Spacer(Modifier.width(6.dp))
            TvSurface(
                onClick = { vm.openCatchup(ch) }, focusKey = "$focusKey:catchup",
                modifier = Modifier.size(46.dp), shape = RoundedCornerShape(10.dp), color = Color.Transparent
            ) { _ ->
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Icon(Icons.Outlined.History, contentDescription = "Catch up (${ch.catchupDays} days)", tint = Riggy.BlueBright, modifier = Modifier.size(22.dp))
                }
            }
        }
        Spacer(Modifier.width(6.dp))
        TvSurface(
            onClick = { vm.toggleFavourite(ch) }, focusKey = "$focusKey:fav",
            modifier = Modifier.size(46.dp), shape = RoundedCornerShape(10.dp), color = Color.Transparent
        ) { _ ->
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Icon(
                    if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder,
                    contentDescription = if (fav) "Remove from favourites" else "Add to favourites",
                    tint = if (fav) Color(0xFFFF6B8B) else Riggy.Muted, modifier = Modifier.size(22.dp)
                )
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
                Text("TV Guide", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold)
                Spacer(Modifier.width(12.dp))
                val epgState = vm.epg
                Text(
                    when (epgState) {
                        is Load.Ready -> "${epgState.data.programmeCount} programmes · ${vm.epgMap.size} channels matched"
                        is Load.Loading -> "Loading guide…"
                        is Load.Failed -> "Guide unavailable"
                        Load.Idle -> ""
                    },
                    color = Riggy.Dim, fontSize = 12.sp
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
            ProgrammeDetail(focusedProgramme, vm.settings.use24h, Modifier.fillMaxWidth().height(62.dp))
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
            Text("Move through the guide to see programme details. Press OK to watch what's on now, or an earlier programme on a catch-up channel.", color = Riggy.Muted, fontSize = 13.sp)
        } else {
            val (ch, p) = sel
            Column {
                Text(
                    if (p != null) "${p.title}   ${formatClock(p.start, use24h)} – ${formatClock(p.stop, use24h)}" else ch.name,
                    color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis
                )
                Text(
                    if (p != null) "${ch.name}  ·  ${p.description.ifBlank { "No description" }}" else "No guide information for this channel",
                    color = Riggy.Muted, fontSize = 12.sp, maxLines = 2, overflow = TextOverflow.Ellipsis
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
                        formatClock(t, vm.settings.use24h), color = Riggy.Muted, fontSize = 12.sp,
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
                            Text(ch.name, color = Color.White, fontSize = 12.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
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
                    .background(Riggy.Red.copy(alpha = 0.8f))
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
        color = if (onNow) Color(0xFF1B2B52) else Riggy.Panel, focusedColor = Riggy.Blue, scaleOnFocus = 1f
    ) { _ ->
        Text(
            title, color = Color.White, fontSize = 12.sp, maxLines = 2, overflow = TextOverflow.Ellipsis,
            fontWeight = if (onNow) FontWeight.SemiBold else FontWeight.Normal,
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 6.dp)
        )
    }
}
