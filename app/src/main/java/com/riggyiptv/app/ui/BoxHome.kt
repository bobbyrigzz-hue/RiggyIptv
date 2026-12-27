@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import android.graphics.Bitmap
import android.graphics.Canvas as BitmapCanvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Shader
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.VectorPainter
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.R
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.Sky
import com.riggyiptv.app.core.Tidy
import com.riggyiptv.app.core.Weather
import com.riggyiptv.app.core.XtreamParser
import com.riggyiptv.app.player.pictureHere
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.yield
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sign

// The home of the Classic box: the sections along the bottom, and above the one in the middle a list of what
// is in it, which turns. Left and right change section, up and down choose, OK opens. The whole page is one
// control for the remote, and everything that moves is only drawn again, never laid out.

/** The sizes of the page, in the units of a TV screen (960 by 540). */
private object Page {
    val Column = 300.dp
    const val COLUMN_TOP = 32f
    const val COLUMN_HEIGHT = 474f
    /** The list, inside the column. */
    const val WHEEL_TOP = 12f
    const val WHEEL_HEIGHT = 255f
    const val LINE = 35f
    /** How far apart the pictures stand, and the size of the middle one. */
    const val STEP = 304f
    const val PICTURE = 276f
    const val PICTURE_AT = 346f        // its middle, from the column's top
    const val SHAPE = 276f / 140f
    /** The part of the page the pictures move in. */
    const val BAND_TOP = 268f
    const val BAND_HEIGHT = 240f
    /** And the part a list moves in, with the light around its red bar. */
    val List = 470.dp
    const val LIST_ABOVE = 16f
}

fun homePicture(s: Section): Int = when (s) {
    Section.LIVE -> R.drawable.home_live
    Section.MOVIES -> R.drawable.home_movies
    Section.SERIES -> R.drawable.home_series
    Section.GUIDE -> R.drawable.home_guide
    Section.CATCHUP -> R.drawable.home_catchup
    Section.FAVOURITES -> R.drawable.home_favourites
    Section.SEARCH -> R.drawable.home_search
    else -> R.drawable.home_settings
}

/** Everything the page needs at once, to be read ahead of time. */
val HOME_PICTURES = boxSections.map(::homePicture) + listOf(R.drawable.home_bar, R.drawable.flags, R.drawable.stage)

private fun detail(vm: AppViewModel, s: Section): String {
    fun n(v: Int?, word: String, none: String, many: String = word + "s") = if (v == null || v == 0) none else counted(v, word, many)
    return when (s) {
        Section.LIVE -> n(vm.liveShelves?.total, "channel", "Watch now")
        Section.MOVIES -> n(vm.movieShelves?.total, "film", "Films")
        Section.SERIES -> n(vm.seriesShelves?.total, "series", "Box sets", "series")
        Section.GUIDE -> "What's on now and next"
        Section.CATCHUP -> "Programmes you missed"
        Section.FAVOURITES -> n(vm.favourites.size, "saved", "Channels, films and series", "saved")
        Section.SEARCH -> "Channels, films and series"
        else -> "Playlists, layout and more"
    }
}

