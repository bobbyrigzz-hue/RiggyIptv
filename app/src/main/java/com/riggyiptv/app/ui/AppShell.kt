@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import android.app.Activity
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.VerifiedUser
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.History
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material.icons.outlined.List
import androidx.compose.material.icons.outlined.LiveTv
import androidx.compose.material.icons.outlined.Movie
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material.icons.outlined.VideoLibrary
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.data.VpnStatus
import com.riggyiptv.app.player.PlayerScreen
import kotlinx.coroutines.delay
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private val railSections = listOf(
    Section.HOME, Section.LIVE, Section.MOVIES, Section.SERIES, Section.GUIDE,
    Section.FAVOURITES, Section.RECENT, Section.PLAYLISTS, Section.VPN, Section.SETTINGS
)

fun sectionIcon(s: Section): ImageVector = when (s) {
    Section.HOME -> Icons.Outlined.Home
    Section.LIVE -> Icons.Outlined.LiveTv
    Section.MOVIES -> Icons.Outlined.Movie
    Section.SERIES -> Icons.Outlined.VideoLibrary
    Section.GUIDE -> Icons.Outlined.DateRange
    Section.FAVOURITES -> Icons.Outlined.FavoriteBorder
    Section.RECENT -> Icons.Outlined.History
    Section.PLAYLISTS -> Icons.Outlined.List
    Section.VPN -> Icons.Outlined.Shield
    Section.SETTINGS -> Icons.Outlined.Settings
    Section.SEARCH -> Icons.Outlined.Search
}

@Composable
fun RiggyApp(vm: AppViewModel) {
    val context = LocalContext.current
    BackHandler(enabled = true) {
        if (!vm.back()) (context as? Activity)?.finish()
    }
    CompositionLocalProvider(LocalFocusMemory provides vm.focus) {
        RiggyTheme {
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Riggy.Bg, Riggy.BgDeep)))) {
                // While the player is open the menus are removed from composition so the remote can't
                // move focus behind the video. Scroll positions and focus are restored on close.
                if (vm.playback.isOpen) {
                    PlayerScreen(vm)
                } else {
                    BoxWithConstraints(Modifier.fillMaxSize()) {
                        val compact = maxWidth < 720.dp
                        Shell(vm, compact)
                    }
                }
                MessageBanner(vm, Modifier.align(Alignment.BottomCenter))
            }
        }
    }
}

@Composable
private fun Shell(vm: AppViewModel, compact: Boolean) {
    val navRequesters = remember { Section.entries.associateWith { FocusRequester() } }
    var contentHasFocus by remember { mutableStateOf(false) }
    var anyFocus by remember { mutableStateOf(false) }
    val screen = vm.screen
    val playerOpen = vm.playback.isOpen

    // Safety net for remote control use: if nothing is focused shortly after a screen change,
    // put focus on the current section in the menu so the D-pad never "goes dead".
    LaunchedEffect(screen, playerOpen, vm.focus.pending, anyFocus) {
        if (anyFocus) return@LaunchedEffect
        delay(700)
        if (!playerOpen && !anyFocus) {
            vm.focus.pending = null
            runCatching { navRequesters.getValue(screen.section.takeIf { it in railSections } ?: Section.HOME).requestFocus() }
        }
    }

    Column(
        Modifier
            .fillMaxSize()
            .onFocusChanged { anyFocus = it.hasFocus }
            .padding(start = if (compact) 8.dp else 20.dp, end = if (compact) 8.dp else 24.dp, top = 14.dp, bottom = 12.dp)
    ) {
        Header(vm, compact)
        Spacer(Modifier.height(12.dp))
        Row(Modifier.fillMaxSize()) {
            NavRail(vm, compact, navRequesters)
            Spacer(Modifier.width(if (compact) 8.dp else 18.dp))
            Box(
                Modifier
                    .fillMaxSize()
                    .onFocusChanged { contentHasFocus = it.hasFocus }
            ) {
                when (val s = screen) {
                    is Screen.Top -> when (s.s) {
                        Section.HOME -> HomeScreen(vm)
                        Section.LIVE -> LiveScreen(vm)
                        Section.MOVIES -> MoviesScreen(vm)
                        Section.SERIES -> SeriesScreen(vm)
                        Section.GUIDE -> GuideScreen(vm)
                        Section.FAVOURITES -> FavouritesScreen(vm)
                        Section.RECENT -> RecentScreen(vm)
                        Section.PLAYLISTS -> PlaylistsScreen(vm)
                        Section.VPN -> VpnScreen(vm)
                        Section.SETTINGS -> SettingsScreen(vm)
                        Section.SEARCH -> SearchScreen(vm)
                    }
                    is Screen.MovieDetail -> MovieDetailScreen(vm, s.movie)
                    is Screen.SeriesDetail -> SeriesDetailScreen(vm, s.series)
                    is Screen.EditPlaylist -> EditPlaylistScreen(vm, s.playlistId)
                    is Screen.Catchup -> CatchupScreen(vm, s.channel)
                }
            }
        }
    }
}

