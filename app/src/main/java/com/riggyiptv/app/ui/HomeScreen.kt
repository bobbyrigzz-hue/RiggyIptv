@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.Favourite
import com.riggyiptv.app.core.WatchEntry
import java.util.Calendar

/** Home: carry on with one press, then your channels, then rows of what you watch. */
@Composable
fun HomeScreen(vm: AppViewModel, compact: Boolean) {
    val now = rememberNow()
    val live = (vm.live as? Load.Ready)?.data?.channels.orEmpty()
    val recentChannels = vm.history.filter { it.ref.kind == ContentKind.LIVE }
    val carryOn = vm.history.filter { it.ref.kind != ContentKind.LIVE && it.progress > 0.01f && it.progress < 0.95f }
    // Before anything has been watched, the first few channels of the playlist stand in.
    val mine = (recentChannels + live.take(12).map { WatchEntry(it.ref, it.name, it.group, it.logo) }).distinctBy { it.ref.key }.take(6)
    val spotlight = listOfNotNull(carryOn.firstOrNull(), recentChannels.firstOrNull()).maxByOrNull { it.updatedAt }
        ?: vm.favourites.firstOrNull { it.ref.kind == ContentKind.LIVE }?.let { WatchEntry(it.ref, it.title, it.group, it.image) }
        ?: mine.firstOrNull()

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 28.dp)) {
        Row(Modifier.fillMaxWidth().height(50.dp), verticalAlignment = Alignment.CenterVertically) {
            ScreenTitle(greeting(), Section.HOME)
            Spacer(Modifier.weight(1f))
            VpnPill(vm)
            Spacer(Modifier.width(16.dp))
            Clock(vm.settings.use24h)
        }
        Spacer(Modifier.height(10.dp))
        when {
            vm.activePlaylist == null -> Welcome(vm)
            compact -> {
                Spotlight(vm, spotlight, now, Modifier.fillMaxWidth().height(200.dp))
                Spacer(Modifier.height(14.dp))
                ChannelGrid(vm, mine, now, 2, Modifier.fillMaxWidth())
            }
            else -> Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                Spotlight(vm, spotlight, now, Modifier.weight(1.05f).height(236.dp))
                ChannelGrid(vm, mine, now, 2, Modifier.weight(1f).height(236.dp))
            }
        }
        if (carryOn.isNotEmpty()) {
            HomeRow("Continue watching")
            LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), contentPadding = ROW) {
                items(carryOn.take(20), key = { it.ref.key }) { RecentCard(vm, it) }
            }
        }
        if (vm.favourites.isNotEmpty()) {
            HomeRow("Favourites")
            LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), contentPadding = ROW) {
                items(vm.favourites.take(20), key = { it.ref.key }) { HomeFavourite(vm, it) }
            }
        }
        val films = (vm.movies as? Load.Ready)?.data?.movies.orEmpty()
        if (films.isNotEmpty()) {
            HomeRow("Films to try")
            LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), contentPadding = ROW) {
                items(films.take(20), key = { it.ref.key }) { m ->
                    PosterCard(m.name, m.year, m.poster, "home:film:${m.ref.key}", false, Modifier.width(118.dp)) { vm.push(Screen.MovieDetail(m)) }
                }
            }
        }
    }
}

private val ROW = PaddingValues(horizontal = 4.dp, vertical = 8.dp)

@Composable
private fun HomeRow(title: String) {
    Spacer(Modifier.height(16.dp))
    Text(title, color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.Bold)
}

private fun greeting(): String = when (Calendar.getInstance().get(Calendar.HOUR_OF_DAY)) {
    in 5..11 -> "Good morning"
    in 12..17 -> "Good afternoon"
    else -> "Good evening"
}

@Composable
private fun Welcome(vm: AppViewModel) {
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).speedBackdrop().padding(34.dp)) {
        Text("Your TV, films and series\nin one place", color = Color.White, fontSize = 34.sp, lineHeight = 40.sp, fontWeight = FontWeight.Black)
        Spacer(Modifier.height(10.dp))
        Text(
            "Add the login or M3U link from your TV provider, here or from your phone, and everything appears on this page.",
            color = Color.White.copy(alpha = 0.88f), fontSize = 16.sp, modifier = Modifier.widthIn(max = 480.dp)
        )
        Spacer(Modifier.height(20.dp))
        TvButton("Add a playlist", { vm.push(Screen.EditPlaylist(null)) }, focusKey = "first:HOME", style = ButtonStyle.Light)
    }
}

