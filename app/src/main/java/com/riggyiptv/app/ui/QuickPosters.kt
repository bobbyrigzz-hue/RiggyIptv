@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas as BitmapCanvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.drawable.BitmapDrawable
import android.os.SystemClock
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.imageLoader
import coil.request.CachePolicy
import coil.request.ImageRequest
import coil.request.SuccessResult
import coil.size.Scale
import com.riggyiptv.app.core.Tidy
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// Pages of posters for the remote control, made like the lists in Quick.kt: one control and one drawing. The posters
// around the remote are fetched, cut to size and rounded away from the screen's thread, and then only drawn.

/** Where the remote is on a page of posters. */
class Field {
    var at by mutableIntStateOf(0); private set
    val row = Glide(0f, 20f)
    val column = Glide(0f, 26f)
    var key: String? = null
    var placed = false
    var way = 1; private set

    fun to(i: Int, across: Int) { if (i / across != at / across) way = if (i > at) 1 else -1; at = i; placed = true; row.to((i / across).toFloat()); column.to((i % across).toFloat()) }
    fun jump(i: Int, across: Int) { at = i; placed = true; row.jump((i / across).toFloat()); column.jump((i % across).toFloat()) }
    val still: Boolean get() = row.still
}

/** What a poster's card says. */
class Poster(val key: String, val title: String, val under: String, val image: String)

private const val SPACE = 12f
private const val BETWEEN = 14f
private const val WORDS = 63f
private const val TOP = 8f
private const val END = 26f
private const val GROW = 0.06f

private class CardInk(val key: String, val image: String, val title: TextLayoutResult, val under: TextLayoutResult?, val initials: TextLayoutResult)

class ShownPoster(val image: ImageBitmap, val since: Long)

/** The last posters that were looked at, so that they are there when the page comes back. */
object PosterMemory {
    private const val MOST = 40
    /** The ones that were on the screen last come last. */
    private val kept = LinkedHashMap<String, ShownPoster>(80, 0.75f, true)
    fun get(url: String): ShownPoster? = kept[url]
    fun put(url: String, p: ShownPoster) { kept[url] = p; shorten(MOST) }
    /** Keeps only what can be on the screen. */
    fun forget() = shorten(16)
    private fun shorten(to: Int) { while (kept.size > to) kept.remove(kept.keys.first()) }
}

/** The posters that are near, ready to be drawn. */
private class PosterShelf(private val context: Context, private val scope: CoroutineScope, private val width: Int, private val height: Int, private val corner: Float) {
    private val jobs = HashMap<String, Job>()
    private val failed = HashSet<String>()
    /** Goes up with every poster that arrives. */
    var arrived by mutableIntStateOf(0); private set

    fun get(url: String): ShownPoster? = PosterMemory.get(url)?.takeIf { it.image.width == width }

    /** Fetches these, the first ones first, and stops fetching any others. */
    fun want(urls: List<String>) {
        val set = urls.toHashSet()
        jobs.keys.filter { it !in set }.forEach { jobs.remove(it)?.cancel() }
        for (u in urls) {
            if (u.isBlank() || u in failed || u in jobs || get(u) != null) continue
            jobs[u] = scope.launch {
                try {
                    val image = withContext(Dispatchers.IO) { fetch(u) }
                    if (image == null) { if (failed.size > 500) failed.clear(); failed += u } else {
                        PosterMemory.put(u, ShownPoster(image, SystemClock.uptimeMillis()))
                        arrived++
                    }
                } catch (e: CancellationException) { throw e } catch (_: Throwable) { failed += u }
                jobs.remove(u)
            }
        }
    }