// ---------- header ----------

@Composable
private fun Header(vm: AppViewModel, compact: Boolean) {
    Row(Modifier.fillMaxWidth().height(58.dp), verticalAlignment = Alignment.CenterVertically) {
        Logo(if (compact) 20.sp else 26.sp)
        Spacer(Modifier.weight(1f))
        if (!compact) {
            VpnPill(vm)
            Spacer(Modifier.width(18.dp))
            Clock(vm.settings.use24h)
            Spacer(Modifier.width(18.dp))
        }
        RoundIconButton(Icons.Outlined.Search, "Search", focusKey = "header:search") { vm.go(Section.SEARCH, focusContent = true) }
        Spacer(Modifier.width(10.dp))
        RoundIconButton(Icons.Outlined.Settings, "Settings", focusKey = "header:settings") { vm.go(Section.SETTINGS, focusContent = true) }
    }
}

/** The RiggyIPTV wordmark: a TV glyph, "Riggy" in white and "IPTV" in blue with a swoosh underneath. */
@Composable
fun Logo(size: TextUnit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Canvas(Modifier.size((size.value * 1.45f).dp)) {
            val w = this.size.width
            val h = this.size.height
            val stroke = w * 0.09f
            drawLine(Color.White, Offset(w * 0.35f, h * 0.05f), Offset(w * 0.5f, h * 0.2f), stroke, StrokeCap.Round)
            drawLine(Color.White, Offset(w * 0.65f, h * 0.05f), Offset(w * 0.5f, h * 0.2f), stroke, StrokeCap.Round)
            drawRoundRect(
                Color.White, topLeft = Offset(stroke / 2, h * 0.22f),
                size = androidx.compose.ui.geometry.Size(w - stroke, h * 0.74f),
                cornerRadius = androidx.compose.ui.geometry.CornerRadius(w * 0.14f), style = Stroke(stroke)
            )
            val path = androidx.compose.ui.graphics.Path().apply {
                moveTo(w * 0.41f, h * 0.42f); lineTo(w * 0.41f, h * 0.78f); lineTo(w * 0.68f, h * 0.6f); close()
            }
            drawPath(path, Color.White)
        }
        Spacer(Modifier.width(8.dp))
        Column {
            Text(
                buildAnnotatedString {
                    withStyle(SpanStyle(color = Color.White)) { append("Riggy") }
                    withStyle(SpanStyle(color = Riggy.BlueBright, fontStyle = FontStyle.Italic)) { append("IPTV") }
                },
                fontSize = size, fontWeight = FontWeight.Black
            )
            Canvas(Modifier.width((size.value * 4.2f).dp).height(5.dp)) {
                val w = this.size.width
                val path = androidx.compose.ui.graphics.Path().apply {
                    moveTo(w * 0.3f, 0f)
                    quadraticBezierTo(w * 0.62f, this@Canvas.size.height * 1.6f, w * 0.98f, 0f)
                }
                drawPath(path, Riggy.Blue, style = Stroke(width = 3f, cap = StrokeCap.Round))
            }
        }
    }
}