/** What to carry on with, one press away. Live channels show the programme that's on now. */
@Composable
private fun Spotlight(vm: AppViewModel, entry: WatchEntry?, now: Long, modifier: Modifier) {
    if (entry == null) {
        val failed = vm.live as? Load.Failed
        Box(modifier.clip(RoundedCornerShape(24.dp)).speedBackdrop().padding(26.dp), contentAlignment = Alignment.CenterStart) {
            if (failed != null) Column {
                Text("Couldn't load your playlist", color = Color.White, fontSize = 20.sp, fontWeight = FontWeight.Bold)
                Text(failed.message, color = Color.White, fontSize = 14.sp, maxLines = 3, overflow = TextOverflow.Ellipsis)
                Spacer(Modifier.height(12.dp))
                TvButton("Try again", { vm.retryLive() }, focusKey = "first:HOME", style = ButtonStyle.Light)
            } else Row(verticalAlignment = Alignment.CenterVertically) {
                CircularProgressIndicator(color = Color.White, strokeWidth = 3.dp, modifier = Modifier.size(30.dp))
                Spacer(Modifier.width(14.dp))
                Text("Loading your channels…", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
            }
        }
        return
    }
    val live = entry.ref.kind == ContentKind.LIVE
    val on = if (live) vm.channelByRef(entry.ref)?.let { vm.nowNext(it, now).first } else null
    TvSurface(
        onClick = { vm.playEntry(entry) }, focusKey = "first:HOME", modifier = modifier, shape = RoundedCornerShape(24.dp),
        color = Riggy.Accent, focusedColor = Riggy.Accent, scaleOnFocus = 1.015f, idleBorder = Color.Transparent
    ) { _ ->
        Box(Modifier.fillMaxSize().speedBackdrop())
        if (!live && entry.image.isNotBlank()) {
            // Film artwork on the right, melting into the red.
            Artwork(
                entry.image, "", Modifier.align(Alignment.CenterEnd).fillMaxHeight().fillMaxWidth(0.55f)
                    .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                    .drawWithContent {
                        drawContent()
                        drawRect(Brush.horizontalGradient(0f to Color.Transparent, 0.75f to Color.Black), blendMode = BlendMode.DstIn)
                    }
            )
        }
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.35f to Color.Transparent, 1f to Color(0x73000000))))
        if (live) {
            Artwork(
                entry.image, entry.title, Modifier.padding(20.dp).size(width = 84.dp, height = 56.dp).clip(RoundedCornerShape(12.dp)),
                contentScale = ContentScale.Fit, placeholder = Brush.linearGradient(listOf(Color(0x59000000), Color(0x59000000)))
            )
        }
        Tag(if (live) "LIVE" else "CONTINUE", Modifier.align(Alignment.TopEnd).padding(20.dp), Color(0x80000000))
        Column(Modifier.align(Alignment.BottomStart).padding(22.dp)) {
            Text(on?.title ?: entry.title, color = Color.White, fontSize = 25.sp, lineHeight = 29.sp, fontWeight = FontWeight.Black, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(if (on != null) entry.title else entry.subtitle, color = Color.White.copy(alpha = 0.88f), fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Spacer(Modifier.height(12.dp))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Row(
                    Modifier.background(Color.White, RoundedCornerShape(22.dp)).padding(start = 13.dp, end = 19.dp, top = 8.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(Icons.Filled.PlayArrow, null, tint = Color(0xFFA30A20), modifier = Modifier.size(21.dp))
                    Spacer(Modifier.width(5.dp))
                    Text(if (live) "Watch" else "Resume", color = Color(0xFFA30A20), fontSize = 15.sp, fontWeight = FontWeight.Bold)
                }
                val f = on?.progressAt(now) ?: entry.progress
                if (f > 0f) { Spacer(Modifier.width(16.dp)); ProgressLine(f, Modifier.weight(1f), color = Color.White) }
            }
        }
    }
}

