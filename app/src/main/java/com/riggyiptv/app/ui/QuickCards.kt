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
import androidx.compose.runtime.rememberCoroutineScope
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
import androidx.compose.ui.graphics.Brush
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
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.imageLoader
import coil.request.CachePolicy
import coil.request.ImageRequest
import coil.request.SuccessResult
import coil.size.Scale
import com.riggyiptv.app.R
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.core.Names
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

// Pages of cards for the remote control, made like the lists in Quick.kt: one control and one drawing. The pictures
// around the remote are fetched, cut to size and rounded away from the screen's thread, and then only drawn.

/** Where the remote is on a page of cards. */
class Field {
    var at by mutableIntStateOf(0); private set
    val row = Glide(0f, 20f)
    val column = Glide(0f, 26f)
    var key: String? = null
    var way = 1; private set

    fun to(i: Int, across: Int) { if (i / across != at / across) way = if (i > at) 1 else -1; at = i; row.to((i / across).toFloat()); column.to((i % across).toFloat()) }
    fun jump(i: Int, across: Int) { at = i; row.jump((i / across).toFloat()); column.jump((i % across).toFloat()) }
    val still: Boolean get() = row.still
}

// ---------- pictures ----------

class ShownPicture(val image: ImageBitmap, val since: Long)

/** The last pictures that were looked at, so that they are there when a page comes back. Only for the screen's thread. */
object PictureMemory {
    private const val MOST = 14_000_000
    /** The ones that were on the screen last come last. */
    private val kept = LinkedHashMap<String, ShownPicture>(120, 0.75f, true)
    private var size = 0
    private fun bytes(p: ShownPicture) = p.image.width * p.image.height * 4
    fun get(url: String): ShownPicture? = kept[url]
    fun put(url: String, p: ShownPicture) { kept.put(url, p)?.let { size -= bytes(it) }; size += bytes(p); shorten(MOST) }
    /** Keeps only what can be on the screen. */
    fun forget() = shorten(MOST * 2 / 5)
    private fun shorten(to: Int) { while (size > to && kept.isNotEmpty()) kept.remove(kept.keys.first())?.let { size -= bytes(it) } }
}

/**
 * Fetches the pictures that are near and makes them ready to be drawn. A poster fills its place and has the upper
 * corners of its card; a channel's logo is shown whole.
 */
class PictureShelf(private val context: Context, private val scope: CoroutineScope, private val width: Int, private val height: Int, private val corner: Float, private val whole: Boolean) {
    private val jobs = HashMap<String, Job>()
    private val failed = HashSet<String>()
    /** Goes up with every picture that arrives. */
    var arrived by mutableIntStateOf(0); private set

    fun get(url: String): ShownPicture? = PictureMemory.get(url)?.takeIf { it.image.width == width && it.image.height == height }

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
                        PictureMemory.put(u, ShownPicture(image, SystemClock.uptimeMillis()))
                        arrived++
                    }
                } catch (e: CancellationException) { throw e } catch (_: Throwable) { failed += u }
                jobs.remove(u)
            }
        }
    }

    private suspend fun fetch(url: String): ImageBitmap? {
        val r = context.imageLoader.execute(
            ImageRequest.Builder(context).data(url).size(width, height).scale(if (whole) Scale.FIT else Scale.FILL).allowHardware(false).memoryCachePolicy(CachePolicy.DISABLED).build()
        ) as? SuccessResult ?: return null
        val from = (r.drawable as? BitmapDrawable)?.bitmap ?: return null
        val out = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val a = width / from.width.toFloat()
        val b = height / from.height.toFloat()
        // As large as it takes to fill the place, or as fits in it; in the middle either way.
        val z = if (whole) min(a, b) else max(a, b)
        val place = RectF(0f, 0f, width.toFloat(), height.toFloat())
        if (whole) place.inset((width - from.width * z) / 2, (height - from.height * z) / 2)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG or Paint.DITHER_FLAG).apply {
            shader = BitmapShader(from, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply { setLocalMatrix(Matrix().apply { setScale(z, z); postTranslate((width - from.width * z) / 2, (height - from.height * z) / 2) }) }
        }
        val c = corner
        val d = if (whole) c else 0f
        BitmapCanvas(out).drawPath(Path().apply { addRoundRect(place, floatArrayOf(c, c, c, c, d, d, d, d), Path.Direction.CW) }, paint)
        out.prepareToDraw()
        return out.asImageBitmap()
    }
}