    private suspend fun fetch(url: String): ImageBitmap? {
        val r = context.imageLoader.execute(
            ImageRequest.Builder(context).data(url).size(width, height).scale(Scale.FILL).allowHardware(false).memoryCachePolicy(CachePolicy.DISABLED).build()
        ) as? SuccessResult ?: return null
        val from = (r.drawable as? BitmapDrawable)?.bitmap ?: return null
        val out = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        // As large as it takes to fill the card, from the middle, with the card's two upper corners.
        val z = max(width / from.width.toFloat(), height / from.height.toFloat())
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG).apply {
            shader = BitmapShader(from, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply { setLocalMatrix(Matrix().apply { setScale(z, z); postTranslate((width - from.width * z) / 2, (height - from.height * z) / 2) }) }
        }
        val c = corner
        BitmapCanvas(out).drawPath(Path().apply { addRoundRect(RectF(0f, 0f, width.toFloat(), height.toFloat()), floatArrayOf(c, c, c, c, 0f, 0f, 0f, 0f), Path.Direction.CW) }, paint)
        out.prepareToDraw()
        return out.asImageBitmap()
    }
}

private fun letters(title: String): String =
    title.split(' ', '-', ':', '|').filter { it.isNotBlank() && it[0].isLetterOrDigit() }.take(2).joinToString("") { it.take(1).uppercase() }.ifBlank { "TV" }

/**
 * Posters in rows. [first] is what the page is asked for when it opens ("first:MOVIES"); "[prefix]:" and a poster's
 * key bring the remote back to that one.
 */