@Composable
private fun ChannelGrid(vm: AppViewModel, mine: List<WatchEntry>, now: Long, columns: Int, modifier: Modifier) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(10.dp)) {
        for (row in mine.chunked(columns)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for (e in row) {
                    val on = vm.channelByRef(e.ref)?.let { vm.nowNext(it, now).first }
                    TvSurface(
                        onClick = { vm.playEntry(e) }, focusKey = "home:ch:${e.ref.key}", modifier = Modifier.weight(1f).height(72.dp),
                        shape = RoundedCornerShape(18.dp), scaleOnFocus = 1.03f
                    ) { _ ->
                        Row(Modifier.fillMaxSize().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                            Artwork(e.image, e.title, Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Fit)
                            Spacer(Modifier.width(11.dp))
                            Column(Modifier.weight(1f)) {
                                Text(e.title, color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(on?.title ?: e.subtitle.ifBlank { "Live" }, color = Riggy.Dim, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                if (on != null) { Spacer(Modifier.height(5.dp)); ProgressLine(on.progressAt(now), Modifier.fillMaxWidth(), height = 3.dp) }
                            }
                        }
                    }
                }
                repeat(columns - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

@Composable
private fun HomeFavourite(vm: AppViewModel, f: Favourite) {
    val live = f.ref.kind == ContentKind.LIVE
    // Channels and films share one height, so a mixed row lines up.
    TvSurface(onClick = { vm.playFavourite(f) }, focusKey = "home:fav:${f.ref.key}", modifier = Modifier.width(118.dp), shape = RoundedCornerShape(12.dp), scaleOnFocus = 1.05f) { _ ->
        Column {
            Box(Modifier.fillMaxWidth().height(148.dp).background(Riggy.Panel2), contentAlignment = Alignment.Center) {
                Artwork(f.image, f.title, if (live) Modifier.size(78.dp).clip(RoundedCornerShape(16.dp)) else Modifier.fillMaxSize(), contentScale = if (live) ContentScale.Fit else ContentScale.Crop)
            }
            Text(f.title, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 9.dp, vertical = 8.dp))
        }
    }
}

@Composable
fun Tag(text: String, modifier: Modifier = Modifier, color: Color = Riggy.Accent) {
    Text(text, color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.ExtraBold, maxLines = 1, modifier = modifier.background(color, RoundedCornerShape(8.dp)).padding(horizontal = 9.dp, vertical = 4.dp))
}

@Composable
fun RecentCard(vm: AppViewModel, entry: WatchEntry, focusKey: String = "home:recent:${entry.ref.key}", width: Int = 196) {
    TvSurface(
        onClick = { vm.playEntry(entry) },
        focusKey = focusKey,
        modifier = Modifier.width(width.dp).height(112.dp),
        shape = RoundedCornerShape(14.dp)
    ) { _ ->
        // Channels and recordings only have a logo, which must not be cropped like film artwork.
        val live = entry.ref.kind == ContentKind.LIVE || entry.ref.kind == ContentKind.CATCHUP
        Box(Modifier.fillMaxSize()) {
            Artwork(entry.image, if (live) "" else entry.title, if (live) Modifier.padding(start = 11.dp, top = 10.dp).size(width = 60.dp, height = 40.dp) else Modifier.fillMaxSize(), contentScale = if (live) ContentScale.Fit else ContentScale.Crop,
                placeholder = Brush.linearGradient(if (live) listOf(Color.Transparent, Color.Transparent) else listOf(Riggy.Panel2, Color(0xFF3A1A20))))
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xE6080304)))))
            Column(Modifier.align(Alignment.BottomStart).padding(horizontal = 11.dp, vertical = 9.dp)) {
                Text(entry.title, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (entry.subtitle.isNotBlank()) Text(entry.subtitle, color = Riggy.Muted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (entry.durationMs > 0) {
                    Spacer(Modifier.height(5.dp))
                    ProgressLine(entry.progress, Modifier.fillMaxWidth())
                }
            }
        }
    }
}
