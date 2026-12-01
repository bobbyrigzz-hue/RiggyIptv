@file:Suppress("DEPRECATION")

package com.riggyiptv.app.player

import android.view.ViewGroup
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Forward10
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Replay10
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.History
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import com.riggyiptv.app.ui.AppViewModel
import com.riggyiptv.app.ui.ButtonStyle
import com.riggyiptv.app.ui.ProgressLine
import com.riggyiptv.app.ui.Riggy
import com.riggyiptv.app.ui.TvButton
import com.riggyiptv.app.ui.formatClock
import com.riggyiptv.app.ui.formatDuration
import kotlinx.coroutines.delay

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

    // Back hides the controls first; the app-level handler then closes the player.
    BackHandler(enabled = controls && ui.error == null) { controls = false }

    LaunchedEffect(item.ref.key) { infoVisible = true; infoTick++ }
    LaunchedEffect(infoTick) {
        if (infoVisible) { delay(4_500); infoVisible = false }
    }
    LaunchedEffect(controls, activity, ui.playing) {
        if (controls && ui.playing) { delay(6_000); controls = false }
    }
    LaunchedEffect(controls, ui.error) {
        delay(60)
        runCatching {
            when {
                ui.error != null -> retryFocus.requestFocus()
                controls -> playFocus.requestFocus()
                else -> rootFocus.requestFocus()
            }
        }
    }

    fun showInfo() { infoVisible = true; infoTick++ }

    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .focusRequester(rootFocus)
            .onPreviewKeyEvent { ev ->
                if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                activity++
                val live = item.isLive
                when (ev.key) {
                    Key.MediaPlayPause, Key.MediaPlay, Key.MediaPause -> { pb.togglePlay(); return@onPreviewKeyEvent true }
                    Key.MediaFastForward -> { pb.seekBy(30_000); return@onPreviewKeyEvent true }
                    Key.MediaRewind -> { pb.seekBy(-10_000); return@onPreviewKeyEvent true }
                    Key.ChannelUp, Key.MediaNext -> { pb.step(1); showInfo(); return@onPreviewKeyEvent true }
                    Key.ChannelDown, Key.MediaPrevious -> { pb.step(-1); showInfo(); return@onPreviewKeyEvent true }
                    Key.Menu -> {
                        vm.toggleFavourite(item.ref, item.title, item.image, item.subtitle)
                        return@onPreviewKeyEvent true
                    }
                }
                if (controls || ui.error != null) return@onPreviewKeyEvent false // let the buttons take the keys
                when (ev.key) {
                    Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> { controls = true; true }
                    Key.DirectionUp -> { if (live) { pb.step(-1); showInfo() } else controls = true; true }
                    Key.DirectionDown -> { if (live) { pb.step(1); showInfo() } else controls = true; true }
                    Key.DirectionLeft -> { if (live) showInfo() else { pb.seekBy(-10_000); showInfo() }; true }
                    Key.DirectionRight -> { if (live) showInfo() else { pb.seekBy(10_000); showInfo() }; true }
                    else -> false
                }
            }
            .focusable()
    ) {
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    layoutParams = ViewGroup.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                    useController = false
                    isFocusable = false
                    isFocusableInTouchMode = false
                    descendantFocusability = ViewGroup.FOCUS_BLOCK_DESCENDANTS
                    keepScreenOn = true
                    resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                    setShowBuffering(PlayerView.SHOW_BUFFERING_NEVER)
                    setOnClickListener { controls = !controls }
                    player = pb.player()
                }
            },
            update = { it.player = pb.player() },
            onRelease = { it.player = null },
            modifier = Modifier.fillMaxSize()
        )

        if (ui.buffering && ui.error == null) {
            CircularProgressIndicator(color = Color.White, strokeWidth = 3.dp, modifier = Modifier.align(Alignment.Center).size(52.dp))
        }

        ui.notice?.let { n ->
            Text(
                n, color = Color.White, fontSize = 15.sp,
                modifier = Modifier.align(Alignment.TopCenter).padding(top = 28.dp)
                    .background(Color(0xCC0B1224), RoundedCornerShape(10.dp)).padding(horizontal = 16.dp, vertical = 8.dp)
            )
        }

        val error = ui.error
        if (error != null) {
            Column(
                Modifier.align(Alignment.Center).widthIn(max = 560.dp)
                    .background(Color(0xEE0B1224), RoundedCornerShape(16.dp)).padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text("Can't play ${item.title}", color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                Spacer(Modifier.height(8.dp))
                Text(error, color = Riggy.Muted, fontSize = 15.sp, textAlign = TextAlign.Center)
                Spacer(Modifier.height(16.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    TvButton("Try again", { pb.retry() }, icon = Icons.Filled.Refresh, style = ButtonStyle.Primary, modifier = Modifier.focusRequester(retryFocus))
                    if (item.isLive && pb.queue.size > 1) TvButton("Next channel", { pb.step(1); showInfo() }, icon = Icons.Filled.SkipNext)
                    TvButton("Close", { vm.closePlayer() }, icon = Icons.Outlined.Close)
                }
            }
        }

        AnimatedVisibility(
            visible = (controls || infoVisible) && error == null,
            enter = fadeIn(), exit = fadeOut(),
            modifier = Modifier.align(Alignment.BottomCenter)
        ) {
            ControlsOverlay(vm, item, ui, interactive = controls, playFocus = playFocus, onAction = { activity++ })
        }
    }
}

