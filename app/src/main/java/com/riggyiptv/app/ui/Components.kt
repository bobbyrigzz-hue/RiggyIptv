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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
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

// ---------- palette (from the RiggyIPTV design reference) ----------

object Riggy {
    val Bg = Color(0xFF070C18)
    val BgDeep = Color(0xFF04070F)
    val Rail = Color(0xFF0A1224)
    val Panel = Color(0xFF0F1729)
    val Panel2 = Color(0xFF18233D)
    val Stroke = Color(0xFF26324D)
    val Blue = Color(0xFF2F7BFF)
    val BlueBright = Color(0xFF59A1FF)
    val Purple = Color(0xFF8B5CF6)
    val Green = Color(0xFF22C55E)
    val Red = Color(0xFFE5484D)
    val Amber = Color(0xFFF5B83D)
    val Text = Color(0xFFFFFFFF)
    val Muted = Color(0xFFC2CBDD)
    val Dim = Color(0xFF9AA6BF)
    val Focus = Color(0xFFFFFFFF)

    val TileLive = Brush.linearGradient(listOf(Color(0xFF2F7BFF), Color(0xFF0B2C8F)))
    val TileMovies = Brush.linearGradient(listOf(Color(0xFFD6334F), Color(0xFF5E0F22)))
    val TileSeries = Brush.linearGradient(listOf(Color(0xFF8B45E8), Color(0xFF34106E)))
    val TileGuide = Brush.linearGradient(listOf(Color(0xFF14A497), Color(0xFF0A4A4B)))
    val Hero = Brush.linearGradient(listOf(Color(0xFF0C1B4D), Color(0xFF3A1677), Color(0xFF14286E)))

    /** Card outline matching the design reference: a thin, cool grey-blue line. */
    val CardStroke = Color(0xFF2A3550)

    fun sectionBrush(s: Section): Brush = when (s) {
        Section.LIVE, Section.HOME, Section.SEARCH -> TileLive
        Section.MOVIES -> TileMovies
        Section.SERIES -> TileSeries
        Section.GUIDE -> TileGuide
        Section.FAVOURITES -> Brush.linearGradient(listOf(Color(0xFFFF5C8A), Color(0xFF8A1238)))
        Section.RECENT -> Brush.linearGradient(listOf(Color(0xFFF5A524), Color(0xFF8A4A06)))
        Section.PLAYLISTS -> Brush.linearGradient(listOf(Color(0xFF3B82F6), Color(0xFF6D28D9)))
        Section.VPN -> Brush.linearGradient(listOf(Color(0xFF22C55E), Color(0xFF0B5E33)))
        Section.SETTINGS -> Brush.linearGradient(listOf(Color(0xFF64748B), Color(0xFF1E293B)))
    }
}

/** Screen heading with a coloured icon badge in the section's colour, like the home tiles. */
@Composable
fun ScreenTitle(title: String, section: Section) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Box(
            Modifier.size(34.dp).clip(RoundedCornerShape(9.dp)).background(Riggy.sectionBrush(section)),
            contentAlignment = Alignment.Center
        ) {
            Icon(sectionIcon(section), contentDescription = null, tint = Color.White, modifier = Modifier.size(20.dp))
        }
        Spacer(Modifier.width(12.dp))
        Text(title, color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

@Composable
fun RiggyTheme(content: @Composable () -> Unit) {
    MaterialTheme(
        colorScheme = darkColorScheme(
            primary = Riggy.Blue, onPrimary = Color.White, secondary = Riggy.Purple, tertiary = Riggy.Green,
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

enum class ButtonStyle { Primary, Secondary, Danger }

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
        ButtonStyle.Primary -> Riggy.Blue
        ButtonStyle.Secondary -> Riggy.Panel2
        ButtonStyle.Danger -> Color(0xFF3A1720)
    }
    TvSurface(
        onClick = onClick, modifier = modifier, focusKey = focusKey, shape = RoundedCornerShape(10.dp),
        color = if (enabled) base else Riggy.Panel, focusedColor = Color.White, enabled = enabled, scaleOnFocus = 1.05f
    ) { focused ->
        val fg = when {
            !enabled -> Riggy.Dim
            focused -> Color(0xFF0A1020)
            style == ButtonStyle.Danger -> Color(0xFFFF8A8F)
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

/** A group/category pill. Selected pills are filled blue. */
@Composable
fun GroupPill(text: String, selected: Boolean, onClick: () -> Unit, focusKey: String? = null, modifier: Modifier = Modifier) {
    TvSurface(
        onClick = onClick, modifier = modifier, focusKey = focusKey, shape = RoundedCornerShape(10.dp),
        color = if (selected) Riggy.Blue else Color.Transparent, focusedColor = if (selected) Riggy.BlueBright else Riggy.Panel2,
        scaleOnFocus = 1.02f, idleBorder = if (selected) Riggy.Blue else Color.Transparent
    ) { _ ->
        Text(
            text, color = Color.White, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis,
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
    placeholder: Brush = Brush.linearGradient(listOf(Riggy.Panel2, Color(0xFF231A47)))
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
        CircularProgressIndicator(color = Riggy.BlueBright, strokeWidth = 3.dp, modifier = Modifier.size(36.dp))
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
fun ProgressLine(fraction: Float, modifier: Modifier = Modifier, color: Color = Riggy.Blue, height: Dp = 4.dp) {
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