@Composable
fun BoxHome(vm: AppViewModel) {
    val home = vm.home
    LaunchedEffect(Unit) { home.slide.run() }
    // Films and series are only fetched when you get to them.
    LaunchedEffect(home.section, vm.activePlaylist?.id, vm.live) {
        delay(300)
        // Channels first; but when those can't be had, the films may still be.
        if (vm.live is Load.Loading || vm.live is Load.Idle) return@LaunchedEffect
        if (home.section == Section.MOVIES) vm.ensureMovies()
        if (home.section == Section.SERIES) vm.ensureSeries()
    }
    BoxWithConstraints(Modifier.fillMaxSize().background(Riggy.BgDeep)) {
        val tall = maxHeight > maxWidth
        val k = if (tall) maxWidth / 430.dp else min(maxWidth / 960.dp, maxHeight / 540.dp)
        val width = maxWidth / k
        val height = maxHeight / k
        val density = LocalDensity.current.density * k
        // Everything is placed on a page of 960 by 540, which is made to fit the screen.
        CompositionLocalProvider(LocalDensity provides remember(density) { Density(density, 1f) }) {
            val top = if (tall) (height - 474.dp) * 0.62f else (height - 540.dp) / 2 + Page.COLUMN_TOP.dp
            // Each part has a layer of its own: while one moves, the others are only shown again, not drawn again.
            Box(Modifier.fillMaxSize().graphicsLayer { }) {
                picture(R.drawable.stage)?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
                Panel(Modifier.align(Alignment.TopCenter).offset(y = top))
            }
            Sections(vm, home, width, top)
            Control(vm, home, width, top)
            // Beside the column, or above it where the screen is tall.
            val side = if (tall) 20.dp else (width - 960.dp) / 2
            if (tall) Row(Modifier.padding(start = 22.dp, top = 26.dp), verticalAlignment = Alignment.CenterVertically) { Name() }
            else Box(Modifier.offset(x = side + 44.dp, y = top - 6.dp)) { Name() }
            Column(Modifier.offset(x = if (tall) 22.dp else side + 46.dp, y = if (tall) 76.dp else top + 78.dp).width(270.dp).graphicsLayer { }) {
                BigClock(vm.settings.use24h, if (tall) 0.72f else 1f)
                Trouble(vm)
            }
            Box(Modifier.offset(x = if (tall) width - 190.dp else side + 702.dp, y = if (tall) 26.dp else top + 68.dp).graphicsLayer { }) { SideWindow(vm, if (tall) 170.dp else 212.dp) }
        }
    }
}

/** What the remote, fingers and the screen reader hold on to: the whole page. */
@Composable
private fun Control(vm: AppViewModel, home: HomeState, width: Dp, top: Dp) {
    val row = home.wheel(home.section).current
    val words = "${home.section.label}. ${row?.title.orEmpty()} ${row?.count ?: ""}"
    DisposableEffect(home) { onDispose { vm.anyPace(home, false) } }
    Box(
        Modifier.fillMaxSize()
            .focusKey("first:HOME")
            .onFocusChanged { vm.anyPace(home, it.isFocused) }
            .homeKeys(vm, home)
            .focusable()
            .semantics { contentDescription = words; liveRegion = LiveRegionMode.Polite; onClick("Open") { row?.go?.invoke(); true } }
            .homeTouch(home, width, top)
    )
}

@Composable
private fun Name() {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Image(painterResource(R.drawable.logo), null, Modifier.size(34.dp))
        Spacer(Modifier.width(10.dp))
        Wordmark(20.sp)
    }
}

/** The dark glass the list turns in, with a red light behind it. */
@Composable
private fun Panel(modifier: Modifier) {
    val shape = RoundedCornerShape(24.dp)
    Box(
        modifier.size(Page.Column, Page.COLUMN_HEIGHT.dp)
            .drawBehind {
                drawRect(
                    Brush.radialGradient(listOf(Color(0x5CD3142D), Color(0x2ED3142D), Color(0x00D3142D)), Offset(size.width / 2, 343.dp.toPx()), 190.dp.toPx()),
                    Offset(-60.dp.toPx(), 150.dp.toPx()), Size(size.width + 120.dp.toPx(), 390.dp.toPx())
                )
            }
            .background(Brush.verticalGradient(0f to Color(0x800E0B0C), 0.45f to Color(0xB80C090A), 1f to Color(0xDB0A0708)), shape)
            .border(1.dp, Brush.verticalGradient(0f to Color(0x1FECE6E2), 0.4f to Color(0x57B4ACA8), 0.7f to Color(0x4D78726F), 1f to Color(0x99ECE6E2)), shape)
    )
}

// ---------- the remote, and fingers ----------

