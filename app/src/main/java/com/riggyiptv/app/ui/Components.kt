package com.riggyiptv.app.ui

import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.focusGroup
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.CloudOff
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.BiasAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.LinearGradientShader
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import java.text.NumberFormat
import kotlinx.coroutines.delay

// ---------- palette: red on near-black, the same as the iPhone app ----------

object Riggy {
    val Bg = Color(0xFF080607)
    val BgDeep = Color(0xFF030304)
    val Rail = Color(0xFF060506)
    val Panel = Color(0xFF100E0F)
    val Panel2 = Color(0xFF1E181A)
    val Stroke = Color(0xFF37302F)
    /** The brand red, for fills behind white text, and a lighter one for icons and progress on dark. */
    val Accent = Color(0xFFD3142D)
    val AccentBright = Color(0xFFFF4350)
    val Ember = Color(0xFFC2410C)
    val Green = Color(0xFF22C55E)
    val Red = Color(0xFFFF6B6B)
    val Amber = Color(0xFFF5B83D)
    val Text = Color(0xFFFFFFFF)
    val Muted = Color(0xFFD6CFCB)
    val Dim = Color(0xFFA8A19E)
    val Ink = Color(0xFF1A0508)
    val Focus = Color(0xFFFFFFFF)
    /** Red lacquer, lit from above. */
    val Lacquer = Brush.verticalGradient(0f to Color(0xFFE42A41), 0.45f to Color(0xFFD0142D), 1f to Color(0xFFB01028))
    val Selected = Lacquer
    val CardStroke = Color(0xFF2B2625)

    /** Black, with a breath of red from the top right corner. */
    val Background: Brush = object : ShaderBrush() {
        override fun createShader(size: Size) = LinearGradientShader(
            Offset(size.width, 0f), Offset(size.width * 0.35f, size.height * 0.7f), listOf(Color(0xFF1E0B0E), Color(0xFF0B0607), BgDeep)
        )
    }
    /** Brushed metal: the thin edge around cards, and the lettering of big numbers. */
    val Metal = Brush.linearGradient(0f to Color(0x9EECE6E2), 0.32f to Color(0x4D78726F), 0.62f to Color(0x385A5553), 1f to Color(0x6BCEC7C3))
    val MetalText = Brush.verticalGradient(0.2f to Color.White, 0.48f to Color(0xFFCFC9C5), 0.58f to Color(0xFF948E8A), 0.82f to Color(0xFFEEE9E5))

    private fun two(a: Long, b: Long) = Brush.linearGradient(listOf(Color(a), Color(b)))

    /** Every section has its own shade of the brand's reds, from ember to garnet. */
    fun sectionBrush(s: Section): Brush = when (s) {
        Section.LIVE, Section.HOME, Section.SEARCH -> two(0xFFFF4B45, 0xFFC50F2B)
        Section.GUIDE, Section.PLAYLISTS -> two(0xFFF9752F, 0xFFB93A0A)
        Section.CATCHUP, Section.RECENT -> two(0xFFF59A23, 0xFFB45309)
        Section.MOVIES -> two(0xFFE0244F, 0xFF8B0B36)
        Section.SERIES -> two(0xFFC43A78, 0xFF6E1550)
        Section.FAVOURITES -> two(0xFFFF5C7E, 0xFFA3173F)
        Section.VPN -> two(0xFF2FA866, 0xFF135C36)
        Section.SETTINGS -> two(0xFF8A7377, 0xFF4A393C)
    }
}

/** Screen heading in the app's heavy lettering. */
@Composable
fun ScreenTitle(title: String, @Suppress("UNUSED_PARAMETER") section: Section) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title, color = Color.White, fontSize = 23.sp, lineHeight = 29.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

private val Letters = Typography().run { copy(bodyLarge = bodyLarge.copy(fontFamily = Faces.Text, letterSpacing = 0.sp)) }

@Composable
fun RiggyTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        typography = Letters,
        colorScheme = darkColorScheme(
            primary = Riggy.Accent, onPrimary = Color.White, secondary = Riggy.Ember, tertiary = Riggy.Green,
            background = Riggy.Bg, onBackground = Riggy.Text, surface = Riggy.Panel, onSurface = Riggy.Text,
            surfaceVariant = Riggy.Panel2, onSurfaceVariant = Riggy.Muted, error = Riggy.Red, outline = Riggy.Stroke
        ),
        content = content
    )
}

// ---------- focus helpers ----------

val LocalFocusMemory = compositionLocalOf { FocusMemory() }