/** Pictures come up out of the dark rather than all at once: this counts while any of them does. */
@Composable
internal fun rising(shelf: PictureShelf): androidx.compose.runtime.IntState {
    val tick = remember { mutableIntStateOf(0) }
    LaunchedEffect(shelf) { snapshotFlow { shelf.arrived }.collectLatest { val end = SystemClock.uptimeMillis() + RISE + 30; while (SystemClock.uptimeMillis() < end) withFrameNanos { tick.intValue++ }; tick.intValue++ } }
    return tick
}

private const val RISE = 220L

internal fun ShownPicture?.risen(now: Long): Float = if (this == null) 0f else ((now - since) / RISE.toFloat()).coerceIn(0f, 1f)

internal fun letters(title: String): String =
    title.split(' ', '-', ':', '|').filter { it.isNotBlank() && it[0].isLetterOrDigit() }.take(2).joinToString("") { it.take(1).uppercase() }.ifBlank { "TV" }

// ---------- cards ----------

/** How many cards are side by side, how large they are and how far apart, in dp. */
class CardPlan(val across: Int, val wide: Float, val high: Float, val beside: Float, val below: Float) {
    val pitch: Float get() = high + below
    fun left(column: Int): Float = SIDE + column * (wide + beside)

    companion object {
        const val SIDE = 6f
        /** As many as fit when each is at least so wide. */
        fun of(width: Float, least: Float, beside: Float, below: Float, high: (Float) -> Float): CardPlan {
            val across = max(1, floor((width - 18f + beside) / (least + beside)).toInt())
            val wide = (width - 18f - beside * (across - 1)) / across
            return CardPlan(across, wide, high(wide), beside, below)
        }
    }
}

/** What there is on a page of cards. It's the same one for as long as the page shows the same things. */
internal class Hand<L : Any>(
    val count: Int,
    val key: (Int) -> String,
    val words: (Int) -> String,
    val find: (String) -> Int,
    /** The picture's address. */
    val picture: (Int) -> String,
    /** The words, ready to be drawn. Any thread. */
    val make: (Pen, CardPlan, Int) -> L
)

private const val TOP = 8f
private const val END = 24f

/**
 * Cards in rows. [first] is what the page is asked for when it opens ("first:MOVIES"); "[prefix]:" and a card's key
 * bring the remote back to that one. [card] draws one, with its upper left corner at 0, 0: "near" is 1 when the remote is on it.
 */