@Composable
fun PosterField(
    vm: AppViewModel, count: Int, field: Field, prefix: String, first: String, posterAt: (Int) -> Poster, find: (String) -> Int, modifier: Modifier,
    onMenu: (Int) -> Unit, onOk: (Int) -> Unit
) {
    val pen = rememberPen()
    val context = LocalContext.current.applicationContext
    val density = LocalDensity.current.density
    BoxWithConstraints(modifier) {
        val across = max(1, floor((maxWidth.value - 18f + SPACE) / (108f + SPACE)).toInt())
        val wide = (maxWidth.value - 18f - SPACE * (across - 1)) / across
        val high = wide * 1.5f
        val card = high + WORDS
        val pitch = card + BETWEEN
        val rows = (count + across - 1) / across
        val seen = (maxHeight.value / pitch).toInt() + 2
        val requester = remember { FocusRequester() }
        var focused by remember { mutableStateOf(false) }
        val open = rememberUpdatedState(onOk)
        val menu = rememberUpdatedState(onMenu)
        val item = rememberUpdatedState(posterAt)
        val size = rememberUpdatedState(count)
        val columns = rememberUpdatedState(across)

        remember(count, across, find) {
            // The same poster as before if it's still here, otherwise as near as can be.
            val i = field.key?.let(find) ?: -1
            field.jump(if (i >= 0) i else field.at.coerceIn(0, max(0, count - 1)), across)
        }
        val ready = remember(posterAt, count, wide, pen) {
            val room = pen.px(wide - 16f).toInt()
            Ready(count) { i ->
                val p = posterAt(i)
                CardInk(
                    p.key, p.image, pen.write(Tidy.film(p.title).title, 13.sp, FontWeight.SemiBold, room, 2, 17.sp), p.under.ifBlank { null }?.let { pen.write(it, 13.sp, FontWeight.Normal, room) },
                    pen.write(letters(p.title), 18.sp, FontWeight.Bold)
                )
            }.also { r -> val top = max(0, field.at / across - 1) * across; for (i in top until min(count, top + across * (seen + 1))) r.ready(i) }
        }
        val scope = androidx.compose.runtime.rememberCoroutineScope()
        val shelf = remember(wide, density) { PosterShelf(context, scope, pen.px(wide).roundToInt(), pen.px(high).roundToInt(), pen.px(10f)) }

        fun scroll(row: Float, view: Float): Float = (TOP + row * pitch + card / 2 - view / 2).coerceIn(0f, max(0f, TOP + rows * pitch - BETWEEN + END - view))
        fun named(i: Int) { val k = item.value(i).key; field.key = k; vm.focus.last = "$prefix:$k" }
        fun go(i: Int): Boolean { if (i == field.at || i !in 0 until size.value) return false; field.to(i, columns.value); named(i); return true }

        fun press(e: KeyEvent): Boolean {
            val down = e.type == KeyEventType.KeyDown
            val again = e.nativeKeyEvent.repeatCount
            val n = columns.value
            val at = field.at
            val last = size.value - 1
            val far = if (again < 12) 1 else if (again < 30) 2 else 4
            return when (e.key) {
                Key.DirectionUp -> { if (!down) true else go((at - n * far).let { if (it < 0) at % n else it }) || again > 0 }
                Key.DirectionDown -> { if (!down) true else { if (at / n < last / n) go(min(last, at + n * far)); true } }
                Key.DirectionLeft -> if (at % n == 0) false else { if (down) go(at - 1); true }
                Key.DirectionRight -> { if (down && at % n < n - 1) go(at + 1); true }
                Key.ChannelUp, Key.PageUp -> { if (down) go(max(at % n, at - n * 2)); true }
                Key.ChannelDown, Key.PageDown -> { if (down) go(min(last, at + n * 2)); true }
                Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> { if (down && again == 0 && at <= last) { vm.handled = e.nativeKeyEvent.keyCode; open.value(at) }; true }
                Key.Menu -> { if (down && again == 0 && at <= last) menu.value(at); true }
                else -> false
            }
        }

        LaunchedEffect(field) { launch { field.column.run() }; field.row.run() }
        LaunchedEffect(field, ready, shelf, seen) {
            snapshotFlow { field.at / across }.collectLatest { r ->
                withContext(Ready.thread) { ready.around(r * across + across / 2, field.way, across * seen) }
                if (ready.missed) { ready.missed = false; ready.fresh++ }
                // Going fast, only where it stops is worth fetching for.
                delay(if (field.still) 0 else 70)
                val want = ArrayList<String>()
                for (k in intArrayOf(0, field.way, -field.way, 2 * field.way, 3 * field.way)) for (i in (r + k) * across until (r + k + 1) * across) if (i in 0 until count) want += posterAt(i).image
                shelf.want(want)
            }
        }
        // Posters come up out of the dark rather than all at once.
        var tick by remember { mutableIntStateOf(0) }
        LaunchedEffect(shelf) { snapshotFlow { shelf.arrived }.collectLatest { val end = SystemClock.uptimeMillis() + RISE + 30; while (SystemClock.uptimeMillis() < end) withFrameNanos { tick++ } } }

        val pending = vm.focus.pending
        val asked = remember { longArrayOf(-1_000) }
        LaunchedEffect(pending, count) {
            if (pending == null || (pending != first && !pending.startsWith("$prefix:"))) return@LaunchedEffect
            if (pending != first) find(pending.substring(prefix.length + 1)).let { if (it >= 0 && it != field.at) field.jump(it, across) }
            withFrameNanos { }
            asked[0] = SystemClock.uptimeMillis()
            runCatching { requester.requestFocus() }
            if (vm.focus.pending == pending) vm.focus.pending = null
        }
        DisposableEffect(field) { onDispose { vm.anyPace(field, false) } }

        val heart = remember(density) { Stamps.of(Icons.Filled.Favorite, pen.px(18f).roundToInt()) }
        val liked = vm.favouriteKeys
        Canvas(Modifier.fillMaxSize().clipToBounds().graphicsLayer { }.pointerInput(count, across, field) {
            detectTapGestures { p ->
                val y = p.y / density + scroll(field.at / across.toFloat(), this.size.height / density) - TOP
                val x = p.x / density - 6f
                val i = floor(y / pitch).toInt() * across + floor(x / (wide + SPACE)).toInt().coerceIn(0, across - 1)
                if (i in 0 until count) { go(i); open.value(i) }
            }
        }) {
            ready.fresh; tick
            val row = field.row.value
            val column = field.column.value
            val view = this.size.height / density
            val up = (scroll(row, view) * density).roundToInt()
            val top = floor((up / density - TOP) / pitch).toInt().coerceAtLeast(0)
            val now = SystemClock.uptimeMillis()
            fun near(i: Int) = if (!focused) 0f else (1f - min(1f, abs(i / across - row))) * (1f - min(1f, abs(i % across - column)))
            // The one the remote is on is larger than the others, so it comes last.
            for (pass in 0..1) for (r in top..min(rows - 1, top + seen)) for (c in 0 until across) {
                val i = r * across + c
                if (i >= count) break
                val n = near(i)
                if ((n > 0.5f) != (pass == 1)) continue
                val x = ((6f + c * (wide + SPACE)) * density).roundToInt().toFloat()
                val y = ((TOP + r * pitch) * density).roundToInt() - up.toFloat()
                if (y > this.size.height) break
                val ink = ready.get(i)
                card(ink, ink?.let { shelf.get(it.image) }, now, x, y, wide * density, high * density, card * density, n, if (ink != null && liked.isNotEmpty() && ink.key in liked) heart else null)
            }
        }
        Box(
            Modifier
                .layout { m, c ->
                    val here = focused
                    val w = (wide * density).roundToInt()
                    val p = m.measure(if (here) Constraints.fixed(w, (card * density).roundToInt()) else Constraints.fixed(c.maxWidth, c.maxHeight))
                    layout(c.maxWidth, c.maxHeight) {
                        val at = field.at
                        if (here) p.place(((6f + at % across * (wide + SPACE)) * density).roundToInt(), ((TOP + at / across * pitch - scroll((at / across).toFloat(), c.maxHeight / density)) * density).roundToInt()) else p.place(0, 0)
                    }
                }
                .focusRequester(requester)
                .onFocusChanged {
                    vm.anyPace(field, it.isFocused)
                    focused = it.isFocused
                    if (it.isFocused && field.at in 0 until size.value) named(field.at)
                }
                .onPreviewKeyEvent { press(it) }
                .focusable()
                .semantics { contentDescription = if (field.at in 0 until size.value) Tidy.film(item.value(field.at).title).title else ""; onClick("Open") { open.value(field.at); true } }
        )
    }
}

