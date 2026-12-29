package com.riggyiptv.app.ui

import android.os.Process
import android.os.SystemClock
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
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
import androidx.compose.runtime.staticCompositionLocalOf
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
import androidx.compose.ui.graphics.Canvas as BitmapCanvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.graphics.vector.VectorGroup
import androidx.compose.ui.graphics.vector.VectorPath
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.withContext
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import kotlin.coroutines.coroutineContext
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// Long lists for the remote control. A list here is one control and one drawing: pressing down moves a number, and
// only the drawing is repeated. Nothing is built, measured or laid out while it moves, because the lines to come
// have been made ready on another thread. Phones keep the lists that follow a finger.

/** Whether the app is used with a remote. */
val LocalRemote = staticCompositionLocalOf { true }

/** Where the remote is in a long list. Pages find theirs again when they come back. */
class Roll {
    /** The line the remote is on. */
    var at by mutableIntStateOf(0); private set
    /** The same, on its way there. */
    val move = Glide(0f, 27f)
    /** Up or down, last time. */
    var way = 1; private set
    /** Until it has been put somewhere it follows what the page says. */
    var placed = false
    /** What the line is called, to find it again when the list changes. */
    var key: String? = null
    /** The line the remote is on was picked up, to be put somewhere else in the list. */
    var carry by mutableStateOf<Carry?>(null)
    /** Picks up a line. */
    fun pickUp(i: Int, count: Int) { if (i in 0 until count) { jump(i); carry = Carry(count, i) } }

    /** Whether it has got to where it was going. */
    val still: Boolean get() = move.still

    fun to(i: Int) { if (i == at) return; way = if (i > at) 1 else -1; at = i; placed = true; move.to(i.toFloat()) }
    fun jump(i: Int) { at = i; placed = true; move.jump(i.toFloat()) }
    /** Lines were added or taken away above it. */
    fun shift(by: Int) { if (by != 0) { at += by; move.shift(by.toFloat()) } }
}

/** A [line] that is being carried through a list: the others make way for it. The list itself only changes once it's put down. */
class Carry(count: Int, val line: Int) {
    private val lines = IntArray(count) { it }
    private var moves by mutableIntStateOf(0)
    /** Which line is shown at a place. */
    fun at(place: Int): Int { moves; return lines.getOrElse(place) { place } }
    fun move(from: Int, to: Int) {
        if (to > from) System.arraycopy(lines, from + 1, lines, from, to - from) else System.arraycopy(lines, to, lines, to + 1, from - to)
        lines[to] = line
        moves++
    }
    val count: Int get() = lines.size
    /** The new order, or null when it's back where it was. */
    val order: List<Int>? get() = lines.toList().takeIf { l -> l.indices.any { l[it] != it } }
}

/** How far down each line is, in dp. Titles between the lines can be lower than those. */
class Rule(val count: Int, val line: Float, low: Float = line, title: ((Int) -> Boolean)? = null) {
    private val tops: FloatArray? = title?.let { t -> FloatArray(count + 1).also { a -> for (i in 0 until count) a[i + 1] = a[i] + if (t(i)) low else line } }
    val all: Float get() = top(count)
    fun top(i: Int): Float = tops?.get(i.coerceIn(0, count)) ?: (i * line)
    /** For a place between two lines. */
    fun top(at: Float): Float { val i = floor(at).toInt().coerceIn(0, max(0, count - 1)); return top(i) + (at - i) * (top(i + 1) - top(i)) }
    /** The line at this height. */
    fun at(y: Float): Int {
        val t = tops ?: return floor(y / line).toInt().coerceIn(0, max(0, count - 1))
        var lo = 0; var hi = count - 1
        while (lo < hi) { val m = (lo + hi + 1) ushr 1; if (t[m] <= y) lo = m else hi = m - 1 }
        return lo
    }
    /** How far the list has moved up when the remote is at a place: that line stands a little above the middle, except near the ends. */
    fun scroll(at: Float, view: Float, below: Float): Float = (top(at) + line / 2 - view * 0.44f).coerceIn(0f, max(0f, all + below - view))
}

/** Lines ready to be drawn. */
class Ready<L : Any>(val count: Int, private val make: (Int) -> L) {
    private val kept = ConcurrentHashMap<Int, L>()
    /** The ones from a moment ago, until the new ones are made. */
    @Volatile var before: Ready<L>? = null
    /** Goes up when lines have come that a drawing did without, or had only the old ones of. */
    var fresh by mutableIntStateOf(0)
    var missed = false

    fun get(i: Int): L? = kept[i] ?: run { missed = true; before?.kept?.get(i) }
    fun ready(i: Int) { if (i in 0 until count && kept[i] == null) kept[i] = make(i) }