@Composable
internal fun <L : Any> CardField(
    vm: AppViewModel, hand: Hand<L>, field: Field, prefix: String, first: String, modifier: Modifier, grow: Float,
    plan: (Float) -> CardPlan, shelf: (Context, CoroutineScope, Pen, CardPlan) -> PictureShelf, onMenu: ((Int) -> Unit)?, onOk: (Int) -> Unit,
    card: DrawScope.(ink: L?, plan: CardPlan, picture: ShownPicture?, now: Long, near: Float, liked: Boolean, at: Int) -> Unit
) {
    val pen = rememberPen()
    val context = LocalContext.current.applicationContext
    val density = LocalDensity.current.density
    BoxWithConstraints(modifier) {
        val p = remember(maxWidth) { plan(maxWidth.value) }
        val across = p.across
        val rows = (hand.count + across - 1) / across
        val seen = (maxHeight.value / p.pitch).toInt() + 2
        val requester = remember { FocusRequester() }
        var focused by remember { mutableStateOf(false) }
        val held = rememberUpdatedState(hand)
        val open = rememberUpdatedState(onOk)
        val menu = rememberUpdatedState(onMenu)
        val columns = rememberUpdatedState(across)

        remember(hand, across) {
            // The same one as before if it's still here, otherwise as near as can be.
            val i = field.key?.let(hand.find) ?: -1
            field.jump(if (i >= 0) i else field.at.coerceIn(0, max(0, hand.count - 1)), across)
        }
        val ready = remember(hand, p, pen) {
            Ready(hand.count) { i -> hand.make(pen, p, i) }.also { r -> val top = max(0, field.at / across - 1) * across; for (i in top until min(hand.count, top + across * (seen + 1))) r.ready(i) }
        }
        val scope = rememberCoroutineScope()
        val pictures = remember(p, pen) { shelf(context, scope, pen, p) }

        fun scroll(row: Float, view: Float): Float = (TOP + row * p.pitch + p.high / 2 - view / 2).coerceIn(0f, max(0f, TOP + rows * p.pitch - p.below + END - view))
        fun named(i: Int) { val k = held.value.key(i); field.key = k; vm.focus.last = "$prefix:$k" }
        fun go(i: Int): Boolean { if (i == field.at || i !in 0 until held.value.count) return false; field.to(i, columns.value); named(i); return true }

        fun press(e: KeyEvent): Boolean {
            val down = e.type == KeyEventType.KeyDown
            val again = e.nativeKeyEvent.repeatCount
            val n = columns.value
            val at = field.at
            val last = held.value.count - 1
            val far = if (again < 12) 1 else if (again < 30) 2 else 4
            return when (e.key) {
                Key.DirectionUp -> { if (!down) true else go((at - n * far).let { if (it < 0) at % n else it }) || again > 0 }
                Key.DirectionDown -> { if (!down) true else { if (at / n < last / n) go(min(last, at + n * far)); true } }
                Key.DirectionLeft -> if (at % n == 0) false else { if (down) go(at - 1); true }
                Key.DirectionRight -> { if (down && at % n < n - 1) go(at + 1); true }
                Key.ChannelUp, Key.PageUp -> { if (down) go(max(at % n, at - n * 2)); true }
                Key.ChannelDown, Key.PageDown -> { if (down) go(min(last, at + n * 2)); true }
                Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> { if (down && again == 0 && at <= last) { vm.handled = e.nativeKeyEvent.keyCode; open.value(at) }; true }
                Key.Menu -> { val f = menu.value ?: return false; if (down && again == 0 && at <= last) f(at); true }
                else -> false
            }
        }

        LaunchedEffect(field) { launch { field.column.run() }; field.row.run() }
        LaunchedEffect(field, ready, pictures, seen) {
            snapshotFlow { field.at / across }.collectLatest { r ->
                withContext(Ready.thread) { ready.around(r * across + across / 2, field.way, across * seen) }
                if (ready.missed) { ready.missed = false; ready.fresh++ }
                // Going fast, only where it stops is worth fetching for.
                delay(if (field.still) 0 else 70)
                val want = ArrayList<String>()
                val far = max(2, seen / 2)
                for (k in 0..far + 2) for (s in if (k == 0) intArrayOf(0) else if (k > far) intArrayOf(k) else intArrayOf(k, -k)) {
                    val row = r + s * field.way
                    for (i in row * across until (row + 1) * across) if (i in 0 until hand.count) want += hand.picture(i)
                }
                pictures.want(want)
            }
        }
        val tick = rising(pictures)

        val pending = vm.focus.pending
        LaunchedEffect(pending, hand) {
            if (pending == null || (pending != first && !pending.startsWith("$prefix:"))) return@LaunchedEffect
            if (pending != first) hand.find(pending.substring(prefix.length + 1)).let { if (it >= 0 && it != field.at) field.jump(it, across) }
            withFrameNanos { }
            runCatching { requester.requestFocus() }
            if (vm.focus.pending == pending) vm.focus.pending = null
        }
        DisposableEffect(field) { onDispose { vm.anyPace(field, false) } }

        val liked = vm.favouriteKeys
        Canvas(Modifier.fillMaxSize().clipToBounds().graphicsLayer { }.pointerInput(hand, p, field) {
            detectTapGestures { t ->
                val y = t.y / density + scroll(field.at / across.toFloat(), this.size.height / density) - TOP
                val x = t.x / density - CardPlan.SIDE
                val i = floor(y / p.pitch).toInt() * across + floor(x / (p.wide + p.beside)).toInt().coerceIn(0, across - 1)
                if (i in 0 until hand.count) { go(i); open.value(i) }
            }
        }) {
            ready.fresh; tick.intValue
            val row = field.row.value
            val column = field.column.value
            val up = (scroll(row, this.size.height / density) * density).roundToInt()
            val top = floor((up / density - TOP) / p.pitch).toInt().coerceAtLeast(0)
            val now = SystemClock.uptimeMillis()
            fun near(i: Int) = if (!focused) 0f else (1f - min(1f, abs(i / across - row))) * (1f - min(1f, abs(i % across - column)))
            // The one the remote is on is larger than the others, so it comes last.
            for (pass in 0..1) for (r in top..min(rows - 1, top + seen)) for (c in 0 until across) {
                val i = r * across + c
                if (i >= hand.count) break
                val n = near(i)
                if ((n > 0.5f) != (pass == 1)) continue
                val x = (p.left(c) * density).roundToInt().toFloat()
                val y = ((TOP + r * p.pitch) * density).roundToInt() - up.toFloat()
                if (y > this.size.height) break
                val z = 1f + grow * n
                withTransform({ translate(x, y); if (n > 0f) scale(z, z, Offset(p.wide * density / 2, p.high * density / 2)) }) {
                    card(ready.get(i), p, pictures.get(hand.picture(i)), now, n, liked.isNotEmpty() && hand.key(i) in liked, i)
                }
            }
        }
        Box(
            Modifier
                .layout { m, c ->
                    val here = focused
                    val w = (p.wide * density).roundToInt()
                    val box = m.measure(if (here) Constraints.fixed(w, (p.high * density).roundToInt()) else Constraints.fixed(c.maxWidth, c.maxHeight))
                    layout(c.maxWidth, c.maxHeight) {
                        val at = field.at
                        if (here) box.place((p.left(at % across) * density).roundToInt(), ((TOP + at / across * p.pitch - scroll((at / across).toFloat(), c.maxHeight / density)) * density).roundToInt()) else box.place(0, 0)
                    }
                }
                .focusRequester(requester)
                .onFocusChanged {
                    vm.anyPace(field, it.isFocused)
                    focused = it.isFocused
                    if (it.isFocused && field.at in 0 until held.value.count) named(field.at)
                }
                .onPreviewKeyEvent { press(it) }
                .focusable()
                .semantics { contentDescription = if (field.at in 0 until held.value.count) held.value.words(field.at) else ""; onClick("Open") { open.value(field.at); true } }
        )
    }
}

