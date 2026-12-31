@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import com.riggyiptv.app.core.Tidy
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.animation.slideInVertically
import android.app.Activity
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Replay
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import com.riggyiptv.app.R
import com.riggyiptv.app.player.MatchedMotion
import com.riggyiptv.app.player.Picture
import com.riggyiptv.app.player.pictureHere
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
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
import androidx.compose.material3.ProvideTextStyle
import androidx.compose.material3.Text
import androidx.compose.material3.Typography
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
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
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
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

/** The opening keeps the system's own thin numerals. */
private val OpeningLetters = Typography().bodyLarge

/** The menu down the left side. Playlists, Recently watched and VPN are inside Settings. */
private val railSections = listOf(
    Section.HOME, Section.SEARCH, Section.LIVE, Section.GUIDE, Section.CATCHUP,
    Section.MOVIES, Section.SERIES, Section.FAVOURITES, Section.SETTINGS
)
private val insideSettings = setOf(Section.PLAYLISTS, Section.VPN, Section.RECENT)
private fun railSection(s: Section) = if (s in insideSettings) Section.SETTINGS else s

fun sectionIcon(s: Section): ImageVector = when (s) {
    Section.HOME -> Icons.Outlined.Home
    Section.LIVE -> Icons.Outlined.LiveTv
    Section.CATCHUP -> Icons.Outlined.Replay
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

/** TVs, sticks and boxes; not phones and tablets. */
private fun usesRemote(context: android.content.Context): Boolean {
    val pm = context.packageManager
    val ui = context.getSystemService(android.content.Context.UI_MODE_SERVICE) as? android.app.UiModeManager
    return ui?.currentModeType == android.content.res.Configuration.UI_MODE_TYPE_TELEVISION || pm.hasSystemFeature("android.software.leanback") ||
        pm.hasSystemFeature("amazon.hardware.fire_tv") || !pm.hasSystemFeature("android.hardware.touchscreen")
}

@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun RiggyApp(vm: AppViewModel) {
    val context = LocalContext.current
    BackHandler(enabled = true) {
        if (!vm.back()) {
            vm.closePlayer()
            (context as? Activity)?.finish()
        }
    }
    val remote = remember { usesRemote(context) }
    CompositionLocalProvider(LocalFocusMemory provides vm.focus, LocalRemote provides remote) {
        RiggyTheme {
            Box(Modifier.fillMaxSize().background(Riggy.Background).onPreviewKeyEvent {
                val code = it.nativeKeyEvent.keyCode
                if (it.type == KeyEventType.KeyDown) { if (it.nativeKeyEvent.repeatCount == 0) vm.handled = 0 }
                else if (code == vm.handled) { vm.handled = 0; return@onPreviewKeyEvent true }
                val digit = when (code) {
                    in android.view.KeyEvent.KEYCODE_0..android.view.KeyEvent.KEYCODE_9 -> code - android.view.KeyEvent.KEYCODE_0
                    in android.view.KeyEvent.KEYCODE_NUMPAD_0..android.view.KeyEvent.KEYCODE_NUMPAD_9 -> code - android.view.KeyEvent.KEYCODE_NUMPAD_0
                    else -> return@onPreviewKeyEvent false
                }
                if (!vm.takesNumbers) return@onPreviewKeyEvent false
                if (it.type == KeyEventType.KeyDown) vm.typeDigit(digit)
                true
            }) {
                // While the player fills the screen the page stays as it is behind it, so that going back takes no time.
                // It isn't drawn, and the remote can't get to it.
                val full = vm.playback.isOpen && !vm.mini
                // Behind the opening the app is ready but not drawn, until the camera flies in.
                val opening = vm.opening
                BoxWithConstraints(Modifier.fillMaxSize()) {
                    val compact = maxWidth < 720.dp
                    Box(
                        Modifier.fillMaxSize()
                            .graphicsLayer { alpha = if (!full && (opening == null || (opening.isLeaving && !opening.isAlone))) 1f else 0f }
                            .then(if (full) Modifier.clearAndSetSemantics { } else Modifier)
                            .onPreviewKeyEvent { full && it.key != Key.Back }
                            .focusProperties { enter = { if (full) FocusRequester.Cancel else FocusRequester.Default } }
                            .focusGroup()
                    ) { Shell(vm, compact, full) }
                    if (LocalRemote.current) MatchedMotion(vm.playback, vm.settings.matchPace, full)
                    if (vm.playback.onScreen != null) Picture(vm.playback, vm.picturePlace, full, vm.settings.picture, vm.settings.words, vm.settings.wordsBoxed) { vm.expandPlayer() }
                    if (full) PlayerScreen(vm)
                    // The Classic box's home and its Live TV page have a place for the picture themselves.
                    val shown = vm.classic && (vm.screen == Screen.Top(Section.HOME) || (vm.screen == Screen.Top(Section.LIVE) && vm.playback.current?.isLive == true))
                    if (vm.playback.isOpen && !full && !shown) MiniPlayer(vm, compact, Modifier.align(Alignment.BottomEnd).padding(18.dp))
                }
                // Made ahead of the first channel, once the opening is over.
                LaunchedEffect(opening == null) { if (opening == null) { vm.openedUp(); delay(1_200); vm.playback.getReady() } }
                TypedNumber(vm, Modifier.align(Alignment.TopEnd).padding(28.dp))
                vm.opening?.let { o -> androidx.compose.runtime.key(o) { ProvideTextStyle(OpeningLetters) { OpeningView(o) } } }
                if (!vm.inPictureInPicture && vm.opening == null) {
                    // On the Classic box's home it stays beside the list, under the clock.
                    if (vm.classic && vm.screen == Screen.Top(Section.HOME) && (!vm.playback.isOpen || vm.mini)) MessageBanner(vm, Modifier.align(Alignment.BottomStart).padding(start = 26.dp), 296.dp, 10.dp)
                    else MessageBanner(vm, Modifier.align(Alignment.BottomCenter))
                    // The page steps back, because the remote isn't on it; a picture that is being watched doesn't.
                    AnimatedVisibility(vm.calling != null && !full, enter = fadeIn(), exit = fadeOut()) { Box(Modifier.fillMaxSize().background(Color(0x8C000000))) }
                    ReminderCard(vm, Modifier.align(Alignment.TopEnd))
                }
            }
        }
    }
}

@Composable
private fun Shell(vm: AppViewModel, compact: Boolean, behind: Boolean) {
    val navRequesters = remember { Section.entries.associateWith { FocusRequester() } }
    var anyFocus by remember { mutableStateOf(false) }
    val screen = vm.screen

    // Safety net for remote control use: if nothing is focused shortly after a screen change,
    // put focus on the current section in the menu so the D-pad never "goes dead".
    LaunchedEffect(screen, vm.focus.pending, anyFocus, behind) {
        if (anyFocus || behind) return@LaunchedEffect
        delay(700)
        if (!anyFocus) {
            vm.focus.pending = null
            if (vm.classic) vm.focus.request("first:" + ((screen as? Screen.Top)?.s?.name ?: screen.key))
            else runCatching { navRequesters.getValue(railSection(screen.section)).requestFocus() }
        }
    }
    // And if that isn't there, or is out of sight: whatever comes first on the page.
    val manager = LocalFocusManager.current
    if (LocalRemote.current) LaunchedEffect(screen, anyFocus, behind) {
        while (!anyFocus && !behind) {
            delay(1_500)
            if (!anyFocus) { vm.focus.pending = null; runCatching { manager.moveFocus(FocusDirection.Next) } }
        }
    }

    Box(Modifier.fillMaxSize().onFocusChanged { anyFocus = it.hasFocus }) {
        // The home of the Classic box has the whole screen to itself.
        val whole = vm.classic && screen == Screen.Top(Section.HOME)
        val edge = remember(vm.classic, compact, whole) {
            if (whole) PageEdge(0.dp, 0.dp, 0.dp)
            else PageEdge(if (vm.classic) (if (compact) 10.dp else 28.dp) else RAIL + if (compact) 10.dp else 22.dp, if (compact) 10.dp else 20.dp, if (compact) 10.dp else 24.dp)
        }
        CompositionLocalProvider(LocalPageEdge provides edge) { Box(Modifier.fillMaxSize().padding(start = edge.left, end = edge.right, top = edge.top)) {
            when (val s = screen) {
                is Screen.Top -> when (s.s) {
                    Section.HOME -> if (vm.classic) BoxHome(vm) else HomeScreen(vm, compact)
                    Section.LIVE -> if (vm.classic) ClassicLive(vm) else LiveScreen(vm)
                    Section.CATCHUP -> CatchupChannelsScreen(vm)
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
                Screen.TownChoice -> TownScreen(vm)
                Screen.CategoryChoice -> {
                    DisposableEffect(Unit) { onDispose { vm.lockAgain() } }
                    PinGate(vm, "first:${s.key}", "What you see") { CategoryChoiceScreen(vm) }
                }
                Screen.LandsChoice -> {
                    DisposableEffect(Unit) { onDispose { vm.lockAgain() } }
                    PinGate(vm, "first:${s.key}", "Your countries") { LandsScreen(vm) }
                }
                Screen.NewPin -> NewPinScreen(vm)
            }
        } }
        if (!vm.classic) SideRail(vm, compact, navRequesters)
    }
}

// ---------- the side menu ----------

private val RAIL = 64.dp

/**
 * A slim strip of icons. Moving onto it with the remote opens it up to show the names, over the page
 * (which doesn't move). Focus always arrives on the section you're in.
 */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
private fun SideRail(vm: AppViewModel, compact: Boolean, requesters: Map<Section, FocusRequester>) {
    val current = railSection(vm.screen.section)
    var open by remember { mutableStateOf(false) }
    val wide = open && !compact
    val width by animateDpAsState(if (wide) 208.dp else RAIL, label = "rail")
    val scroll = rememberScrollState()
    Column(
        Modifier
            .width(width)
            .fillMaxHeight()
            .background(if (wide) Riggy.Rail else Riggy.Rail)
            .drawBehind { drawRect(Color(0x14FFFFFF), Offset(size.width - 1.dp.toPx(), 0f), Size(1.dp.toPx(), size.height)) }
            .onFocusChanged { open = it.hasFocus }
            .focusProperties { enter = { requesters.getValue(current) } }
            .focusGroup()
            .padding(horizontal = 8.dp, vertical = 12.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(start = 5.dp, bottom = 10.dp)) {
            Image(painterResource(R.drawable.logo), contentDescription = null, modifier = Modifier.size(38.dp))
            if (wide) { Spacer(Modifier.width(11.dp)); Wordmark(19.sp) }
        }
        Column(Modifier.weight(1f).verticalScroll(scroll), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (vm.playback.isOpen) {
                RailItem("Now playing", Icons.Filled.PlayArrow, false, wide, "nav:playing", Modifier) { vm.expandPlayer() }
            }
            for (s in railSections) {
                if (s == Section.SETTINGS) Spacer(Modifier.height(8.dp))
                RailItem(s.label, sectionIcon(s), s == current, wide, "nav:${s.name}", Modifier.focusRequester(requesters.getValue(s))) {
                    if (vm.screen != Screen.Top(s)) vm.go(s, focusContent = !compact) else vm.focus.request("first:${s.name}")
                }
            }
        }
    }
}

@Composable
private fun RailItem(label: String, icon: ImageVector, selected: Boolean, wide: Boolean, key: String, modifier: Modifier, onClick: () -> Unit) {
    TvSurface(
        onClick = onClick, focusKey = key, modifier = modifier.fillMaxWidth().height(42.dp), shape = RoundedCornerShape(14.dp),
        brush = if (selected) Riggy.Selected else null, color = Color.Transparent, focusedColor = Riggy.Panel2,
        scaleOnFocus = 1f, idleBorder = Color.Transparent
    ) { focused ->
        Row(Modifier.fillMaxSize().padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            val tint = if (selected || focused) Color.White else Riggy.Dim
            Icon(icon, contentDescription = label, tint = tint, modifier = Modifier.size(23.dp))
            if (wide) {
                Spacer(Modifier.width(14.dp))
                Text(label, color = tint, fontSize = 16.sp, fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium, maxLines = 1)
            }
        }
    }
}

/** "RiggyIPTV" in the brand's leaning letters. */
@Composable
fun Wordmark(size: TextUnit) {
    Text(
        buildAnnotatedString {
            withStyle(SpanStyle(color = Color.White)) { append("Riggy") }
            withStyle(SpanStyle(color = Riggy.AccentBright)) { append("IPTV") }
        },
        fontSize = size, fontFamily = Faces.Mark, fontWeight = FontWeight.Black, fontStyle = FontStyle.Italic, maxLines = 1
    )
}

// ---------- the small player ----------

/** What's playing, in the corner, while you look around. OK opens it; the Menu key (≡) closes it. */
@Composable
private fun MiniPlayer(vm: AppViewModel, compact: Boolean, modifier: Modifier) {
    val item = vm.playback.current ?: return
    val ui = vm.playback.ui
    TvSurface(
        onClick = { vm.expandPlayer() }, focusKey = "mini",
        modifier = modifier
            .width(if (compact) 190.dp else 264.dp).aspectRatio(16f / 9f)
            .onPreviewKeyEvent { if (it.type == KeyEventType.KeyDown && it.key == Key.Menu) { vm.closePlayer(); true } else false },
        shape = RoundedCornerShape(12.dp), color = Color.Transparent, focusedColor = Color.Transparent, idleBorder = Riggy.Accent, scaleOnFocus = 1f
    ) { focused ->
        // The picture is under this window, which only has the words and the edge.
        Box(Modifier.fillMaxSize().pictureHere(vm.picturePlace, 12.dp))
        Column(
            Modifier.align(Alignment.BottomStart).fillMaxWidth()
                .background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xE0050405)))).padding(horizontal = 10.dp, vertical = 7.dp)
        ) {
            val name = shownName(item.ref, item.title)
            Text(if (ui.error != null) "Stopped: $name" else name, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (focused) Text("OK  open     ≡  close", color = Riggy.Muted, fontSize = 11.sp)
        }
        if (compact) {
            Box(Modifier.align(Alignment.TopEnd).padding(4.dp)) { RoundIconButton(Icons.Outlined.Close, "Close", size = 32.dp) { vm.closePlayer() } }
        }
    }
}