@Composable
private fun Modifier.homeKeys(vm: AppViewModel, home: HomeState): Modifier {
    val hand = remember { object { var moved = 0L } }
    return onPreviewKeyEvent { e: KeyEvent ->
        val down = e.type == KeyEventType.KeyDown
        val again = e.nativeKeyEvent.repeatCount
        val wheel = home.wheel(home.section)
        // Holding the key goes faster the longer it's held.
        fun turn(way: Int) { if (down) wheel.step(way * when { again < 14 -> 1; again < 34 -> 2; again < 70 -> 4; else -> 8 }) }
        when (e.key) {
            Key.DirectionLeft, Key.DirectionRight -> {
                val now = e.nativeKeyEvent.eventTime
                if (down && (again == 0 || now - hand.moved > 170)) { hand.moved = now; home.move(if (e.key == Key.DirectionLeft) -1 else 1) }
                true
            }
            Key.DirectionUp -> { turn(-1); true }
            Key.DirectionDown -> { turn(1); true }
            Key.ChannelUp, Key.PageUp -> { if (down) wheel.step(-6); true }
            Key.ChannelDown, Key.PageDown -> { if (down) wheel.step(6); true }
            Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> {
                // It answers when the key goes down, not when it comes up again.
                if (down && again == 0) { vm.handled = e.nativeKeyEvent.keyCode; wheel.current?.takeIf { !it.quiet }?.go?.invoke() }
                true
            }
            Key.Menu -> {
                if (down && again == 0) vm.homeMenu()
                true
            }
            else -> false
        }
    }
}

private fun Modifier.homeTouch(home: HomeState, width: Dp, top: Dp): Modifier = pointerInput(width, top) {
    detectTapGestures { p ->
        val x = (p.x - size.width / 2f).toDp().value
        val y = p.y.toDp().value - top.value
        val wheel = home.wheel(home.section)
        when {
            abs(x) < 150 && y in 0f..(Page.WHEEL_TOP + Page.WHEEL_HEIGHT) -> {
                val line = ((y - Page.WHEEL_TOP - Page.WHEEL_HEIGHT / 2) / Page.LINE).roundToInt()
                if (line == 0) wheel.current?.takeIf { !it.quiet }?.go?.invoke() else if (wheel.row(wheel.at + line) != null) wheel.step(line)
            }
            abs(x) < 150 && y < Page.COLUMN_HEIGHT -> wheel.current?.takeIf { !it.quiet }?.go?.invoke()
            abs(x) >= 150 && y in 220f..440f -> home.move(x.sign.toInt())
        }
    }
}

// ---------- the row of pictures, and the list ----------

@Composable
private fun Sections(vm: AppViewModel, home: HomeState, width: Dp, top: Dp) {
    val measurer = rememberTextMeasurer(0)
    val density = LocalDensity.current
    val words = remember(density) { Words(measurer, density) }
    val spot = home.spot
    val pictures = boxSections.map { picture(homePicture(it)) }
    val mirrors = pictures.map { p -> remember(p) { p?.let(::mirrored) } }
    val details = boxSections.map { detail(vm, it) }
    val bar = picture(R.drawable.home_bar)
    Canvas(Modifier.offset(y = top + Page.BAND_TOP.dp).size(width, Page.BAND_HEIGHT.dp).graphicsLayer { }) {
        val at = home.slide.value
        val reach = ceil(width.value / 2 / Page.STEP).toInt() + 1
        val places = floor(at).toInt() - reach..ceil(at).toInt() + reach
        // The furthest first, so the one in the middle is on top.
        for (i in places.sortedByDescending { abs(it - at) }) {
            val n = Math.floorMod(i, boxSections.size)
            section(i - at, -Page.BAND_TOP, pictures[n], mirrors[n], words, boxSections[n].label, details[n])
        }
    }
    // The red bar never moves: the lines turn through it.
    val barred by remember(home) { derivedStateOf { home.wheel(home.section).current?.quiet != true } }
    if (bar != null && barred) Image(bar, null, Modifier.offset(x = (width - 364.dp) / 2, y = top + (Page.WHEEL_TOP + Page.WHEEL_HEIGHT / 2 - 62f).dp).size(364.dp, 124.dp).graphicsLayer { })
    // The lists of the sections beside this one wait in place, so changing section starts without a pause.
    for (i in spot - 1..spot + 1) key(i) { WheelView(vm, home, i, width, top, words) }
}