/** A card's own edge, and the white one of the card the remote is on. */
private fun DrawScope.edges(w: Float, h: Float, corner: Float, near: Float) {
    if (near < 0.99f) drawRoundRect(Color(0x33CEC7C3), Offset(0.5f, 0.5f), Size(w - 1f, h - 1f), CornerRadius(corner), Stroke(1.dp.toPx()), alpha = 1f - near)
    if (near > 0.01f) { val s = 3.dp.toPx(); drawRoundRect(Riggy.Focus, Offset(s / 2, s / 2), Size(w - s, h - s), CornerRadius(corner - s / 2), Stroke(s), alpha = near) }
}

// ---------- posters ----------

private class PosterInk(val title: TextLayoutResult, val under: TextLayoutResult?, val initials: TextLayoutResult)

@Composable
internal fun PosterField(vm: AppViewModel, posters: Hand<out Any>, field: Field, prefix: String, first: String, modifier: Modifier, onMenu: (Int) -> Unit, done: (Int) -> Float = { 0f }, onOk: (Int) -> Unit) {
    val density = LocalDensity.current
    val heart = remember(density.density) { Stamps.of(Icons.Filled.Favorite, with(density) { 18.dp.roundToPx() }) }
    @Suppress("UNCHECKED_CAST")
    CardField(
        vm, posters as Hand<Any>, field, prefix, first, modifier, 0.06f, { w -> CardPlan.of(w, 108f, 12f, 14f) { it * 1.5f + 63f } },
        { context, scope, pen, p -> PictureShelf(context, scope, pen.px(p.wide).roundToInt(), pen.px(p.wide * 1.5f).roundToInt(), pen.px(10f), false) }, onMenu, onOk
    ) { l, p, picture, now, near, liked, at ->
        val ink = l as PosterInk?
        val w = p.wide.dp.toPx()
        val h = w * 1.5f
        val all = p.high.dp.toPx()
        val r = CornerRadius(10.dp.toPx())
        drawRoundRect(if (near > 0.5f) Riggy.Panel2 else Riggy.Panel, size = Size(w, all), cornerRadius = r)
        val shown = picture.risen(now)
        if (shown < 1f) {
            // Until the poster is there: its first letters.
            drawRoundRect(Riggy.Panel2, size = Size(w, h), cornerRadius = r)
            ink?.initials?.let { drawText(it, Color.White, Offset((w - it.size.width) / 2, (h - it.size.height) / 2), alpha = 0.55f) }
        }
        if (picture != null) drawImage(picture.image, alpha = shown)
        if (liked) drawImage(heart, Offset(w - 6.dp.toPx() - heart.width, 6.dp.toPx()), colorFilter = ColorFilter.tint(Riggy.AccentBright))
        // How far it has been watched.
        val part = done(at)
        if (part > 0f) {
            val thick = 4.dp.toPx(); val from = 8.dp.toPx(); val long = w - 2 * from; val y = h - 12.dp.toPx()
            drawRoundRect(Color(0xB3000000), Offset(from - 1f, y - 1f), Size(long + 2f, thick + 2f), CornerRadius(thick))
            drawRoundRect(Color(0x66FFFFFF), Offset(from, y), Size(long, thick), CornerRadius(thick))
            drawRoundRect(Riggy.AccentBright, Offset(from, y), Size((long * part).coerceIn(thick, long), thick), CornerRadius(thick))
        }
        if (ink != null) {
            val left = 8.dp.toPx()
            val line = h + 6.dp.toPx()
            drawText(ink.title, Color.White, Offset(left, line))
            ink.under?.let { drawText(it, Riggy.Dim, Offset(left, line + 34.dp.toPx())) }
        }
        edges(w, all, 10.dp.toPx(), near)
    }
}

