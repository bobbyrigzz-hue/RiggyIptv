@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.outlined.List
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.WatchEntry

@Composable
fun HomeScreen(vm: AppViewModel) {
    Column(
        Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(end = 4.dp, bottom = 24.dp)
    ) {
        Hero(vm)
        Spacer(Modifier.height(14.dp))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            val hasPlaylist = vm.playlists.isNotEmpty()
            HomeTile("Live TV", Section.LIVE, Riggy.TileLive, Modifier.weight(1f), if (hasPlaylist) "first:HOME" else "home:tile:LIVE", vm)
            HomeTile("Movies", Section.MOVIES, Riggy.TileMovies, Modifier.weight(1f), "home:tile:MOVIES", vm)
            HomeTile("Series", Section.SERIES, Riggy.TileSeries, Modifier.weight(1f), "home:tile:SERIES", vm)
            HomeTile("TV Guide (EPG)", Section.GUIDE, Riggy.TileGuide, Modifier.weight(1f), "home:tile:GUIDE", vm)
        }

        val recent = vm.history.take(12)
        if (recent.isNotEmpty()) {
            Spacer(Modifier.height(16.dp))
            SectionTitle("Recently Watched")
            LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), contentPadding = PaddingValues(horizontal = 4.dp, vertical = 6.dp)) {
                items(recent, key = { it.ref.key }) { entry -> RecentCard(vm, entry) }
            }
        }

        Spacer(Modifier.height(16.dp))
        SectionTitle("Your Playlists")
        LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), contentPadding = PaddingValues(horizontal = 4.dp, vertical = 6.dp)) {
            items(vm.playlists, key = { it.id }) { p ->
                val active = vm.activePlaylist?.id == p.id
                TvSurface(
                    onClick = { if (!active) vm.selectPlaylist(p); vm.go(Section.LIVE, focusContent = true) },
                    focusKey = "home:pl:${p.id}",
                    modifier = Modifier.width(250.dp).height(64.dp)
                ) { _ ->
                    Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Outlined.List, null, tint = Color.White, modifier = Modifier.size(24.dp))
                        Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Text(p.name, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(p.type.label, color = Riggy.Muted, fontSize = 12.sp)
                        }
                        if (active) Icon(Icons.Filled.CheckCircle, "Active", tint = Riggy.Green, modifier = Modifier.size(22.dp))
                    }
                }
            }
            item(key = "add") {
                TvSurface(
                    onClick = { vm.push(Screen.EditPlaylist(null)) },
                    focusKey = if (vm.playlists.isEmpty()) "first:HOME" else "home:add",
                    modifier = Modifier.width(220.dp).height(64.dp)
                ) { _ ->
                    Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.Add, null, tint = Color.White, modifier = Modifier.size(24.dp))
                        Spacer(Modifier.width(8.dp))
                        Text("Add Playlist", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                    }
                }
            }
        }
    }
}

@Composable
private fun Hero(vm: AppViewModel) {
    val p = vm.activePlaylist
    val l = vm.live
    val status = if (p == null) {
        "No playlist yet. Add one from your provider to start watching. No account or sign-up needed."
    } else when (l) {
        is Load.Loading -> "Loading ${p.name}…"
        is Load.Ready -> "${p.name}  ·  ${l.data.channels.size} live channels"
        is Load.Failed -> "${p.name}: ${l.message}"
        Load.Idle -> p.name
    }
    Box(
        Modifier
            .fillMaxWidth()
            .height(138.dp)
            .clip(RoundedCornerShape(18.dp))
            .background(Riggy.Hero)
    ) {
        LightTrails(Modifier.fillMaxSize())
        Column(Modifier.align(Alignment.CenterStart).padding(start = 28.dp, end = 220.dp)) {
            Text("RiggyIPTV", color = Color.White, fontSize = 40.sp, fontWeight = FontWeight.Black, fontStyle = FontStyle.Italic)
            Text("Your TV. Your playlists. Your choice.", color = Color(0xFFE1E7F5), fontSize = 17.sp)
            Spacer(Modifier.height(8.dp))
            Text(status, color = Riggy.Muted, fontSize = 12.sp, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** Decorative light streaks echoing the design reference. Purely drawn, no image assets. */
@Composable
private fun LightTrails(modifier: Modifier) {
    Canvas(modifier) {
        val w = size.width
        val h = size.height
        val trails = listOf(
            Triple(Color(0xFF59A1FF), 0.0f, 3.2f),
            Triple(Color(0xFFB86CFF), 0.12f, 2.2f),
            Triple(Color(0xFFFF5FA2), 0.24f, 1.6f),
            Triple(Color(0xFF3B5BFF), 0.36f, 4.5f)
        )
        for ((color, shift, width) in trails) {
            val path = Path().apply {
                moveTo(w * 0.42f, h * (1.05f - shift * 0.4f))
                cubicTo(w * 0.62f, h * (0.95f - shift), w * 0.78f, h * (0.25f + shift), w * 1.02f, h * (0.05f + shift * 0.5f))
            }
            drawPath(
                path,
                Brush.horizontalGradient(listOf(color.copy(alpha = 0f), color.copy(alpha = 0.85f), color.copy(alpha = 0.15f)), startX = w * 0.42f, endX = w),
                style = Stroke(width = width * density, cap = StrokeCap.Round)
            )
        }
        drawCircle(
            Brush.radialGradient(listOf(Color(0x664C9AFF), Color.Transparent), center = Offset(w * 0.82f, h * 0.45f), radius = h * 0.9f),
            radius = h * 0.9f, center = Offset(w * 0.82f, h * 0.45f)
        )
    }
}

@Composable
private fun HomeTile(label: String, section: Section, brush: Brush, modifier: Modifier, key: String, vm: AppViewModel) {
    TvSurface(
        onClick = { vm.go(section, focusContent = true) },
        focusKey = key,
        brush = brush,
        modifier = modifier.height(96.dp),
        shape = RoundedCornerShape(14.dp),
        scaleOnFocus = 1.06f
    ) { _ ->
        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            Icon(sectionIcon(section), null, tint = Color.White, modifier = Modifier.size(34.dp))
            Spacer(Modifier.height(6.dp))
            Text(label, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold, maxLines = 1)
        }
    }
}

@Composable
fun RecentCard(vm: AppViewModel, entry: WatchEntry, focusKey: String = "home:recent:${entry.ref.key}", width: Int = 176) {
    TvSurface(
        onClick = { vm.playEntry(entry) },
        focusKey = focusKey,
        modifier = Modifier.width(width.dp).height(100.dp),
        shape = RoundedCornerShape(12.dp)
    ) { _ ->
        Box(Modifier.fillMaxSize()) {
            Artwork(entry.image, entry.title, Modifier.fillMaxSize())
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xE6050A16)))))
            Column(Modifier.align(Alignment.BottomStart).padding(horizontal = 10.dp, vertical = 8.dp)) {
                Text(entry.title, color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (entry.subtitle.isNotBlank()) Text(entry.subtitle, color = Riggy.Muted, fontSize = 11.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (entry.durationMs > 0) {
                    Spacer(Modifier.height(5.dp))
                    ProgressLine(entry.progress, Modifier.fillMaxWidth())
                }
            }
        }
    }
}