/** A picture turned over and fading, for the shine of the floor. Small, so it is soft. */
private fun mirrored(p: ImageBitmap): ImageBitmap? = try {
    val w = 138
    val h = 34
    val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
    val c = BitmapCanvas(out)
    val src = p.asAndroidBitmap()
    val z = w.toFloat() / src.width
    c.drawBitmap(src, Matrix().apply { setScale(z, -z); postTranslate(0f, src.height * z) }, Paint(Paint.FILTER_BITMAP_FLAG))
    c.drawRect(0f, 0f, w.toFloat(), h.toFloat(), Paint().apply {
        shader = LinearGradient(0f, 0f, 0f, h.toFloat(), 0x42000000, 0x00000000, Shader.TileMode.CLAMP)
        xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN)
    })
    out.asImageBitmap()
} catch (_: Throwable) { null }

/** One section, [d] places from the middle: its picture, the shine under it, and its name. */
private fun DrawScope.section(d: Float, top: Float, picture: ImageBitmap?, mirror: ImageBitmap?, words: Words, name: String, detail: String) {
    val far = min(1f, abs(d))
    val further = (abs(d) - 1f).coerceAtLeast(0f)
    val shown = (1f - 0.5f * further).coerceIn(0f, 1f)
    if (shown <= 0.02f) return
    val x = size.width / 2 + (d.sign * (Page.STEP * far + 262f * further)).dp.toPx()
    val w = (Page.PICTURE - 36f * far - 34f * min(1f, further)).dp.toPx()
    val h = w / Page.SHAPE
    val y = (top + Page.PICTURE_AT - 3f * far).dp.toPx()
    val at = IntOffset((x - w / 2).roundToInt(), (y - h / 2).roundToInt())
    val area = IntSize(w.roundToInt(), h.roundToInt())
    if (mirror != null && far > 0.4f) {
        val deep = (w * mirror.height / mirror.width).roundToInt()
        drawImage(mirror, dstOffset = IntOffset(at.x, at.y + area.height + 3.dp.roundToPx()), dstSize = IntSize(area.width, deep), alpha = (far - 0.4f) / 0.6f * shown)
    }
    if (picture != null) drawImage(picture, dstOffset = at, dstSize = area, alpha = shown, colorFilter = if (far > 0.01f) ColorFilter.tint(Color.Black.copy(alpha = 0.38f * far), BlendMode.SrcAtop) else null)
    val big = 1f - far * 2.2f
    if (big > 0.01f) {
        val t = words.title(name)
        val s = words.detail(detail)
        val shift = (d * 120f).dp.toPx()
        drawText(t, Color.White, Offset(size.width / 2 + shift - t.size.width / 2f, (top + 436f).dp.toPx() - t.size.height / 2f), alpha = big)
        drawText(s, Riggy.Dim, Offset(size.width / 2 + shift - s.size.width / 2f, (top + 457.5f).dp.toPx() - s.size.height / 2f), alpha = big)
    }
    val small = (far - 0.5f) * 2f * shown
    if (small > 0.01f) {
        val t = words.caption(name)
        drawText(t, Riggy.Dim, Offset(x - t.size.width / 2f, y + h / 2 + 22.dp.toPx() - t.size.height / 2f), alpha = small)
    }
}

/** Every word on the page is measured once and then only drawn. */
private class Words(private val measurer: TextMeasurer, private val density: Density) {
    class Line(val title: TextLayoutResult, val under: TextLayoutResult?, val count: TextLayoutResult?)
    private val kept = HashMap<String, TextLayoutResult>()
    private val lines = LinkedHashMap<String, Line>()
    private val number = NumberFormat.getIntegerInstance()