    /** Makes the lines around a place: what can be seen first, and then more of what is coming. */
    suspend fun around(at: Int, way: Int, seen: Int) {
        for (k in 0..seen) { ready(at + k * way); ready(at - k * way); coroutineContext.ensureActive() }
        for (k in seen + 1..seen + 26) { ready(at + k * way); if (k < seen + 8) ready(at - k * way); coroutineContext.ensureActive() }
        if (kept.size > 360) for (i in kept.keys) if (abs(i - at) > 90) kept.remove(i)
    }

    companion object {
        /** A thread for this alone, a little behind the one that draws. */
        val thread = Executors.newSingleThreadExecutor { work ->
            Thread({ runCatching { Process.setThreadPriority(Process.THREAD_PRIORITY_DEFAULT + 2) }; work.run() }, "riggy-lines")
        }.asCoroutineDispatcher()
    }
}

/** Icons as small white pictures, made once for the size they are shown at. */
object Stamps {
    private val made = ConcurrentHashMap<String, ImageBitmap>()
    fun of(v: ImageVector, px: Int): ImageBitmap = made.getOrPut("${v.name} $px") {
        val out = ImageBitmap(px, px)
        val c = BitmapCanvas(out)
        val paint = Paint().apply { isAntiAlias = true; color = Color.White }
        c.scale(px / v.viewportWidth, px / v.viewportHeight)
        fun draw(g: VectorGroup) {
            for (n in g) if (n is VectorGroup) draw(n) else if (n is VectorPath) {
                paint.alpha = n.fillAlpha
                c.drawPath(PathParser().addPathNodes(n.pathData).toPath().apply { fillType = n.pathFillType }, paint)
            }
        }
        draw(v.root)
        out
    }
}

/** What the remote does in a list. */
class QuickKeys(
    val onOk: (Int) -> Unit,
    val onMenu: ((Int) -> Unit)? = null,
    /** The lines have an order of their own: Menu picks one up, up and down carry it, and OK puts it down. Menu again is [onMenu]. */
    val onOrder: ((List<Int>) -> Unit)? = null,
    /** Nothing: the remote goes to whatever is on that side. */
    val onLeft: (() -> Unit)? = null,
    val onRight: (() -> Unit)? = null,
    /** From the first line. */
    val onUp: (() -> Unit)? = null
)

/** Holding a key goes faster the longer it's held. */
internal fun stride(again: Int): Int = when { again < 12 -> 1; again < 28 -> 2; again < 55 -> 4; again < 95 -> 8; else -> 16 }

/**
 * The list itself. [stands] says which lines the remote can be on; [line] draws one of them, with its top at the
 * height given: "near" is 1 for the line the remote is on and 0 for all others, and in between while it moves.
 */