@Composable
private fun VpnPill(vm: AppViewModel) {
    val status = vm.vpn.status
    val (label, detail, color) = when (status) {
        VpnStatus.ROUTED -> Triple("VPN: Active", "This app is using a VPN", Riggy.Green)
        VpnStatus.RUNNING_NOT_ROUTED -> Triple("VPN: Not for this app", "Check split tunnelling", Riggy.Amber)
        VpnStatus.NONE -> Triple("VPN: Off", "No VPN detected", Riggy.Muted)
        VpnStatus.UNKNOWN -> Triple("VPN: Unknown", "Status unavailable", Riggy.Muted)
    }
    TvSurface(
        onClick = { vm.go(Section.VPN, focusContent = true) }, focusKey = "header:vpn",
        shape = RoundedCornerShape(16.dp), color = Color(0xFF0D1424), scaleOnFocus = 1.03f, idleBorder = Color(0xFF323C52),
        modifier = Modifier.widthIn(min = 200.dp)
    ) { _ ->
        Row(Modifier.padding(horizontal = 14.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(
                if (status == VpnStatus.ROUTED) Icons.Filled.VerifiedUser else Icons.Outlined.Shield,
                contentDescription = null, tint = color, modifier = Modifier.size(24.dp)
            )
            Spacer(Modifier.width(10.dp))
            Column {
                Text(label, color = color, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, lineHeight = 16.sp, maxLines = 1)
                Text(detail, color = Riggy.Muted, fontSize = 11.sp, lineHeight = 14.sp, maxLines = 1)
            }
        }
    }
}

@Composable
private fun Clock(use24h: Boolean) {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            now = System.currentTimeMillis()
            delay(15_000)
        }
    }
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(formatClock(now, use24h), color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.Bold)
        Text(SimpleDateFormat("EEE, d MMM", Locale.getDefault()).format(Date(now)), color = Riggy.Muted, fontSize = 12.sp)
    }
}

@Composable
fun RoundIconButton(icon: ImageVector, label: String, focusKey: String? = null, onClick: () -> Unit) {
    TvSurface(onClick = onClick, focusKey = focusKey, shape = CircleShape, color = Color(0xFF0D1424), focusedColor = Color.White, scaleOnFocus = 1.08f, idleBorder = Color(0xFF323C52)) { focused ->
        Box(Modifier.size(44.dp), contentAlignment = Alignment.Center) {
            Icon(icon, contentDescription = label, tint = if (focused) Color(0xFF0A1020) else Color.White, modifier = Modifier.size(22.dp))
        }
    }
}

// ---------- navigation rail ----------

@Composable
private fun NavRail(vm: AppViewModel, compact: Boolean, requesters: Map<Section, FocusRequester>) {
    val current = vm.screen.section
    Column(
        Modifier
            .width(if (compact) 60.dp else 214.dp)
            .fillMaxHeight()
            .background(Brush.horizontalGradient(listOf(Color(0xFF0E1B3A), Color(0xFF0A1226))), RoundedCornerShape(16.dp))
            .verticalScroll(rememberScrollState())
            .padding(8.dp),
        verticalArrangement = Arrangement.spacedBy(3.dp)
    ) {
        for (s in railSections) {
            val selected = s == current
            TvSurface(
                onClick = { if (vm.screen != Screen.Top(s)) vm.go(s) },
                focusKey = "nav:${s.name}",
                modifier = Modifier.fillMaxWidth().focusRequester(requesters.getValue(s)),
                shape = RoundedCornerShape(12.dp),
                brush = if (selected) Brush.horizontalGradient(listOf(Color(0xFF1E7BFF), Color(0xFF3B8EFF))) else null,
                color = Color.Transparent,
                focusedColor = Color(0xFF1A2747),
                scaleOnFocus = 1.02f,
                idleBorder = if (selected) Color(0xFF5AA2FF) else Color.Transparent
            ) { _ ->
                Row(
                    Modifier.padding(horizontal = if (compact) 10.dp else 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Icon(sectionIcon(s), contentDescription = s.label, tint = Color.White, modifier = Modifier.size(23.dp))
                    if (!compact) {
                        Spacer(Modifier.width(13.dp))
                        Text(
                            s.label, color = Color.White, fontSize = 15.sp,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium, maxLines = 1
                        )
                    }
                }
            }
        }
    }
}

// ---------- messages ----------

@Composable
private fun MessageBanner(vm: AppViewModel, modifier: Modifier) {
    val msg = vm.message
    LaunchedEffect(msg?.id) {
        if (msg != null) {
            delay(if (msg.isError) 7_000 else 3_500)
            vm.dismissMessage(msg.id)
        }
    }
    AnimatedVisibility(visible = msg != null, enter = fadeIn(), exit = fadeOut(), modifier = modifier.padding(bottom = 22.dp)) {
        val m = msg ?: return@AnimatedVisibility
        Box(
            Modifier
                .widthIn(max = 640.dp)
                .background(if (m.isError) Color(0xFF3B1219) else Color(0xFF13213F), RoundedCornerShape(12.dp))
                .border(1.dp, if (m.isError) Riggy.Red else Riggy.Blue, RoundedCornerShape(12.dp))
                .padding(horizontal = 18.dp, vertical = 11.dp)
        ) {
            Text(m.text, color = Color.White, fontSize = 14.sp)
        }
    }
}