@Composable
private fun ControlsOverlay(
    vm: AppViewModel,
    item: PlayItem,
    ui: PlayerUi,
    interactive: Boolean,
    playFocus: FocusRequester,
    onAction: () -> Unit
) {
    val pb = vm.playback
    val channel = if (item.isLive) vm.channelByRef(item.ref) else null
    val (now, next) = if (channel != null) vm.nowNext(channel) else (null to null)
    val fav = vm.isFavourite(item.ref)
    Column(
        Modifier
            .fillMaxWidth()
            .background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xE6040812), Color(0xF2040812))))
            .padding(start = 40.dp, end = 40.dp, top = 60.dp, bottom = 28.dp)
    ) {
        Row(verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(1f)) {
                if (item.isLive && pb.queue.size > 1) {
                    Text("${pb.index + 1} / ${pb.queue.size}", color = Riggy.BlueBright, fontSize = 14.sp, fontWeight = FontWeight.Bold)
                }
                Text(item.title, color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (item.subtitle.isNotBlank()) Text(item.subtitle, color = Riggy.Muted, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            if (item.isLive) {
                Text(
                    if (interactive) "▲ ▼  change channel     ≡  favourite" else "▲ ▼  change channel     OK  controls",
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
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                if (pb.queue.size > 1) {
                    TvButton(if (item.isLive) "Previous" else "Previous episode", { onAction(); pb.step(-1) }, icon = Icons.Filled.SkipPrevious, enabled = pb.canStepPrevious)
                }
                if (!item.isLive) TvButton("−10s", { onAction(); pb.seekBy(-10_000) }, icon = Icons.Filled.Replay10)
                TvButton(
                    if (ui.playing) "Pause" else "Play", { onAction(); pb.togglePlay() },
                    icon = if (ui.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                    style = ButtonStyle.Primary, modifier = Modifier.focusRequester(playFocus)
                )
                if (!item.isLive) TvButton("+10s", { onAction(); pb.seekBy(10_000) }, icon = Icons.Filled.Forward10)
                if (pb.queue.size > 1) {
                    TvButton(if (item.isLive) "Next" else "Next episode", { onAction(); pb.step(1) }, icon = Icons.Filled.SkipNext, enabled = pb.canStepNext)
                }
                if (channel != null && channel.hasCatchup) {
                    if (now != null) TvButton("From start", { onAction(); vm.playCatchup(channel, now) }, icon = Icons.Filled.Replay10)
                    TvButton("Catch up", { vm.closePlayer(); vm.openCatchup(channel) }, icon = Icons.Outlined.History)
                }
                TvButton(
                    if (fav) "Favourite" else "Add favourite",
                    { onAction(); vm.toggleFavourite(item.ref, item.title, item.image, item.subtitle) },
                    icon = if (fav) Icons.Filled.Favorite else Icons.Outlined.FavoriteBorder
                )
                TvButton("Close", { vm.closePlayer() }, icon = Icons.Outlined.Close)
            }
        }
    }
}