// ---------- home header pieces ----------

@Composable
fun VpnPill(vm: AppViewModel) {
    val status = vm.vpn.status
    val (label, color) = when (status) {
        VpnStatus.ROUTED -> "VPN on" to Riggy.Green
        VpnStatus.RUNNING_NOT_ROUTED -> "VPN not used here" to Riggy.Amber
        VpnStatus.NONE -> "No VPN" to Riggy.Amber
        VpnStatus.UNKNOWN -> "VPN unknown" to Riggy.Dim
    }
    TvSurface(
        onClick = { vm.go(Section.VPN, focusContent = true) }, focusKey = "home:vpn", shape = RoundedCornerShape(20.dp),
        color = Riggy.Panel, scaleOnFocus = 1.03f
    ) { _ ->
        Row(Modifier.padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(8.dp).background(color, CircleShape))
            Spacer(Modifier.width(8.dp))
            Text(label, color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
    }
}

@Composable
fun Clock(use24h: Boolean) {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) {
        while (true) {
            now = System.currentTimeMillis()
            delay(15_000)
        }
    }
    Column(horizontalAlignment = Alignment.End) {
        Text(formatClock(now, use24h), color = Color.White, fontSize = 19.sp, fontWeight = FontWeight.Bold)
        Text(SimpleDateFormat("EEE d MMM", Locale.getDefault()).format(Date(now)), color = Riggy.Dim, fontSize = 12.sp)
    }
}