private const val RISE = 220L

private fun DrawScope.card(ink: CardInk?, poster: ShownPoster?, now: Long, x: Float, y: Float, w: Float, h: Float, all: Float, near: Float, heart: ImageBitmap?) {
    val z = 1f + GROW * near
    withTransform({ if (near > 0f) scale(z, z, Offset(x + w / 2, y + all / 2)) }) {
        val r = CornerRadius(10.dp.toPx())
        drawRoundRect(if (near > 0.5f) Riggy.Panel2 else Riggy.Panel, Offset(x, y), Size(w, all), r)
        val shown = if (poster == null) 0f else ((now - poster.since) / RISE.toFloat()).coerceIn(0f, 1f)
        if (shown < 1f) {
            // Until the poster is there: its first letters.
            drawRoundRect(Riggy.Panel2, Offset(x, y), Size(w, h), r)
            ink?.initials?.let { drawText(it, Color.White, Offset(x + (w - it.size.width) / 2, y + (h - it.size.height) / 2), alpha = 0.55f) }
        }
        if (poster != null) drawImage(poster.image, Offset(x, y), alpha = shown)
        if (heart != null) drawImage(heart, Offset(x + w - 6.dp.toPx() - heart.width, y + 6.dp.toPx()), colorFilter = ColorFilter.tint(Riggy.AccentBright))
        if (ink != null) {
            val left = x + 8.dp.toPx()
            val line = y + h + 6.dp.toPx()
            drawText(ink.title, Color.White, Offset(left, line))
            ink.under?.let { drawText(it, Riggy.Dim, Offset(left, line + 34.dp.toPx())) }
        }
        if (near < 0.99f) drawRoundRect(Color(0x33CEC7C3), Offset(x + 0.5f, y + 0.5f), Size(w - 1f, all - 1f), r, Stroke(1.dp.toPx()), alpha = 1f - near)
        if (near > 0.01f) { val s = 3.dp.toPx(); drawRoundRect(Riggy.Focus, Offset(x + s / 2, y + s / 2), Size(w - s, all - s), CornerRadius(10.dp.toPx() - s / 2), Stroke(s), alpha = near) }
    }
}
