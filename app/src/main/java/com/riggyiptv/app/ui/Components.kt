package com.riggyiptv.app.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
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
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import kotlinx.coroutines.delay

// ---------- palette: red on near-black, the same as the iPhone app ----------

object Riggy {
    val Bg = Color(0xFF17080B)
    val BgDeep = Color(0xFF070304)
    val Rail = Color(0xFF12080A)
    val Panel = Color(0xFF1B1012)
    val Panel2 = Color(0xFF2B1A1D)
    val Stroke = Color(0xFF3D262A)
    /** The brand red, for fills behind white text, and a lighter one for icons and progress on dark. */
    val Accent = Color(0xFFDB1430)
    val AccentBright = Color(0xFFFF5A5F)
    val Ember = Color(0xFFC2410C)
    val Green = Color(0xFF22C55E)
    val Red = Color(0xFFFF6B6B)
    val Amber = Color(0xFFF5B83D)
    val Text = Color(0xFFFFFFFF)
    val Muted = Color(0xFFE0D2D3)
    val Dim = Color(0xFFB09A9C)
    val Ink = Color(0xFF1A0508)
    val Focus = Color(0xFFFFFFFF)
    val Selected = Brush.horizontalGradient(listOf(Color(0xFFDB1430), Color(0xFFE92B3A)))
    val CardStroke = Color(0xFF352024)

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

/** The brand background: red with slanted speed stripes, like the app icon. */
fun Modifier.speedBackdrop(): Modifier = drawBehind {
    drawRect(Brush.linearGradient(listOf(Color(0xFFF6313A), Color(0xFFB80C24), Color(0xFF4E0412)), Offset.Zero, Offset(size.width, size.height)))
    val h = size.height
    val lean = h * 0.46f
    fun stripe(x: Float, w: Float) = drawPath(Path().apply {
        moveTo(x + lean, 0f); lineTo(x + lean + w, 0f); lineTo(x + w, h); lineTo(x, h); close()
    }, Color(0x4D3D020D))
    stripe(size.width * 0.5f, h * 0.42f)
    stripe(size.width * 0.5f + h * 0.58f, h * 0.16f)
    stripe(size.width * 0.5f + h * 0.86f, h * 0.06f)
}

/** Screen heading in the app's heavy lettering. */
@Composable
fun ScreenTitle(title: String, @Suppress("UNUSED_PARAMETER") section: Section) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(title, color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.ExtraBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun RiggyTheme(content: @Composable () -> Unit) {
    MaterialTheme(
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
    idleBorder: Color = Riggy.CardStroke,
    content: @Composable BoxScope.(focused: Boolean) -> Unit
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val scale by animateFloatAsState(if (focused) scaleOnFocus else 1f, label = "focusScale")
    val keyed = if (focusKey != null) Modifier.focusKey(focusKey) else Modifier
    Box(
        modifier
            .then(keyed)
            .graphicsLayer { scaleX = scale; scaleY = scale }
            .clip(shape)
            .then(if (brush != null) Modifier.background(brush) else Modifier.background(if (focused) focusedColor else color))
            .border(if (focused) 3.dp else 1.dp, if (focused) Riggy.Focus else idleBorder, shape)
            .clickable(interactionSource = interaction, indication = null, enabled = enabled, onClick = onClick)
    ) {
        content(focused)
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

/** A group/category pill. The selected one is tinted red. */
@Composable
fun GroupPill(text: String, selected: Boolean, onClick: () -> Unit, focusKey: String? = null, modifier: Modifier = Modifier) {
    TvSurface(
        onClick = onClick, modifier = modifier, focusKey = focusKey, shape = RoundedCornerShape(10.dp),
        color = if (selected) Color(0x66DB1430) else Color.Transparent, focusedColor = if (selected) Riggy.Accent else Riggy.Panel2,
        scaleOnFocus = 1.02f, idleBorder = if (selected) Color(0x99FF5A5F) else Color.Transparent
    ) { _ ->
        Text(
            text, color = if (selected) Color.White else Riggy.Muted, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
            fontWeight = if (selected) FontWeight.Bold else FontWeight.Normal,
            modifier = Modifier.padding(horizontal = 12.dp, vertical = 9.dp)
        )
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
    placeholder: Brush = Brush.linearGradient(listOf(Riggy.Panel2, Color(0xFF3A1A20)))
) {
    Box(modifier.background(placeholder), contentAlignment = Alignment.Center) {
        Text(
            initials(title), color = Color.White.copy(alpha = 0.55f), fontSize = 18.sp, fontWeight = FontWeight.Bold,
            textAlign = TextAlign.Center
        )
        if (url.isNotBlank()) {
            AsyncImage(model = url, contentDescription = null, contentScale = contentScale, modifier = Modifier.fillMaxSize())
        }
    }
}

private fun initials(title: String): String =
    title.split(' ', '-', ':', '|').filter { it.isNotBlank() && it[0].isLetterOrDigit() }.take(2)
        .joinToString("") { it.take(1).uppercase() }.ifBlank { "TV" }

// ---------- states ----------

@Composable
fun LoadingState(text: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        CircularProgressIndicator(color = Riggy.AccentBright, strokeWidth = 3.dp, modifier = Modifier.size(36.dp))
        Spacer(Modifier.height(14.dp))
        Text(text, color = Riggy.Muted, fontSize = 15.sp, textAlign = TextAlign.Center)
    }
}

/** Message with optional actions, used for errors and empty screens. Actions are focusable. */
@Composable
fun MessageState(
    title: String,
    body: String,
    modifier: Modifier = Modifier,
    isError: Boolean = false,
    actions: @Composable () -> Unit = {}
) {
    Column(
        modifier.fillMaxWidth().padding(vertical = 28.dp, horizontal = 12.dp),
        horizontalAlignment = Alignment.Start
    ) {
        Text(title, color = if (isError) Color(0xFFFF9EA2) else Color.White, fontSize = 18.sp, fontWeight = FontWeight.Bold)
        Spacer(Modifier.height(6.dp))
        Text(body, color = Riggy.Muted, fontSize = 15.sp, modifier = Modifier.width(560.dp))
        Spacer(Modifier.height(16.dp))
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

fun formatDuration(ms: Long): String {
    val total = (ms / 1000).coerceAtLeast(0)
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
}