/**
 * Gives an element a stable focus key: it records focus, and grabs focus when the app asks for this key
 * (after Back, after closing the player, or when a screen opens). Place it before clickable/focusable.
 */
@Composable
fun Modifier.focusKey(key: String): Modifier {
    val memory = LocalFocusMemory.current
    val requester = remember { FocusRequester() }
    val pending = memory.pending
    LaunchedEffect(pending, key) {
        if (pending == key) {
            delay(40)
            val ok = runCatching { requester.requestFocus() }.isSuccess
            if (ok && memory.pending == key) memory.pending = null
        }
    }
    return this
        .focusRequester(requester)
        .onFocusChanged { if (it.isFocused) memory.last = key }
}

/**
 * The basic TV control: a box that shows a white focus ring and grows slightly when focused, and
 * responds to OK/Enter on the remote as well as touch.
 */
@Composable
fun TvSurface(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    focusKey: String? = null,
    shape: Shape = RoundedCornerShape(12.dp),
    color: Color = Riggy.Panel,
    focusedColor: Color = Riggy.Panel2,
    brush: Brush? = null,
    enabled: Boolean = true,
    scaleOnFocus: Float = 1.04f,
    idleBorder: Color = Color.Unspecified,
    content: @Composable BoxScope.(focused: Boolean) -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    // Asked of the focus itself: a page's first control can have it before anything listens for changes, and would then
    // look as if it hadn't.
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(if (focused) scaleOnFocus else 1f, label = "focusScale")
    val keyed = if (focusKey != null) Modifier.focusKey(focusKey) else Modifier
    Box(
        modifier
            .then(keyed)
            .onFocusChanged { focused = it.isFocused }
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(shape)
            .then(if (brush != null) Modifier.background(brush) else Modifier.background(if (focused) focusedColor else color))
            .then(
                when {
                    focused -> Modifier.border(3.dp, Riggy.Focus, shape)
                    idleBorder == Color.Unspecified -> Modifier.border(1.dp, Riggy.Metal, shape)
                    else -> Modifier.border(1.dp, idleBorder, shape)
                }
            )
            .clickable(interactionSource = interaction, indication = null, enabled = enabled, onClick = onClick)
    ) {
        content(focused)
    }
}

/** What the Menu (≡) button does. Many newer remotes don't have one: with those it's OK, held down for a moment. */
fun Modifier.menuOrHold(vm: AppViewModel, act: () -> Unit): Modifier = onPreviewKeyEvent {
    val again = it.nativeKeyEvent.repeatCount
    when {
        it.type != KeyEventType.KeyDown -> false
        it.key == Key.Menu -> { if (again == 0) act(); true }
        it.key != Key.DirectionCenter && it.key != Key.Enter && it.key != Key.NumPadEnter || again == 0 -> false
        // Once, and letting go of it afterwards isn't a press.
        else -> { if (again == 7) { vm.handled = it.nativeKeyEvent.keyCode; act() }; true }
    }
}

/** [ButtonStyle.Light] is for the red brand background. */
enum class ButtonStyle { Primary, Secondary, Danger, Light }

@Composable
fun TvButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    focusKey: String? = null,
    style: ButtonStyle = ButtonStyle.Secondary,
    enabled: Boolean = true
) {
    val base = when (style) {
        ButtonStyle.Primary -> Riggy.Accent
        ButtonStyle.Secondary -> Riggy.Panel2
        ButtonStyle.Danger -> Color(0xFF2B1A1D)
        ButtonStyle.Light -> Color.White
    }
    TvSurface(
        onClick = onClick, modifier = modifier, focusKey = focusKey, shape = RoundedCornerShape(22.dp),
        color = if (enabled) base else Riggy.Panel, focusedColor = Color.White, enabled = enabled, scaleOnFocus = 1.05f
    ) { focused ->
        val fg = when {
            !enabled -> Riggy.Dim
            focused -> Riggy.Ink
            style == ButtonStyle.Danger -> Color(0xFFFF8A8F)
            style == ButtonStyle.Light -> Color(0xFFA30A20)
            else -> Color.White
        }
        Row(
            Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (icon != null) Icon(icon, contentDescription = null, tint = fg, modifier = Modifier.size(18.dp))
            Text(text, color = fg, fontSize = 15.sp, fontWeight = FontWeight.SemiBold, maxLines = 1)
        }
    }
}