    private fun once(text: String, style: TextStyle) = kept.getOrPut("${style.fontSize}|$text") {
        if (kept.size > 120) kept.clear()
        measurer.measure(text, style, maxLines = 1, softWrap = false, density = density)
    }
    fun title(t: String) = once(t, TextStyle(fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, fontSize = 26.sp))
    fun caption(t: String) = once(t, TextStyle(fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, fontSize = 16.sp))
    fun detail(t: String) = once(t, TextStyle(fontFamily = Faces.Text, fontSize = 13.sp))

    /** A line of the list. A long name gets smaller, and then a second line: it's always all there. */
    fun line(r: HomeRow): Line {
        val key = "${r.title}|${r.count}|${r.under}|${r.inside}|${r.opens != null}"
        lines[key]?.let { return it }
        if (lines.size > 240) lines.keys.take(120).toList().forEach { lines.remove(it) }
        return measure(r).also { lines[key] = it }
    }

    private fun measure(r: HomeRow): Line {
        val base = TextStyle(fontFamily = Faces.Text, fontWeight = FontWeight.Medium)
        val count = r.count?.let { measurer.measure(number.format(it), base.copy(fontSize = 12.5.sp, fontWeight = FontWeight.Normal), maxLines = 1, softWrap = false, density = density) }
        // It grows a little on its way to the middle.
        val room = with(density) { (WIDTH - r.start - r.end - 10f).dp.toPx() }
        val wide = ((room - (count?.size?.width ?: 0)) / GROWS).toInt().coerceAtLeast(10)
        if (r.under.isNotEmpty()) {
            val t = measurer.measure(r.title, base.copy(fontSize = 15.sp), maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis, constraints = Constraints(maxWidth = wide), density = density)
            val u = measurer.measure(r.under, base.copy(fontSize = 11.5.sp, fontWeight = FontWeight.Normal), maxLines = 1, softWrap = false, overflow = TextOverflow.Ellipsis, constraints = Constraints(maxWidth = wide), density = density)
            return Line(t, u, count)
        }
        for (size in floatArrayOf(16.5f, 15.2f, 14f)) {
            val t = measurer.measure(r.title, base.copy(fontSize = size.sp), maxLines = 1, softWrap = false, density = density)
            if (t.size.width <= wide) return Line(t, null, count)
        }
        return Line(measurer.measure(r.title, base.copy(fontSize = 13.sp, lineHeight = 15.sp), maxLines = 2, overflow = TextOverflow.Ellipsis, constraints = Constraints(maxWidth = wide), density = density), null, count)
    }
    companion object {
        const val GROWS = 1.08f
        /** What a line has for everything in it. */
        const val WIDTH = 250f
    }
}

/** What stands before a line's name, and after its count. */
private val HomeRow.marked: Boolean get() = icon != null || (place != null && !(inside && place.isEmpty()))
private val HomeRow.start: Float get() = (if (inside) 13f else 0f) + if (marked) 31f else 0f
private val HomeRow.end: Float get() = if (opens != null) 17f else 0f