@Composable
fun RoundIconButton(icon: ImageVector, label: String, focusKey: String? = null, size: Dp = 44.dp, onClick: () -> Unit) {
    TvSurface(onClick = onClick, focusKey = focusKey, shape = CircleShape, color = Color(0x99000000), focusedColor = Color.White, scaleOnFocus = 1.08f, idleBorder = Color.Transparent) { focused ->
        Box(Modifier.size(size), contentAlignment = Alignment.Center) {
            Icon(icon, contentDescription = label, tint = if (focused) Riggy.Ink else Color.White, modifier = Modifier.size(size / 2))
        }
    }
}

// ---------- reminders ----------

/**
 * A programme somebody wanted to see begins. It's over whatever is on the screen, and the remote is on its two buttons
 * without leaving the place it was in (see [AppViewModel.answerKey]).
 */
@Composable
private fun ReminderCard(vm: AppViewModel, modifier: Modifier) {
    val r = vm.calling
    var last by remember { mutableStateOf(r) }
    if (r != null) last = r
    AnimatedVisibility(visible = r != null, enter = fadeIn() + slideInVertically { -it / 3 }, exit = fadeOut(), modifier = modifier.padding(top = 24.dp, end = 26.dp, start = 26.dp)) {
        val c = last ?: return@AnimatedVisibility
        val name = Tidy.channel(c.on).title
        Column(
            Modifier.widthIn(max = 430.dp).width(430.dp)
                .background(Color(0xFF1A1012), RoundedCornerShape(20.dp)).border(1.dp, Color(0x40FFFFFF), RoundedCornerShape(20.dp)).padding(18.dp)
                .semantics { liveRegion = LiveRegionMode.Assertive }
        ) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Artwork(c.logo, c.on, Modifier.size(width = 68.dp, height = 50.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Fit)
                Spacer(Modifier.width(14.dp))
                Column(Modifier.weight(1f)) {
                    Text(if (System.currentTimeMillis() < c.start) "Starts at ${formatClock(c.start, vm.settings.use24h)} on $name" else "On now on $name", color = Riggy.Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(c.title, color = Color.White, fontSize = 18.sp, lineHeight = 23.sp, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
                }
            }
            Spacer(Modifier.height(16.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for (yes in listOf(true, false)) {
                    val on = vm.callYes == yes
                    Box(
                        Modifier.weight(1f).height(44.dp)
                            .background(if (yes) Riggy.Accent else Riggy.Panel2, RoundedCornerShape(22.dp))
                            .border(if (on) 3.dp else 1.dp, if (on) Riggy.Focus else Color(0x33FFFFFF), RoundedCornerShape(22.dp))
                            .pointerInput(c) { detectTapGestures { vm.answer(c, yes) } },
                        contentAlignment = Alignment.Center
                    ) { Text(if (yes) "Watch" else "Not now", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold) }
                }
            }
        }
    }
}

// ---------- messages ----------

@Composable
private fun MessageBanner(vm: AppViewModel, modifier: Modifier, widest: Dp = 640.dp, below: Dp = 22.dp) {
    val msg = vm.message
    // Kept while it fades away.
    var last by remember { mutableStateOf(msg) }
    if (msg != null) last = msg
    LaunchedEffect(msg?.id) {
        if (msg != null) {
            delay(if (msg.isError) 7_000 else 3_500)
            vm.dismissMessage(msg.id)
        }
    }
    AnimatedVisibility(visible = msg != null, enter = fadeIn(), exit = fadeOut(), modifier = modifier.padding(bottom = below)) {
        val m = last ?: return@AnimatedVisibility
        Box(
            Modifier
                .widthIn(max = widest)
                .background(if (m.isError) Color(0xFF3A2A0A) else Riggy.Panel2, RoundedCornerShape(24.dp))
                .border(1.dp, if (m.isError) Riggy.Amber else Riggy.AccentBright, RoundedCornerShape(24.dp))
                .padding(horizontal = 20.dp, vertical = if (below < 22.dp) 8.dp else 11.dp)
        ) {
            Text(m.text, color = Color.White, fontSize = if (below < 22.dp) 14.sp else 15.sp, lineHeight = if (below < 22.dp) 18.sp else 20.sp)
        }
    }
}