/** One of a few choices side by side. The chosen one is red lacquer. */
@Composable
fun GroupPill(text: String, selected: Boolean, onClick: () -> Unit, focusKey: String? = null, modifier: Modifier = Modifier, count: Int? = null) {
    TvSurface(
        onClick = onClick, modifier = modifier, focusKey = focusKey, shape = RoundedCornerShape(12.dp),
        color = Color.Transparent, focusedColor = Riggy.Panel2,
        brush = if (selected) Riggy.Lacquer else null,
        scaleOnFocus = 1.02f, idleBorder = Color.Transparent
    ) { _ ->
        Row(Modifier.padding(horizontal = 12.dp, vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                text, color = if (selected) Color.White else Riggy.Muted, fontSize = 14.sp, lineHeight = 18.sp, maxLines = if (count != null) 2 else 1, overflow = TextOverflow.Ellipsis,
                fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal, modifier = if (count != null) Modifier.weight(1f) else Modifier
            )
            if (count != null) { Spacer(Modifier.width(8.dp)); Text("$count", color = if (selected) Color.White else Riggy.Dim, fontSize = 12.sp, maxLines = 1) }
        }
    }
}

/** A few things to choose from, side by side. The remote arrives on the one that's chosen, wherever it comes from. */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun Choices(names: List<Pair<String, String>>, chosen: Int, onChoose: (Int) -> Unit, beside: @Composable RowScope.() -> Unit = {}) {
    val here = remember { FocusRequester() }
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.focusProperties { enter = { if (chosen in names.indices) here else FocusRequester.Default } }.focusGroup(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            names.forEachIndexed { i, (label, key) -> GroupPill(label, i == chosen, { onChoose(i) }, key, if (i == chosen) Modifier.focusRequester(here) else Modifier) }
        }
        beside()
    }
}

// ---------- images ----------

/** Logo/poster with a branded placeholder underneath (shown while loading or when there's no image). */
@Composable
fun Artwork(
    url: String,
    title: String,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Crop,
    placeholder: Brush = Brush.linearGradient(listOf(Riggy.Panel2, Color(0xFF231C1E)))
) {
    // Many logos have nothing behind them: the letters are only for while there is no picture.
    var shown by remember(url) { mutableStateOf(false) }
    Box(modifier.background(placeholder), contentAlignment = Alignment.Center) {
        if (!shown) Text(
            initials(title), color = Color.White.copy(alpha = 0.55f), fontSize = 18.sp, fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center
        )
        if (url.isNotBlank()) {
            AsyncImage(model = url, contentDescription = null, contentScale = contentScale, modifier = Modifier.fillMaxSize(), onSuccess = { shown = true })
        }
    }
}

private fun initials(title: String): String =
    title.split(' ', '-', ':', '|').filter { it.isNotBlank() && it[0].isLetterOrDigit() }.take(2)
        .joinToString("") { it.take(1).uppercase() }.ifBlank { "TV" }

// ---------- states ----------

/** "1 channel", "57,688 channels". */
fun counted(n: Int, one: String, many: String = one + "s"): String = "${NumberFormat.getIntegerInstance().format(n)} ${if (n == 1) one else many}"

/** In the middle of what's left of a page, a little above it, where the eye looks first. */
@Composable
private fun Middle(modifier: Modifier, content: @Composable ColumnScope.() -> Unit) {
    BoxWithConstraints(modifier.fillMaxWidth(), contentAlignment = BiasAlignment(0f, -0.24f)) {
        Column(
            (if (constraints.hasBoundedHeight) Modifier else Modifier.padding(vertical = 28.dp)).padding(horizontal = 12.dp).widthIn(max = 560.dp),
            horizontalAlignment = Alignment.CenterHorizontally, content = content
        )
        if (constraints.hasBoundedHeight) Spacer(Modifier.fillMaxHeight())
    }
}

@Composable
fun LoadingState(text: String, modifier: Modifier = Modifier) = Middle(modifier) {
    CircularProgressIndicator(color = Riggy.AccentBright, strokeWidth = 3.dp, modifier = Modifier.size(40.dp))
    Spacer(Modifier.height(18.dp))
    Text(text, color = Riggy.Muted, fontSize = 15.sp, lineHeight = 21.sp, textAlign = TextAlign.Center)
}