@Composable
private fun WheelView(vm: AppViewModel, home: HomeState, i: Int, width: Dp, top: Dp, words: Words) {
    val section = boxSection(i)
    val wheel = home.wheel(section)
    val rows by remember(section, wheel) { derivedStateOf { homeRows(vm, section, wheel) } }
    val new = rows
    SideEffect { wheel.show(new) }
    LaunchedEffect(wheel) { launch { wheel.reveal.run() }; wheel.turn.run() }
    val icons = remember(new) { new.mapNotNull { it.icon }.distinct() }
    val painters = HashMap<ImageVector, VectorPainter>()
    for (v in icons) key(v) { painters[v] = rememberVectorPainter(v) }
    val sheet = picture(R.drawable.flags)
    val globe = rememberVectorPainter(Icons.Outlined.Public)
    val dots = rememberVectorPainter(Icons.Outlined.MoreHoriz)
    // Measured while nothing moves, so the first turn doesn't have to wait for it.
    LaunchedEffect(new, words) { delay(120); for (n in wheel.at - 5..wheel.at + 5) { wheel.row(n)?.let { words.line(it) }; yield() } }
    // On a phone the page is narrower than that, and the list stands in its middle all the same.
    val wide = minOf(Page.List, width)
    Canvas(Modifier.offset(x = (width - wide) / 2, y = top - Page.LIST_ABOVE.dp).size(wide, (Page.LIST_ABOVE * 2 + Page.WHEEL_HEIGHT + Page.WHEEL_TOP).dp).graphicsLayer { }) {
        val d = i - home.slide.value
        val shown = 1f - abs(d) * 2.2f
        val middle = Offset(size.width / 2, (Page.LIST_ABOVE + Page.WHEEL_TOP + Page.WHEEL_HEIGHT / 2).dp.toPx())
        if (shown <= 0.01f || wheel.rows.isEmpty()) return@Canvas
        val turn = wheel.turn.value
        val shift = (d * 40f).dp.toPx()
        val room = Words.WIDTH.dp.toPx()
        val come = wheel.reveal.value
        for (n in floor(turn).toInt() - 4..ceil(turn).toInt() + 4) {
            val row = wheel.row(n) ?: continue
            val off = n - turn
            val near = 1f - min(1f, abs(off))
            val y = middle.y + (off * Page.LINE + 5f * off.coerceIn(-1f, 1f)).dp.toPx()
            val fade = ((Page.WHEEL_HEIGHT / 2 - abs(y - middle.y).toDp().value) / 52f).coerceIn(0f, 1f) * shown * (come + (1f - come) * near)
            if (fade <= 0.01f) continue
            line(row, words, room, middle.x - room / 2 + shift, y, near, fade, painters, sheet, globe, dots)
        }
        // More above, more below: between the last line and the edge, clear of both.
        val more = Color(0xFFD6CFCB)
        val gap = (Page.WHEEL_HEIGHT / 2).dp.toPx()
        if (wheel.round || turn > 0.5f) chevron(Offset(middle.x, middle.y - gap), -1f, more.copy(alpha = 0.8f * shown))
        if (wheel.round || turn < wheel.rows.lastIndex - 0.5f) chevron(Offset(middle.x, middle.y + gap), 1f, more.copy(alpha = 0.8f * shown))
    }
}
private fun DrawScope.chevron(at: Offset, way: Float, colour: Color) {
    val w = 10.dp.toPx()
    val h = 5.dp.toPx() * way
    val s = 2.2.dp.toPx()
    drawLine(colour, Offset(at.x - w, at.y - h / 2), Offset(at.x, at.y + h / 2), s, StrokeCap.Round)
    drawLine(colour, Offset(at.x, at.y + h / 2), Offset(at.x + w, at.y - h / 2), s, StrokeCap.Round)
}

