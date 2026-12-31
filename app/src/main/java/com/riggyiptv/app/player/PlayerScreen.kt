@file:Suppress("DEPRECATION")

package com.riggyiptv.app.player

import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material.icons.filled.FastForward
import androidx.compose.material.icons.filled.FastRewind
import androidx.compose.material.icons.outlined.AspectRatio
import androidx.compose.material.icons.outlined.Audiotrack
import androidx.compose.material.icons.outlined.Bedtime
import androidx.compose.material.icons.outlined.List
import androidx.compose.material.icons.outlined.NetworkCheck
import androidx.compose.material.icons.outlined.PictureInPictureAlt
import androidx.compose.material.icons.outlined.Subtitles
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.ui.CategoryColumn
import com.riggyiptv.app.ui.ChannelList
import com.riggyiptv.app.ui.LocalRemote
import com.riggyiptv.app.ui.QuickKeys
import com.riggyiptv.app.ui.Roll
import com.riggyiptv.app.ui.ChannelRow
import com.riggyiptv.app.ui.ChannelTitle
import com.riggyiptv.app.ui.Faces
import com.riggyiptv.app.ui.GroupLine
import com.riggyiptv.app.ui.ListHeading
import com.riggyiptv.app.ui.Load
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.HighQuality
import androidx.compose.material.icons.outlined.Speed
import androidx.compose.material.icons.outlined.SyncAlt
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.History
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.lipsText
import com.riggyiptv.app.ui.AppViewModel
import com.riggyiptv.app.ui.ButtonStyle
import com.riggyiptv.app.ui.ProgressLine
import com.riggyiptv.app.ui.Riggy
import com.riggyiptv.app.ui.TvButton
import com.riggyiptv.app.ui.formatClock
import com.riggyiptv.app.ui.shownName
import com.riggyiptv.app.ui.formatDuration
import com.riggyiptv.app.ui.order
import kotlinx.coroutines.delay