@Composable
fun Quick(
    vm: AppViewModel, roll: Roll, rule: Rule, keys: QuickKeys, prefix: String, keyOf: (Int) -> String, words: (Int) -> String, modifier: Modifier,
    seen: Int, ready: Ready<*>, stands: (Int) -> Boolean = { true }, enter: (() -> Int?)? = null, line: DrawScope.(i: Int, top: Float, near: Float) -> Unit
) {
    val requester = remember { FocusRequester() }
    var focused by remember { mutableStateOf(false) }
    val density = LocalDensity.current.density
    // What the keys work with is looked up when they are pressed: the list may have grown since this was put together.
    val lines = rememberUpdatedState(rule)
    val hand = rememberUpdatedState(keys)
    val name = rememberUpdatedState(keyOf)
    val stand = rememberUpdatedState(stands)
    val from = rememberUpdatedState(enter)
    /** When the remote was last sent here by name. */
    val asked = remember { longArrayOf(-1_000) }
    val memory = vm.focus

    fun named(i: Int) { val k = name.value(i); roll.key = k; memory.last = "$prefix:$k" }

    fun step(by: Int): Boolean {
        // Past the titles, and not past the ends.
        val all = 0 until lines.value.count
        val to = (roll.at + by).coerceIn(0, max(0, all.last))
        val way = if (by > 0) 1 else -1
        var i = to
        while (i in all && !stand.value(i)) i += way
        if (i !in all) { i = to; while (i in all && !stand.value(i)) i -= way }
        if (i !in all || i == roll.at) return false
        roll.to(i)
        named(i)
        return true
    }

    fun putDown() {
        val c = roll.carry ?: return
        roll.carry = null
        if (c.count == lines.value.count) c.order?.let { hand.value.onOrder?.invoke(it) }
    }

    /** While a line is carried the remote does nothing else. */
    fun carrying(c: Carry, e: KeyEvent): Boolean {
        val down = e.type == KeyEventType.KeyDown
        val again = e.nativeKeyEvent.repeatCount
        fun by(n: Int) { val to = (roll.at + n).coerceIn(0, c.count - 1); if (down && to != roll.at) { c.move(roll.at, to); roll.to(to) } }
        when (e.key) {
            Key.DirectionUp -> by(-stride(again))
            Key.DirectionDown -> by(stride(again))
            Key.ChannelUp, Key.PageUp -> by(-max(1, seen - 2))
            Key.ChannelDown, Key.PageDown -> by(max(1, seen - 2))
            Key.DirectionCenter, Key.Enter, Key.NumPadEnter, Key.Escape -> if (down && again == 0) { vm.handled = e.nativeKeyEvent.keyCode; putDown() }
            Key.Menu -> if (down && again == 0) { roll.carry = null; hand.value.onMenu?.invoke(c.line) }
            Key.DirectionLeft, Key.DirectionRight -> {}
            else -> return false
        }
        return true
    }

    fun press(e: KeyEvent): Boolean {
        roll.carry?.let { return carrying(it, e) }
        val down = e.type == KeyEventType.KeyDown
        val again = e.nativeKeyEvent.repeatCount
        when (e.key) {
            // At the ends one more press goes on to what is above or below; a held key stops there.
            Key.DirectionUp -> {
                if (!down || step(-stride(again)) || again > 0) return true
                val f = hand.value.onUp ?: return false
                f(); return true
            }
            Key.DirectionDown -> return !down || step(stride(again)) || again > 0
            Key.ChannelUp, Key.PageUp -> { if (down) step(-max(1, seen - 2)); return true }
            Key.ChannelDown, Key.PageDown -> { if (down) step(max(1, seen - 2)); return true }
            Key.DirectionLeft -> { val f = hand.value.onLeft ?: return false; if (down && again == 0) f(); return true }
            Key.DirectionRight -> { val f = hand.value.onRight ?: return false; if (down && again == 0) f(); return true }
            Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> {
                // It answers when the key goes down, not when it comes up again.
                if (down && again == 0 && roll.at in 0 until lines.value.count) { vm.handled = e.nativeKeyEvent.keyCode; hand.value.onOk(roll.at) }
                return true
            }
            Key.Menu -> {
                val f = hand.value.onMenu ?: return false
                if (down && again == 0 && roll.at in 0 until lines.value.count) { if (hand.value.onOrder != null) roll.pickUp(roll.at, lines.value.count) else f(roll.at) }
                return true
            }
            else -> return false
        }
    }

    // Back only puts it down.
    BackHandler(roll.carry != null) { putDown() }
    LaunchedEffect(roll) { roll.move.run() }
    DisposableEffect(roll) { onDispose { vm.anyPace(roll, false); roll.carry = null } }
    LaunchedEffect(roll, ready, seen) {
        snapshotFlow { roll.at }.collectLatest { at ->
            withContext(Ready.thread) { ready.around(at, roll.way, seen); roll.carry?.let { ready.ready(it.line) } }
            if (ready.missed) { ready.missed = false; ready.fresh++ }
        }
    }
    // Asked for by name ("box:ch:…"): the page has already put the remote on the line.
    val pending = memory.pending
    LaunchedEffect(pending) {
        if (pending == null || !pending.startsWith("$prefix:")) return@LaunchedEffect
        withFrameNanos { }
        asked[0] = SystemClock.uptimeMillis()
        runCatching { requester.requestFocus() }
        if (memory.pending == pending) memory.pending = null
    }

    Box(modifier) {
        Canvas(Modifier.fillMaxSize().clipToBounds().graphicsLayer { }.pointerInput(rule, roll) {
            detectTapGestures { p ->
                val i = rule.at((p.y / density) + rule.scroll(roll.at.toFloat(), size.height / density, BELOW))
                if (i in 0 until rule.count && stand.value(i)) { roll.to(i); hand.value.onOk(i) }
            }
        }) {
            ready.fresh
            if (rule.count == 0) return@Canvas
            val at = roll.move.value
            val tall = size.height / density
            // Whole dots, the same for every line, so that they keep their distance while they move.
            val up = (rule.scroll(at, tall, BELOW) * density).roundToInt()
            var i = rule.at(up / density)
            val y = (rule.top(at) * density).roundToInt() - up
            val high = (rule.line - GAP) * density
            val carry = roll.carry?.takeIf { it.count == rule.count }
            if (carry != null && i > 0) i--
            if (focused && carry == null) highlight(y.toFloat(), high, false)
            while (i < rule.count) {
                // One that the carried line goes past slides the other way meanwhile.
                val aside = if (carry == null || i == roll.at) 0f else if (i > roll.at) -(at - (i - 1)).coerceIn(0f, 1f) else (i + 1 - at).coerceIn(0f, 1f)
                val top = ((rule.top(i) + aside * rule.line) * density).roundToInt() - up
                if (top >= size.height) break
                if (carry == null) line(i, top.toFloat(), if (focused) 1f - min(1f, abs(i - at)) else 0f)
                else if (i != roll.at) line(carry.at(i), top.toFloat(), 0f)
                i++
            }
            if (carry != null) {
                lifted(y.toFloat(), high)
                line(carry.line, y.toFloat(), 1f)
                highlight(y.toFloat(), high, true, Riggy.AccentBright)
            } else if (focused) highlight(y.toFloat(), high, true)
            // Where in the list this is.
            if (rule.all > tall * 1.6f) {
                val h = max(26f, tall * tall / rule.all)
                val t = (tall - h) * (up / density / max(1f, rule.all + BELOW - tall))
                drawRoundRect(Color(0x2EFFFFFF), Offset(size.width - 2.5.dp.toPx(), t * density), Size(2.dp.toPx(), h * density), CornerRadius(1.dp.toPx()))
            }
        }
        // The remote itself: as large as a line and where that line is, so that left and right find what is beside it.
        // While it's elsewhere this is all of the list, to be found from any height.
        Box(
            Modifier
                .layout { m, c ->
                    val here = focused
                    val p = m.measure(Constraints.fixed(c.maxWidth, if (here) ((rule.line - GAP) * density).roundToInt() else c.maxHeight))
                    layout(c.maxWidth, c.maxHeight) { p.place(0, if (here) ((rule.top(roll.at) - rule.scroll(roll.at.toFloat(), c.maxHeight / density, BELOW)) * density).roundToInt() else 0) }
                }
                .focusRequester(requester)
                .onFocusChanged {
                    // Coming in from the side it goes to the chosen line.
                    if (it.isFocused && !focused && SystemClock.uptimeMillis() - asked[0] > 250) from.value?.invoke()?.let { i -> if (i in 0 until lines.value.count) roll.jump(i) }
                    vm.anyPace(roll, it.isFocused)
                    // The remote was called away: where the line is by then, it stays.
                    if (focused && !it.isFocused) putDown()
                    focused = it.isFocused
                    if (it.isFocused && roll.at in 0 until lines.value.count) named(roll.at)
                }
                .onPreviewKeyEvent { press(it) }
                .focusable()
                .semantics { contentDescription = if (roll.at in 0 until rule.count) words(roll.carry?.line ?: roll.at) else ""; onClick("Open") { hand.value.onOk(roll.at); true } }
        )
    }
}