/** A line of the list. [near] is 1 in the red bar and 0 a line away from it. */
private fun DrawScope.line(
    row: HomeRow, words: Words, room: Float, left: Float, y: Float, near: Float, alpha: Float,
    painters: Map<ImageVector, VectorPainter>, sheet: ImageBitmap?, globe: VectorPainter, dots: VectorPainter
) {
    val z = 1f + (Words.GROWS - 1f) * near
    val colour = lerp(Riggy.Muted, Color.White, near)
    val ink = words.line(row)
    if (row.quiet) {
        drawText(ink.title, Riggy.Muted, Offset(left + room / 2 - ink.title.size.width / 2f, y - ink.title.size.height / 2f), alpha = alpha)
        return
    }
    val text = left + row.start.dp.toPx()
    if (row.marked) {
        val side = 20.dp.toPx() * z
        val x = text - 31.dp.toPx()
        val cell = if (row.icon == null) row.place?.let { Names.flag(it) }?.let { Flags.cell(it) } else null
        if (cell != null) { if (sheet != null) flag(sheet, cell, Offset(x, y - side / 2), side, alpha) }
        else (if (row.icon != null) painters[row.icon] else if (row.place.isNullOrEmpty()) dots else globe)?.let { painter ->
            val tint = if (row.red) lerp(Riggy.AccentBright, Color.White, near) else colour
            // Drawn at one size and made larger from there: at every other size it would have to be worked out again.
            val even = 20.dp.toPx()
            withTransform({ translate(x, y - side / 2); scale(z, z, Offset.Zero) }) { with(painter) { draw(Size(even, even), alpha, ColorFilter.tint(tint)) } }
        }
    }
    val end = left + room - row.end.dp.toPx()
    withTransform({ scale(z, z, Offset(text, y)) }) {
        val both = ink.title.size.height + (ink.under?.size?.height ?: 0)
        drawText(ink.title, colour, Offset(text, y - both / 2f), alpha = alpha)
        ink.under?.let { drawText(it, lerp(Riggy.Dim, Color(0xE6FFFFFF), near), Offset(text, y - both / 2f + ink.title.size.height), alpha = alpha) }
    }
    ink.count?.let { drawText(it, lerp(Riggy.Dim, Color(0xE6FFFFFF), near), Offset(end - it.size.width, y - it.size.height / 2f), alpha = alpha) }
    if (row.opens != null) {
        val c = lerp(Riggy.Dim, Color.White, near).copy(alpha = alpha)
        val cx = left + room - 4.dp.toPx()
        val a = 4.dp.toPx()
        val b = 2.2.dp.toPx()
        val s = 1.8.dp.toPx()
        val h = if (row.opens) -b else b
        drawLine(c, Offset(cx - a, y - h), Offset(cx, y + h), s, StrokeCap.Round)
        drawLine(c, Offset(cx, y + h), Offset(cx + a, y - h), s, StrokeCap.Round)
    }
}

// ---------- beside the list ----------

@Composable
private fun BigClock(use24h: Boolean, z: Float) {
    var now by remember { mutableLongStateOf(System.currentTimeMillis()) }
    LaunchedEffect(Unit) { while (true) { delay(60_000 - System.currentTimeMillis() % 60_000 + 20); now = System.currentTimeMillis() } }
    val locale = Locale.getDefault()
    val metal = TextStyle(brush = Riggy.MetalText)
    Row {
        Text(
            SimpleDateFormat(if (use24h) "HH:mm" else "h:mm", locale).format(Date(now)), style = metal, fontFamily = Faces.Wide, fontWeight = FontWeight.SemiBold,
            fontSize = (62 * z).sp, lineHeight = (62 * z).sp, letterSpacing = (-1.5 * z).sp, maxLines = 1, softWrap = false, modifier = Modifier.alignByBaseline()
        )
        if (!use24h) Text(SimpleDateFormat("a", locale).format(Date(now)).uppercase(), color = Riggy.Muted, fontFamily = Faces.Wide, fontWeight = FontWeight.SemiBold, fontSize = (20 * z).sp, maxLines = 1, modifier = Modifier.padding(start = 8.dp).alignByBaseline())
    }
    Text(SimpleDateFormat("EEEE d MMMM", locale).format(Date(now)), color = Riggy.Muted, fontSize = 16.sp, lineHeight = 20.sp, maxLines = 1, softWrap = false, modifier = Modifier.padding(start = 1.dp, top = 4.dp))
}

/** What to do first, or why there are no channels; the list offers the way on. */
@Composable
private fun Trouble(vm: AppViewModel) {
    val failed = (vm.live as? Load.Failed)?.message
    val p = vm.activePlaylist
    val words = if (p == null) "Add the login or M3U link from your TV provider, here or from your phone, and everything appears on this page."
        else failed ?: remember(p.expiresAt, rememberNow() / 3_600_000) { XtreamParser.ending(p.expiresAt, System.currentTimeMillis()) } ?: return
    Text(words, color = if (p == null) Riggy.Muted else Riggy.Amber, fontSize = 15.sp, lineHeight = 20.sp, maxLines = 6, overflow = TextOverflow.Ellipsis, modifier = Modifier.width(252.dp).padding(top = 20.dp))
}