/** Films or series: [key] and [image] are looked up for every picture that's drawn, the words only once for each card. */
internal fun posters(count: Int, key: (Int) -> String, image: (Int) -> String, title: (Int) -> String, under: (Int) -> String): Hand<out Any> =
    Hand(count, key, { Tidy.film(title(it)).title }, { k -> (0 until count).indexOfFirst { key(it) == k } }, image) { pen, p, i ->
        val room = pen.px(p.wide - 16f).toInt()
        PosterInk(
            pen.write(Tidy.film(title(i)).title, 13.sp, FontWeight.SemiBold, room, 2, 17.sp), under(i).ifBlank { null }?.let { pen.write(it, 13.sp, FontWeight.Normal, room) },
            pen.write(letters(Tidy.film(title(i)).title), 18.sp, FontWeight.Bold)
        )
    }

// ---------- channels that keep recordings ----------

private class KeeperInk(val title: TextLayoutResult, val flag: IntOffset?, val days: TextLayoutResult, val tag: TextLayoutResult?, val initials: TextLayoutResult)

/** Channels as cards with their logo, name and how many days they keep. [mixed]: with the flag of the country they are from. */
@Composable
fun KeeperField(vm: AppViewModel, channels: List<Channel>, mixed: Boolean, field: Field, prefix: String, first: String, modifier: Modifier, onOk: (Channel) -> Unit) {
    val hand = remember(channels, mixed) {
        Hand(channels.size, { channels[it].ref.key }, { Tidy.channel(channels[it].name).title }, { k -> channels.indexOfFirst { it.ref.key == k } }, { channels[it].logo }) { pen, p, i ->
            val c = channels[i]
            val name = Tidy.channel(c.name)
            val flag = if (mixed) Names.flag(name.place)?.let { Flags.cell(it) } else null
            KeeperInk(
                pen.write(name.title, 14.5.sp, FontWeight.SemiBold, pen.px(p.wide - 94f - if (flag != null) 21f else 0f).toInt(), 2), flag,
                pen.write("Last ${c.catchupDays} day" + if (c.catchupDays == 1) "" else "s", 13.sp, FontWeight.Normal, tall = 18.sp),
                name.mark?.let { pen.write(it, 10.sp, FontWeight.SemiBold, tall = 13.sp) }, pen.write(letters(name.title), 18.sp, FontWeight.Bold)
            )
        }
    }
    val sheet = picture(R.drawable.flags)
    CardField(
        vm, hand, field, prefix, first, modifier, 0.03f, { w -> CardPlan.of(w, 210f, 10f, 10f) { 74f } },
        { context, scope, pen, _ -> PictureShelf(context, scope, pen.px(58f).roundToInt(), pen.px(44f).roundToInt(), pen.px(9f), true) }, null, { onOk(channels[it]) }
    ) { ink, p, picture, now, near, _, _ ->
        val w = p.wide.dp.toPx()
        val h = p.high.dp.toPx()
        drawRoundRect(if (near > 0.5f) Riggy.Panel2 else Riggy.Panel, size = Size(w, h), cornerRadius = CornerRadius(16.dp.toPx()))
        logo(ink?.initials, picture, now, Offset(12.dp.toPx(), 15.dp.toPx()), Size(58.dp.toPx(), 44.dp.toPx()), 9.dp.toPx())
        if (ink != null) {
            val left = 82.dp.toPx()
            val y = (h - ink.title.size.height - ink.days.size.height) / 2
            var x = left
            if (ink.flag != null) { val s = 14.dp.toPx(); if (sheet != null) flag(sheet, ink.flag, Offset(x, y + (ink.title.size.height - s) / 2), s); x += 21.dp.toPx() }
            drawText(ink.title, Color.White, Offset(x, y))
            val under = y + ink.title.size.height
            drawText(ink.days, Riggy.Dim, Offset(left, under))
            ink.tag?.let { tag(it, left + ink.days.size.width + 7.dp.toPx(), under + ink.days.size.height / 2f, Color(0x59D6CFCB), Color(0xFFCFC6C2)) }
        }
        edges(w, h, 16.dp.toPx(), near)
    }
}