/** Message with optional actions, used for errors and empty screens. Actions are focusable. */
@Composable
fun MessageState(
    title: String,
    body: String,
    modifier: Modifier = Modifier,
    isError: Boolean = false,
    icon: ImageVector? = if (isError) Icons.Outlined.CloudOff else null,
    actions: (@Composable () -> Unit)? = null
) = Middle(modifier) {
    if (icon != null) {
        Box(Modifier.size(68.dp).background(Color(0xFF1F191A), CircleShape).border(1.dp, Riggy.Metal, CircleShape), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = if (isError) Color(0xFFFF9EA2) else Riggy.Muted, modifier = Modifier.size(30.dp))
        }
        Spacer(Modifier.height(16.dp))
    }
    Text(title, color = if (isError) Color(0xFFFF9EA2) else Color.White, fontSize = 20.sp, lineHeight = 26.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
    Spacer(Modifier.height(8.dp))
    Text(body, color = Riggy.Muted, fontSize = 15.sp, lineHeight = 21.sp, textAlign = TextAlign.Center)
    if (actions != null) {
        Spacer(Modifier.height(20.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { actions() }
    }
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: String? = null) {
    Row(modifier.fillMaxWidth().padding(top = 6.dp, bottom = 8.dp), verticalAlignment = Alignment.Bottom) {
        Text(text, color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Bold)
        if (trailing != null) {
            Spacer(Modifier.width(10.dp))
            Text(trailing, color = Riggy.Dim, fontSize = 13.sp)
        }
    }
}

@Composable
fun ProgressLine(fraction: Float, modifier: Modifier = Modifier, color: Color = Riggy.AccentBright, height: Dp = 4.dp) {
    Box(modifier.height(height).clip(RoundedCornerShape(height)).background(Color.White.copy(alpha = 0.18f))) {
        Box(Modifier.fillMaxWidth(fraction.coerceIn(0f, 1f)).height(height).background(color))
    }
}

val GridPadding = PaddingValues(start = 6.dp, end = 12.dp, top = 8.dp, bottom = 24.dp)

fun formatClock(ms: Long, use24h: Boolean): String =
    java.text.SimpleDateFormat(if (use24h) "HH:mm" else "h:mm a", java.util.Locale.getDefault()).format(java.util.Date(ms))

/** "today at 18:40", "yesterday at 9:12", "on Friday 25 December". */
fun formatWhen(ms: Long, use24h: Boolean, now: Long = System.currentTimeMillis()): String {
    fun day(t: Long) = java.util.Calendar.getInstance().apply { timeInMillis = t }.let { it.get(java.util.Calendar.YEAR) * 1000 + it.get(java.util.Calendar.DAY_OF_YEAR) }
    return when (day(ms)) {
        day(now) -> "today at ${formatClock(ms, use24h)}"
        day(now - 24 * 3600_000L) -> "yesterday at ${formatClock(ms, use24h)}"
        else -> "on " + java.text.SimpleDateFormat("EEEE d MMMM", java.util.Locale.getDefault()).format(java.util.Date(ms))
    }
}

/** "today at 20:45", "tomorrow at 20:45", "on Wednesday at 20:45": for what's on in the next few days. */
fun formatSoon(ms: Long, use24h: Boolean, now: Long = System.currentTimeMillis()): String {
    fun noon(t: Long) = java.util.Calendar.getInstance().apply { timeInMillis = t; set(java.util.Calendar.HOUR_OF_DAY, 12); set(java.util.Calendar.MINUTE, 0) }.timeInMillis
    val day = when (Math.round((noon(ms) - noon(now)) / 86_400_000.0)) { 0L -> "today"; 1L -> "tomorrow"; else -> "on " + java.text.SimpleDateFormat("EEEE", java.util.Locale.getDefault()).format(java.util.Date(ms)) }
    return "$day at ${formatClock(ms, use24h)}"
}

/** The end of the day that [t] is in. */
fun nextMidnight(t: Long): Long = java.util.Calendar.getInstance().apply {
    timeInMillis = t; set(java.util.Calendar.HOUR_OF_DAY, 0); set(java.util.Calendar.MINUTE, 0); set(java.util.Calendar.SECOND, 0); set(java.util.Calendar.MILLISECOND, 0)
    add(java.util.Calendar.DAY_OF_YEAR, 1)
}.timeInMillis

/** 0 for a moment of the day that ends at [midnight], 1 for the day after, -1 for the day before. */
fun dayNumber(t: Long, midnight: Long): Int = (t - midnight).floorDiv(24 * 3600_000L).toInt() + 1

fun dayName(nth: Int, midnight: Long): String = when (nth) {
    0 -> "Today"; 1 -> "Tomorrow"; -1 -> "Yesterday"
    else -> java.text.SimpleDateFormat("EEEE", java.util.Locale.getDefault()).format(java.util.Date(midnight + (nth - 1) * 24 * 3600_000L + 12 * 3600_000L))
}

fun formatDuration(ms: Long): String {
    val total = (ms / 1000).coerceAtLeast(0)
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
}