/** Everything over the picture while it fills the screen. The picture itself is under this (see Picture.kt). */
@Composable
fun PlayerScreen(vm: AppViewModel) {
    val pb = vm.playback
    val item = pb.current ?: return
    val ui = pb.ui
    var controls by remember { mutableStateOf(false) }
    var infoTick by remember { mutableIntStateOf(0) }
    var infoVisible by remember { mutableStateOf(true) }
    var activity by remember { mutableIntStateOf(0) }
    val rootFocus = remember { FocusRequester() }
    val playFocus = remember { FocusRequester() }
    val retryFocus = remember { FocusRequester() }
    val nextFocus = remember { FocusRequester() }
    /** Whether the remote is here. */
    val remote = remember { booleanArrayOf(false) }
    /** Which it was put on last: the picture, the controls, the button of the error or that of the next episode. */
    val at = remember { intArrayOf(-1) }
    /** Counts how often it was nowhere: what it was on went away, or can't be pressed any more. */
    var lost by remember { mutableIntStateOf(0) }
    DisposableEffect(remote) { onDispose { vm.anyPace(remote, false) } }

    var channels by remember { mutableStateOf(false) }
    /** Words and lips are being brought together: for this channel alone, or for everything. */
    var lips by remember { mutableStateOf(false) }
    var lipsAll by remember { mutableStateOf(false) }

    // Back hides the channel list or the controls first; the app-level handler then closes the player.
    // What comes after this episode, in its last seconds.
    val coming = pb.upNext?.takeIf { ui.error == null && !channels && !lips }
    // Another version of the channel, when this one is too much for the line or the TV. The remote stays with the picture: only OK is for it.
    val better = if (item.isLive && ui.error == null && !controls && !channels && !lips) vm.betterOne else null
    BackHandler(enabled = better != null && ui.blind == null) { pb.putUp() }
    BackHandler(enabled = lips || channels || (controls && ui.error == null) || coming != null) { if (lips) lips = false else { if (coming != null && !controls) pb.stay(); channels = false; controls = false } }

    LaunchedEffect(item.ref.key, ui.error != null) { lips = false }
    LaunchedEffect(item.ref.key) { infoVisible = true; infoTick++ }
    LaunchedEffect(infoTick) {
        if (infoVisible) { delay(4_500); infoVisible = false }
    }
    LaunchedEffect(controls, activity, ui.playing) {
        if (controls && ui.playing) { delay(6_000); controls = false }
    }
    // With the list open somebody is looking for another channel: what's wrong with this one can wait.
    val failed = ui.error != null && !channels
    val spot = if (failed) 2 else if (controls) 1 else if (coming != null) 3 else 0
    LaunchedEffect(spot, channels, lost) {
        if (channels) {
            // The list asks for it itself when it opens. If there's nothing in it to be on, the picture takes it back.
            at[0] = -1
            delay(500)
            if (!remote[0]) { vm.focus.request("panel:ch:${item.ref.key}"); delay(700) }
            if (!remote[0]) channels = false
            return@LaunchedEffect
        }
        delay(20)
        // The page behind keeps its place but not the remote, and what is fading away may still have it, and would take it
        // along: this asks until the right one has it.
        for (i in 0 until 50) {
            if (remote[0] && at[0] == spot) break
            runCatching { (when (spot) { 1 -> playFocus; 2 -> retryFocus; 3 -> nextFocus; else -> rootFocus }).requestFocus() }
            if (at[0] == spot) break
            delay(40)
        }
    }

    fun showInfo() { infoVisible = true; infoTick++ }

    Box(
        Modifier
            .fillMaxSize()
            .pointerInput(Unit) { detectTapGestures { controls = !controls } }
            .focusRequester(rootFocus)
            .onFocusChanged {
                remote[0] = it.hasFocus
                if (it.isFocused) at[0] = 0
                if (!it.hasFocus) lost++
                vm.anyPace(remote, it.isFocused)
            }
            .onPreviewKeyEvent { ev ->
                if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                activity++
                val live = item.isLive
                when (ev.key) {
                    Key.MediaPlayPause, Key.MediaPlay, Key.MediaPause -> { pb.togglePlay(); return@onPreviewKeyEvent true }
                    Key.MediaFastForward -> { pb.seekBy(pb.skipForwardMs * held(ev)); showInfo(); return@onPreviewKeyEvent true }
                    Key.MediaRewind -> { pb.seekBy(-pb.skipBackMs * held(ev)); showInfo(); return@onPreviewKeyEvent true }
                    Key.ChannelUp, Key.MediaNext -> { pb.step(1); showInfo(); return@onPreviewKeyEvent true }
                    Key.ChannelDown, Key.MediaPrevious -> { pb.step(-1); showInfo(); return@onPreviewKeyEvent true }
                    Key.LastChannel -> { vm.lastChannel(); return@onPreviewKeyEvent true }
                    // In the list of channels it's for the one the remote is on.
                    Key.Menu -> if (!channels) {
                        if (ev.nativeKeyEvent.repeatCount == 0) vm.toggleFavourite(item.ref, item.title, item.image, item.subtitle)
                        return@onPreviewKeyEvent true
                    }
                }
                if (lips) {
                    val held = ev.nativeKeyEvent.repeatCount
                    val by = if (held < 8) 50 else 100
                    when (ev.key) {
                        Key.DirectionLeft -> vm.moveSound(-by, lipsAll)
                        Key.DirectionRight -> vm.moveSound(by, lipsAll)
                        Key.DirectionUp, Key.DirectionDown -> if (held == 0) lipsAll = !lipsAll
                        Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> if (held == 0) lips = false
                        else -> return@onPreviewKeyEvent false
                    }
                    return@onPreviewKeyEvent true
                }
                if (channels || controls || ui.error != null || coming != null) return@onPreviewKeyEvent false // let the buttons take the keys
                if (better != null && (ev.key == Key.DirectionCenter || ev.key == Key.Enter || ev.key == Key.NumPadEnter)) { if (ev.nativeKeyEvent.repeatCount == 0) vm.play(better); return@onPreviewKeyEvent true }
                when (ev.key) {
                    // The Classic box: OK for the channel list, right for the controls.
                    Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> { if (live && vm.classic) channels = true else controls = true; true }
                    Key.DirectionUp -> { if (live) { pb.step(-1); showInfo() } else controls = true; true }
                    Key.DirectionDown -> { if (live) { pb.step(1); showInfo() } else controls = true; true }
                    Key.DirectionLeft -> { if (live) channels = true else { pb.seekBy(-pb.skipBackMs * held(ev)); showInfo() }; true }
                    Key.DirectionRight -> { if (live) { if (vm.classic) controls = true else showInfo() } else { pb.seekBy(pb.skipForwardMs * held(ev)); showInfo() }; true }
                    else -> false
                }
            }
            .focusable()
    ) {
        if (vm.inPictureInPicture) return@Box

        if (ui.buffering && ui.error == null) {
            Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally) {
                CircularProgressIndicator(color = Color.White, strokeWidth = 3.dp, modifier = Modifier.size(52.dp))
                if (ui.providerBusy) {
                    Spacer(Modifier.height(12.dp))
                    Text("Waiting for your provider…", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }

        if (ui.blind != null && ui.error == null && !ui.buffering) Text(
            ui.blind, color = Color.White, fontSize = 16.sp, lineHeight = 23.sp, textAlign = TextAlign.Center,
            modifier = Modifier.align(Alignment.Center).widthIn(max = 460.dp)
        )

        ui.notice?.let { n ->
            Text(
                n, color = Color.White, fontSize = 15.sp,
                modifier = Modifier.align(Alignment.TopCenter).padding(top = 28.dp)
                    .background(Color(0xCC1B0C0F), RoundedCornerShape(10.dp)).padding(horizontal = 16.dp, vertical = 8.dp)
            )
        }

        val error = if (channels) null else ui.error
        if (error != null) {
            Column(
                Modifier.align(Alignment.Center).widthIn(max = 560.dp)
                    .background(Color(0xEE1B0C0F), RoundedCornerShape(16.dp)).padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text("Can't play ${shownName(item.ref, item.title)}", color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                Spacer(Modifier.height(8.dp))
                Text(error, color = Riggy.Muted, fontSize = 15.sp, textAlign = TextAlign.Center)
                Spacer(Modifier.height(16.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    TvButton("Try again", { pb.retry() }, icon = Icons.Filled.Refresh, style = ButtonStyle.Primary, modifier = Modifier.onFocusChanged { if (it.isFocused) at[0] = 2 }.focusRequester(retryFocus))
                    if (item.isLive) vm.betterOne?.let { v -> TvButton(if (v.picture.isEmpty()) "Its other version" else "Try it in ${v.picture}", { vm.play(v) }, icon = Icons.Outlined.HighQuality) }
                    if (item.isLive && pb.queue.size > 1) TvButton("Next channel", { pb.step(1); showInfo() }, icon = Icons.Filled.SkipNext)
                    TvButton("Find out why", { vm.findOutWhy() }, icon = Icons.Outlined.NetworkCheck)
                    TvButton("Close", { vm.closePlayer() }, icon = Icons.Outlined.Close)
                }
            }
        }

        AnimatedVisibility(
            visible = (controls || infoVisible) && ui.error == null && !channels && !lips,
            enter = fadeIn(), exit = fadeOut(),
            modifier = Modifier.align(Alignment.BottomCenter)
        ) {
            ControlsOverlay(vm, item, ui, interactive = controls, play = Modifier.onFocusChanged { if (it.isFocused) at[0] = 1 }.focusRequester(playFocus), onAction = { activity++ }, onChannels = { controls = false; channels = true }, onLips = { controls = false; infoVisible = false; lipsAll = false; lips = true })
        }
        if (lips) LipsCard(vm, item, lipsAll, { vm.moveSound(it, lipsAll) }, { lipsAll = !lipsAll }, { lips = false }, Modifier.align(Alignment.BottomCenter).padding(bottom = 44.dp))
        if (coming != null) pb.nextEpisode?.let { n ->
            NextCard(vm, n, coming, Modifier.align(Alignment.BottomEnd).padding(end = 40.dp, bottom = if (controls) 236.dp else if (infoVisible) 124.dp else 36.dp), Modifier.onFocusChanged { if (it.isFocused) at[0] = 3 }.focusRequester(nextFocus))
        }
        if (better != null) BetterCard(better, ui.blind != null, { vm.play(better) }, { pb.putUp() }, Modifier.align(Alignment.BottomEnd).padding(end = 40.dp, bottom = if (infoVisible) 150.dp else 36.dp))
        if (vm.showsDetails && ui.error == null && !channels) DetailsCard(pb, Modifier.align(Alignment.TopStart).padding(28.dp))
        AnimatedVisibility(visible = channels && item.isLive, enter = slideInHorizontally { -it }, exit = slideOutHorizontally { -it }) {
            ChannelPanel(vm, item) { channels = false; showInfo() }
        }
    }
}

@Composable
private fun ControlsOverlay(
    vm: AppViewModel,
    item: PlayItem,
    ui: PlayerUi,
    interactive: Boolean,
    play: Modifier,
    onAction: () -> Unit,
    onChannels: () -> Unit,
    onLips: () -> Unit
) {
    val pb = vm.playback
    val channel = remember(item.ref, vm.live) { if (item.isLive) vm.channelByRef(item.ref) else null }
    val (now, next) = if (channel != null) vm.nowNext(channel) else (null to null)
    val fav = vm.isFavourite(item.ref)
    Column(
        Modifier
            .fillMaxWidth()
            .background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xE6050405), Color(0xF2050405))))
            .padding(start = 40.dp, end = 40.dp, top = 60.dp, bottom = 28.dp)
    ) {
        val box = vm.classic && item.isLive
        Row(verticalAlignment = Alignment.Bottom) {
            if (box && (channel?.number ?: 0) > 0) { com.riggyiptv.app.ui.MetalNumber("${channel?.number}", 52.sp); Spacer(Modifier.width(20.dp)) }
            Column(Modifier.weight(1f)) {
                if (item.isLive && !box) {
                    Text("LIVE   ${pb.index + 1} / ${pb.queue.size}", color = Riggy.AccentBright, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                }
                if (item.isLive) {
                    ChannelTitle(item.title, 25.sp, weight = FontWeight.Bold, wide = true)
                    if (item.subtitle.isNotBlank()) GroupLine(item.subtitle, colour = Riggy.Muted, size = 15.sp)
                } else {
                    Text(shownName(item.ref, item.title), color = Color.White, fontSize = 25.sp, lineHeight = 32.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (item.subtitle.isNotBlank()) Text(item.subtitle.replace("  ·  ", ", "), color = Riggy.Muted, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            if (item.isLive) {
                Text(
                    if (interactive) "≡  favourite" else if (box) "▲ ▼  change channel     OK  channels     ▶  controls" else "▲ ▼  change channel     ◀  channels     OK  controls",
                    color = Riggy.Dim, fontSize = 13.sp
                )
            }
        }
        Spacer(Modifier.height(10.dp))
        if (item.isLive) {
            if (now != null) {
                val use24 = vm.settings.use24h
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Now", color = Riggy.Green, fontSize = 14.sp, fontWeight = FontWeight.Bold, modifier = Modifier.width(48.dp))
                    Text("${now.title}   ${formatClock(now.start, use24)} – ${formatClock(now.stop, use24)}", color = Color.White, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                ProgressLine(
                    ((System.currentTimeMillis() - now.start).toFloat() / (now.stop - now.start).coerceAtLeast(1)),
                    Modifier.fillMaxWidth().padding(vertical = 6.dp)
                )
                if (next != null) {
                    Row {
                        Text("Next", color = Riggy.Muted, fontSize = 14.sp, fontWeight = FontWeight.Bold, modifier = Modifier.width(48.dp))
                        Text("${next.title}   ${formatClock(next.start, use24)}", color = Riggy.Muted, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            } else {
                Text("No programme information", color = Riggy.Dim, fontSize = 14.sp)
            }
        } else if (ui.durationMs > 0) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(formatDuration(ui.positionMs), color = Color.White, fontSize = 14.sp)
                Spacer(Modifier.width(12.dp))
                ProgressLine(ui.positionMs.toFloat() / ui.durationMs, Modifier.weight(1f), height = 5.dp)
                Spacer(Modifier.width(12.dp))
                Text(formatDuration(ui.durationMs), color = Riggy.Muted, fontSize = 14.sp)
            }
        }
        if (interactive) {
            Spacer(Modifier.height(14.dp))
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(4.dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                if (pb.queue.size > 1) {
                    TvButton(if (item.isLive) "Previous" else "Previous episode", { onAction(); pb.step(-1) }, icon = Icons.Filled.SkipPrevious, enabled = pb.canStepPrevious)
                }
                if (pb.canSeek) TvButton(if (pb.isCatchup) "−1 min" else "−10s", { onAction(); pb.seekBy(-pb.skipBackMs) }, icon = Icons.Filled.FastRewind)
                TvButton(
                    if (ui.playing) "Pause" else "Play", { onAction(); pb.togglePlay() },
                    icon = if (ui.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                    style = ButtonStyle.Primary, modifier = play
                )
                if (pb.canSeek) TvButton(if (pb.isCatchup) "+1 min" else "+30s", { onAction(); pb.seekBy(pb.skipForwardMs) }, icon = Icons.Filled.FastForward)
                if (pb.queue.size > 1) {
                    TvButton(if (item.isLive) "Next" else "Next episode", { onAction(); pb.step(1) }, icon = Icons.Filled.SkipNext, enabled = pb.canStepNext)
                }
                if (item.isLive) TvButton("Channels", onChannels, icon = Icons.Outlined.List)
                if (item.isLive && vm.before != null) TvButton("Last channel", { onAction(); vm.lastChannel() }, icon = Icons.Filled.Replay)
                if (item.isLive && vm.versions.size > 1) TvButton("Quality: ${vm.version?.called ?: vm.versions[0].called}", { onAction(); vm.nextVersion() }, icon = Icons.Outlined.HighQuality)
                if (pb.subtitleTracks.isNotEmpty()) TvButton("Subtitles", { onAction(); pb.nextSubtitle() }, icon = Icons.Outlined.Subtitles)
                if (pb.audioTracks.size > 1) TvButton("Sound", { onAction(); pb.nextAudio() }, icon = Icons.Outlined.Audiotrack)
                if (channel != null && channel.hasCatchup) {
                    if (now != null) TvButton("Start over", { onAction(); vm.playCatchup(channel, now) }, icon = Icons.Filled.Refresh)
                    TvButton("Catch-up", { vm.closePlayer(); vm.openCatchup(channel) }, icon = Icons.Outlined.History)
                }
                TvButton(
                    if (fav) "Favourite" else "Add favourite",
                    { onAction(); vm.toggleFavourite(item.ref, item.title, item.image, item.subtitle) },
                    icon = if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder
                )
                TvButton("Picture size", { onAction(); vm.nextPictureSize() }, icon = Icons.Outlined.AspectRatio)
                if (!item.isLive) TvButton(if (pb.speed == 1f) "Speed" else "Speed ${Playback.times(pb.speed)}", { onAction(); pb.nextSpeed() }, icon = Icons.Outlined.Speed)
                TvButton(if (pb.sleepAt == 0L) "Sleep timer" else "Sleep in ${(pb.sleepAt - android.os.SystemClock.elapsedRealtime() + 59_000L) / 60_000L} min", { onAction(); pb.nextSleep() }, icon = Icons.Outlined.Bedtime)
                TvButton(vm.soundMoved.let { if (it == 0) "Lip sync" else "Sound ${lipsText(it)}" }, onLips, icon = Icons.Outlined.SyncAlt)
                TvButton("Details", { onAction(); vm.showsDetails = !vm.showsDetails }, icon = Icons.Outlined.Info)
                TvButton("Mini player", { vm.shrinkPlayer() }, icon = Icons.Outlined.PictureInPictureAlt)
                TvButton("Close", { vm.closePlayer() }, icon = Icons.Outlined.Close)
            }
        }
    }
}

/** The sound a little sooner or later, until words and lips are together. Left and right move it at once, so that one can see it. */
@Composable
private fun LipsCard(vm: AppViewModel, item: PlayItem, everything: Boolean, move: (Int) -> Unit, change: () -> Unit, done: () -> Unit, modifier: Modifier) {
    val shape = RoundedCornerShape(20.dp)
    val sum = vm.soundMoved
    Column(
        modifier.width(560.dp).background(Color(0xF0140A0C), shape).border(1.dp, Riggy.Metal, shape).padding(horizontal = 24.dp, vertical = 18.dp),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(18.dp)) {
            Arrow("◀") { move(-50) }
            Text(if (sum == 0) "Sound as it comes" else "Sound ${lipsText(sum)}", color = Color.White, fontSize = 22.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center, modifier = Modifier.width(330.dp), maxLines = 1)
            Arrow("▶") { move(50) }
        }
        Text("You hear it before the lips move: ▶     After they've moved: ◀", color = Riggy.Muted, fontSize = 15.sp)
        val name = when (item.ref.kind) { com.riggyiptv.app.core.ContentKind.MOVIE -> "this film"; com.riggyiptv.app.core.ContentKind.EPISODE -> "this series"; else -> "this channel" }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("▲▼", color = Riggy.Dim, fontSize = 14.sp)
            for ((label, on) in listOf("Only for $name" to !everything, "For everything" to everything)) Text(
                label, color = if (on) Color.White else Riggy.Dim, fontSize = 15.sp, fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                modifier = Modifier.background(if (on) Riggy.Accent.copy(alpha = 0.55f) else Color.Transparent, RoundedCornerShape(50)).pointerInput(everything) { detectTapGestures { if (!on) change() } }.padding(horizontal = 14.dp, vertical = 6.dp)
            )
            Spacer(Modifier.width(14.dp))
            Text("OK  done", color = Riggy.Dim, fontSize = 14.sp, modifier = Modifier.pointerInput(Unit) { detectTapGestures { done() } })
        }
    }
}

@Composable
private fun Arrow(sign: String, act: () -> Unit) {
    Box(Modifier.size(46.dp).background(Color(0x26FFFFFF), CircleShape).pointerInput(Unit) { detectTapGestures { act() } }, contentAlignment = Alignment.Center) { Text(sign, color = Color.White, fontSize = 17.sp) }
}

/** The channel has a lighter picture too, for a line or a TV that can't manage this one. */
@Composable
private fun BetterCard(v: com.riggyiptv.app.core.ChannelVersion, blind: Boolean, take: () -> Unit, leave: () -> Unit, modifier: Modifier) {
    val shape = RoundedCornerShape(18.dp)
    Column(
        modifier.widthIn(max = 470.dp).background(Color(0xF0140A0C), shape).border(1.dp, Riggy.Metal, shape).padding(horizontal = 20.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text(if (blind) "There's another version of this channel" else "This channel keeps stopping", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Bold)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(18.dp)) {
            Row(
                Modifier.background(Riggy.Accent, RoundedCornerShape(50)).pointerInput(v) { detectTapGestures { take() } }.padding(horizontal = 16.dp, vertical = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Text("OK", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
                Text(if (v.picture.isEmpty()) "Watch the lighter one" else "Watch in ${v.picture}", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            }
            if (!blind) Text("Back  stay with this one", color = Riggy.Muted, fontSize = 14.sp, modifier = Modifier.pointerInput(Unit) { detectTapGestures { leave() } })
        }
    }
}

/** The next episode, and how long until it begins by itself. */
@Composable
private fun NextCard(vm: AppViewModel, next: PlayItem, seconds: Int, modifier: Modifier, first: Modifier) {
    val shape = RoundedCornerShape(18.dp)
    Row(
        modifier.width(452.dp).background(Color(0xF0140A0C), shape).border(1.dp, Riggy.Metal, shape).padding(14.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        Box(Modifier.width(144.dp).height(84.dp).clip(RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
            com.riggyiptv.app.ui.Artwork(next.image, next.title, Modifier.fillMaxSize())
            Box(Modifier.size(44.dp).background(Color(0x99000000), CircleShape), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(progress = { seconds / 20f }, color = Riggy.AccentBright, trackColor = Color(0x40FFFFFF), strokeWidth = 3.dp, modifier = Modifier.fillMaxSize().padding(2.dp))
                Text("$seconds", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
            }
        }
        Column(Modifier.weight(1f)) {
            Text("Next episode", color = Riggy.Dim, fontSize = 13.sp)
            Text(next.title, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(10.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TvButton("Play now", { vm.playback.step(1) }, style = ButtonStyle.Primary, modifier = first)
                TvButton("Not now", { vm.playback.stay() })
            }
        }
    }
}

/** Holding the button skips further the longer it's held. */
private fun held(ev: androidx.compose.ui.input.key.KeyEvent): Long = when (ev.nativeKeyEvent.repeatCount) {
    in 0..5 -> 1L
    in 6..20 -> 3L
    else -> 6L
}

/** Categories and channels down the left while the channel keeps playing. */
@Composable
private fun ChannelPanel(vm: AppViewModel, item: PlayItem, onClose: () -> Unit) {
    val lib = (vm.live as? Load.Ready)?.data
    val here = remember(lib, item.ref) { lib?.channels?.firstOrNull { it.ref.same(item.ref) } }
    var group by remember { mutableStateOf(vm.liveGroup.takeIf { g -> g == AppViewModel.ALL || here?.isIn(g) == true || (g == AppViewModel.FAVOURITES && vm.isFavourite(item.ref)) } ?: here?.group ?: AppViewModel.ALL) }
    val list = remember(lib, group, vm.favourites) { vm.channelsIn(group) }
    val now = System.currentTimeMillis()
    val state = rememberLazyListState()
    val first = remember { group }
    val remote = LocalRemote.current
    LaunchedEffect(group) {
        // It opens at the channel that's on; another category starts at its top.
        if (remote) { if (group == first) vm.focus.request("panel:ch:${item.ref.key}"); return@LaunchedEffect }
        if (group != first) { state.scrollToItem(0); return@LaunchedEffect }
        val i = list.indexOfFirst { it.ref.same(item.ref) }.coerceAtLeast(0)
        state.scrollToItem((i - 3).coerceAtLeast(0))
        list.getOrNull(i)?.let { vm.focus.request("panel:${it.ref.key}") }
    }
    Row(Modifier.fillMaxHeight().background(Color(0xF012080A)).padding(start = 14.dp, top = 18.dp, end = 10.dp)) {
        CategoryColumn(vm, "panel:groups", vm.liveShelves, group, "panel:g", Modifier.width(220.dp).fillMaxHeight(), favourites = vm.favouriteChannels) { group = it }
        if (remote) {
            val roll = remember(group) { Roll() }
            ChannelList(
                vm, list, roll, "panel:ch", now, item.ref, false, vm.classic, Modifier.width(376.dp).fillMaxHeight().padding(start = 8.dp, top = 4.dp, end = 4.dp),
                QuickKeys({ i -> val ch = list[i]; if (ch.ref.key != item.ref.key) vm.playChannel(ch, list.filterNot { Names.isHeading(it.name) }); onClose() }, onMenu = { i -> vm.toggleFavourite(list[i]) }, onOrder = order(vm, group, list))
            )
            return@Row
        }
        LazyColumn(Modifier.width(330.dp).fillMaxHeight(), state = state, verticalArrangement = Arrangement.spacedBy(3.dp), contentPadding = PaddingValues(start = 8.dp, end = 4.dp, top = 4.dp, bottom = 24.dp)) {
            items(list, key = { it.ref.key }, contentType = { Names.isHeading(it.name) }) { ch ->
                if (Names.isHeading(ch.name)) ListHeading(ch.name)
                else ChannelRow(vm, ch, now, "panel:${ch.ref.key}", buttons = false, number = if (vm.classic) ch.number else 0) { if (ch.ref.key != item.ref.key) vm.playChannel(ch, list.filterNot { Names.isHeading(it.name) }); onClose() }
            }
        }
    }
}