/** A channel's logo, or its first letters while there's none. */
internal fun DrawScope.logo(initials: TextLayoutResult?, picture: ShownPicture?, now: Long, at: Offset, room: Size, corner: Float) {
    drawRoundRect(Brush.linearGradient(listOf(Riggy.Panel2, Color(0xFF231C1E)), at, Offset(at.x + room.width, at.y + room.height)), at, room, CornerRadius(corner))
    val shown = picture.risen(now)
    if (shown < 1f && initials != null) drawText(initials, Color.White, Offset(at.x + (room.width - initials.size.width) / 2, at.y + (room.height - initials.size.height) / 2), alpha = 0.55f * (1f - shown))
    if (picture != null) drawImage(picture.image, Offset(at.x.roundToInt().toFloat(), at.y.roundToInt().toFloat()), alpha = shown)
}

/** A few letters in a thin frame ("4K"), from the left and around the middle given. */
internal fun DrawScope.tag(t: TextLayoutResult, left: Float, middle: Float, edge: Color, ink: Color) {
    val w = t.size.width + 10.dp.toPx()
    val h = t.size.height + 2.dp.toPx()
    drawRoundRect(edge, Offset(left, middle - h / 2), Size(w, h), CornerRadius(4.dp.toPx()), Stroke(0.8.dp.toPx()))
    drawText(t, ink, Offset(left + 5.dp.toPx(), middle - h / 2 + 1.dp.toPx()))
}