/** Between two lines, and under the last one. In dp. */
const val GAP = 2f
private const val BELOW = 22f
private val CORNER = 11.dp

private fun DrawScope.highlight(top: Float, high: Float, edge: Boolean, colour: Color = Riggy.Focus) {
    val r = CornerRadius(CORNER.toPx())
    if (!edge) { drawRoundRect(Riggy.Panel2, Offset(0f, top), Size(size.width, high), r); return }
    val s = 3.dp.toPx()
    drawRoundRect(colour, Offset(s / 2, top + s / 2), Size(size.width - s, high - s), CornerRadius(CORNER.toPx() - s / 2), Stroke(s))
}

/** Under a line that's carried: it stands above the others. */
private fun DrawScope.lifted(top: Float, high: Float) {
    for (k in 3 downTo 1) { val o = (k * 3).dp.toPx(); drawRoundRect(Color(0x40000000), Offset(0f, top - o / 3), Size(size.width, high + o), CornerRadius(CORNER.toPx() + o / 3)) }
    drawRoundRect(Color(0xFF2A1A1D), Offset(0f, top), Size(size.width, high), CornerRadius(CORNER.toPx()))
}

/** The red lacquer behind a chosen line. */
fun DrawScope.lacquered(top: Float, high: Float, alpha: Float = 1f) {
    translate(0f, top) { drawRoundRect(Brush.verticalGradient(0f to Color(0xFFE42A41), 0.45f to Color(0xFFD0142D), 1f to Color(0xFFB01028), startY = 0f, endY = high), size = Size(size.width, high), cornerRadius = CornerRadius(CORNER.toPx()), alpha = alpha) }
}

fun DrawScope.lineBack(top: Float, high: Float, colour: Color) = drawRoundRect(colour, Offset(0f, top), Size(size.width, high), CornerRadius(CORNER.toPx()))