/** What's playing, while something is; otherwise the weather. */
@Composable
private fun SideWindow(vm: AppViewModel, width: Dp) {
    val item = vm.playback.current?.takeIf { vm.playback.isOpen }
    if (item == null) { WeatherWindow(vm, width); return }
    val shape = RoundedCornerShape(20.dp)
    val ui = vm.playback.ui
    Column(Modifier.width(width).background(Color(0xE6090708), shape).border(1.dp, Riggy.Metal, shape).padding(8.dp)) {
        Box(Modifier.fillMaxWidth().aspectRatio(16f / 9f).background(Color.Black).pictureHere(vm.picturePlace))
        Column(Modifier.height(50.dp).padding(horizontal = 6.dp), verticalArrangement = Arrangement.Center) {
            Text(if (item.isLive) Tidy.channel(item.title).title else item.title, color = Color.White, fontSize = 14.sp, lineHeight = 18.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(ui.error?.let { "Stopped" } ?: "Menu (≡) turns it off", color = Riggy.Dim, fontSize = 12.sp, lineHeight = 16.sp, maxLines = 1)
        }
    }
}

private fun skyPicture(s: Sky): Int = when (s) {
    Sky.CLEAR_DAY -> R.drawable.sky_0
    Sky.CLEAR_NIGHT -> R.drawable.sky_1
    Sky.PART_DAY -> R.drawable.sky_2
    Sky.PART_NIGHT -> R.drawable.sky_3
    Sky.CLOUD -> R.drawable.sky_4
    Sky.RAIN -> R.drawable.sky_5
    Sky.THUNDER -> R.drawable.sky_6
    Sky.SNOW -> R.drawable.sky_7
    Sky.FOG -> R.drawable.sky_8
}

@Composable
private fun WeatherWindow(vm: AppViewModel, width: Dp) {
    LaunchedEffect(vm.settings.weather, vm.settings.town) { vm.followWeather() }
    val now = rememberNow()
    val town = vm.town
    val hour = vm.weather?.at(now)
    val sky = hour?.let { picture(skyPicture(it.sky)) }
    // It isn't there until there is something to show, and then it comes up out of the dark.
    val shown by animateFloatAsState(if (hour != null && sky != null) 1f else 0f, tween(700), label = "weather")
    if (hour == null || town == null || sky == null || !vm.settings.weather) return
    val density = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(density.density * (width / 212.dp), 1f)) {
        Box(Modifier.size(212.dp, 176.dp).graphicsLayer { alpha = shown }.semantics(mergeDescendants = true) { }) {
            Image(sky, null, Modifier.fillMaxSize())
            Text(town.name, color = Color(0xFFE8E2DF), fontSize = 14.sp, lineHeight = 18.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(start = 18.dp, top = 13.dp, end = 18.dp))
            Text(Weather.degrees(hour.celsius, town.country), color = Color.White, fontFamily = Faces.Wide, fontWeight = FontWeight.SemiBold, fontSize = 52.sp, lineHeight = 54.sp, letterSpacing = (-1).sp, maxLines = 1, softWrap = false, modifier = Modifier.offset(16.dp, 38.dp))
            Text(hour.words, color = Color.White, fontSize = 16.sp, lineHeight = 20.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, modifier = Modifier.offset(18.dp, 97.dp))
            Row(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(start = 18.dp, end = 18.dp, bottom = 13.dp), horizontalArrangement = Arrangement.SpaceBetween) {
                for (t in listOf("Feels ${Weather.degrees(hour.feels, town.country)}", Weather.wind(hour.wind, town.country), "${hour.humidity}%")) Text(t, color = Riggy.Muted, fontSize = 12.5.sp, lineHeight = 16.sp, maxLines = 1)
            }
        }
    }
}
