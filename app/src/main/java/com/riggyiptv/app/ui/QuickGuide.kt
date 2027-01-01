@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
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
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.core.EpgMatcher
import com.riggyiptv.app.core.Programme
import com.riggyiptv.app.core.Tidy
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

// The TV guide for the remote control: channels under each other, their programmes beside them along the hours. Made
// like the lists in Quick.kt, one control and one drawing. Going past the last programme moves the hours on.

/** Half an hour. The guide shows six of them. */
const val SLOT_MS = 30 * 60_000L
private const val SLOTS = 6
/** How far back and on the hours go, in half hours. */
const val FIRST_SLOT = -6
const val LAST_SLOT = 60

/** Where the remote is in the guide: on a channel, at a moment. */
class GuidePlace {
    /** The first half hour that is shown, counted from the one we are in. */
    var slot by mutableIntStateOf(0)
    var at by mutableIntStateOf(0); private set
    /** Going up and down keeps to this moment, whatever is on there. */
    var time by mutableLongStateOf(0L)
    val row = Glide(0f, 27f)
    val hours = Glide(0f, 17f)
    /** The programme's edges, in half hours. */
    val left = Glide(0f, 27f)
    val right = Glide(0f, 27f)
    var key: String? = null
    var way = 1; private set

    fun to(i: Int) { if (i == at) return; way = if (i > at) 1 else -1; at = i; row.to(i.toFloat()) }
    fun jump(i: Int) { at = i; row.jump(i.toFloat()) }
}

private const val NAMES = 152f
private const val EDGE = 162f
private const val ROW = 48f
private const val PITCH = 52f
private const val RULER = 24f
private const val END = 24f

private class CellInk(val p: Programme, val from: Long, val title: TextLayoutResult?)
private class RowInk(val name: TextLayoutResult, val initials: TextLayoutResult, val cells: List<CellInk>)

@Composable
fun GuideField(
    vm: AppViewModel, channels: List<Channel>, place: GuidePlace, base: Long, now: Long, modifier: Modifier,
    onRest: (Channel, Programme?) -> Unit, onOk: (Channel, Programme?) -> Unit
) {
    val pen = rememberPen()
    val context = LocalContext.current.applicationContext
    val density = LocalDensity.current.density
    BoxWithConstraints(modifier) {
        val strip = maxWidth.value - EDGE - 3f
        val seen = ((maxHeight.value - RULER) / PITCH).toInt() + 2
        val requester = remember { FocusRequester() }
        var focused by remember { mutableStateOf(false) }
        val list = rememberUpdatedState(channels)
        val from = rememberUpdatedState(base)
        val clock = rememberUpdatedState(now)
        val open = rememberUpdatedState(onOk)
        val rest = rememberUpdatedState(onRest)
        val guide = vm.epg
        val map = vm.epgMap
        val slot = place.slot
        val start = base + slot * SLOT_MS
        val end = start + SLOTS * SLOT_MS

        // ---- what the remote is on ----
        fun starts() = from.value + place.slot * SLOT_MS
        fun ends() = starts() + SLOTS * SLOT_MS
        /** The programme at the remote's moment, or the nearest one that can be seen. */
        fun current(i: Int = place.at): Programme? {
            val c = list.value.getOrNull(i) ?: return null
            val shown = EpgMatcher.inWindow(vm.programmesFor(c), starts(), ends())
            return shown.firstOrNull { it.isOnAt(place.time) } ?: shown.minByOrNull { min(abs(it.start - place.time), abs(it.stop - place.time)) }
        }
        /** Puts the frame around it. */
        fun aim(at: Programme?, still: Boolean = false) {
            val a = (max(at?.start ?: 0L, starts()) - from.value) / SLOT_MS.toFloat()
            val b = (min(at?.stop ?: Long.MAX_VALUE, ends()) - from.value) / SLOT_MS.toFloat()
            if (still) { place.left.jump(a); place.right.jump(b) } else { place.left.to(a); place.right.to(b) }
        }
        fun named(at: Programme?) { val c = list.value.getOrNull(place.at) ?: return; place.key = c.ref.key; vm.focus.last = "guide:${c.ref.key}:${at?.start ?: "none"}" }
        fun settle(still: Boolean = false) { if (place.time !in starts() until ends()) place.time = clock.value.coerceIn(starts(), ends() - 1); aim(current(), still) }
        fun slide(to: Int) { place.slot = to; place.hours.to(to.toFloat()) }

        fun go(by: Int): Boolean {
            val to = (place.at + by).coerceIn(0, max(0, list.value.lastIndex))
            if (to == place.at) return false
            place.to(to)
            val p = current()
            aim(p); named(p)
            return true
        }

        /** To the programme before or after this one. False: there's nothing that way. */
        fun along(way: Int): Boolean {
            val c = list.value.getOrNull(place.at) ?: return false
            val p = current()
            // The menu of the Modern layout is to the left of what's on now.
            val least = if (vm.classic) FIRST_SLOT else min(0, place.slot)
            val next = if (p == null) null else {
                val all = vm.programmesFor(c)
                if (way > 0) EpgMatcher.inWindow(all, p.stop, p.stop + 86_400_000L).firstOrNull { it.start > p.start } else EpgMatcher.inWindow(all, p.start - 86_400_000L, p.start).lastOrNull { it.start < p.start }
            }
            var s = place.slot
            if (next == null) {
                // Nothing is known about this channel here: on by an hour.
                if (p != null) return false
                s = (s + 2 * way).coerceIn(least, LAST_SLOT)
                if (s == place.slot) return false
                place.time += (s - place.slot) * SLOT_MS
            } else if (way > 0) {
                val need = min(next.stop, next.start + 2 * SLOT_MS)
                while (from.value + (s + SLOTS) * SLOT_MS < need && s < LAST_SLOT) s++
                if (next.start >= from.value + (s + SLOTS) * SLOT_MS) return false
            } else {
                val need = max(next.start, next.stop - 2 * SLOT_MS)
                while (from.value + s * SLOT_MS > need && s > least) s--
                if (next.stop <= from.value + s * SLOT_MS) return false
            }
            if (s != place.slot) slide(s)
            if (next != null) place.time = (if (next.isOnAt(clock.value)) clock.value else next.start).coerceIn(starts(), ends() - 1)
            val now = next ?: current()
            aim(now); named(now)
            return true
        }

        fun press(e: KeyEvent): Boolean {
            val down = e.type == KeyEventType.KeyDown
            val again = e.nativeKeyEvent.repeatCount
            return when (e.key) {
                Key.DirectionUp -> !down || go(-stride(again)) || again > 0
                Key.DirectionDown -> { if (down) go(stride(again)); true }
                Key.ChannelUp, Key.PageUp -> { if (down) go(-max(1, seen - 3)); true }
                Key.ChannelDown, Key.PageDown -> { if (down) go(max(1, seen - 3)); true }
                // At the very left one more press goes to the menu, where there is one.
                Key.DirectionLeft -> !down || along(-1) || again > 0
                Key.DirectionRight -> { if (down) along(1); true }
                Key.DirectionCenter, Key.Enter, Key.NumPadEnter -> {
                    if (down && again == 0) list.value.getOrNull(place.at)?.let { vm.handled = e.nativeKeyEvent.keyCode; open.value(it, current()) }
                    true
                }
                else -> false
            }
        }

        // ---- lines, made ready on the other thread ----
        remember(channels) {
            val i = place.key?.let { k -> channels.indexOfFirst { it.ref.key == k } } ?: -1
            place.jump(if (i >= 0) i else place.at.coerceIn(0, max(0, channels.lastIndex)))
        }
        // Half an hour has gone by, or the page is new: everything is where it should be, without moving.
        remember(base) { place.hours.jump(place.slot.toFloat()) }
        val titles = remember(pen, strip) { Titles(pen) }
        val kept = remember(channels, pen, strip) { arrayOfNulls<Ready<RowInk>>(1) }
        val ready = remember(kept, start, guide, map, now) {
            Ready(channels.size) { i ->
                val c = channels[i]
                // A little more than can be seen, for when the hours move.
                val cells = EpgMatcher.inWindow(vm.programmesFor(c), start - 3 * SLOT_MS, end + 3 * SLOT_MS).map { p ->
                    val a = if (p.start < start && p.stop > start) start else p.start
                    val b = if (p.stop > end && p.start < end) end else p.stop
                    val room = strip * (b - a) / (SLOTS * SLOT_MS) - 19f
                    CellInk(p, a, if (room < 12f) null else titles.of(p.title, pen.px(room).toInt(), p.isOnAt(now)))
                }
                val name = Tidy.channel(c.name).title
                RowInk(pen.write(name, 13.sp, FontWeight.Medium, pen.px(NAMES - 60f).toInt(), 2, 16.sp), pen.write(letters(name), 14.sp, FontWeight.Bold), cells)
            }.also { new ->
                val old = kept[0]
                old?.before = null
                new.before = old
                kept[0] = new
                if (old == null) { val top = max(0, place.at - seen / 2); for (i in top until min(channels.size, top + seen)) new.ready(i) }
            }
        }
        val scope = rememberCoroutineScope()
        val logos = remember(pen) { PictureShelf(context, scope, pen.px(40f).roundToInt(), pen.px(28f).roundToInt(), pen.px(4f), true) }
        LaunchedEffect(place) { launch { place.hours.run() }; launch { place.left.run() }; launch { place.right.run() }; place.row.run() }
        LaunchedEffect(place, ready, logos, seen) {
            snapshotFlow { place.at }.collectLatest { r ->
                withContext(Ready.thread) { ready.around(r, place.way, seen) }
                if (ready.missed) { ready.missed = false; ready.fresh++ }
                delay(if (place.row.still) 0 else 70)
                val want = ArrayList<String>()
                for (k in 0..seen + 4) for (i in if (k == 0) intArrayOf(r) else intArrayOf(r + k * place.way, r - k * place.way)) channels.getOrNull(i)?.logo?.let { want += it }
                logos.want(want)
            }
        }
        // The hours were moved by the buttons above, or the guide has come: the frame goes around what is there now.
        val first = remember(place) { booleanArrayOf(true) }
        LaunchedEffect(place, slot, base, guide, map, channels) { place.hours.to(slot.toFloat()); settle(first[0]); first[0] = false }
        // What it's about, once the remote rests.
        LaunchedEffect(place, channels, guide) {
            snapshotFlow { Triple(place.at, place.time, focused) }.collectLatest { (i, _, here) -> if (here) { delay(90); list.value.getOrNull(i)?.let { rest.value(it, current()) } } }
        }

        // ---- asked for by name ----
        val pending = vm.focus.pending
        LaunchedEffect(pending, channels) {
            if (pending == null || !pending.startsWith("guide:")) { if (pending != "first:GUIDE") return@LaunchedEffect }
            if (pending == "first:GUIDE") { place.slot = 0; place.hours.jump(0f); place.time = clock.value } else {
                val i = channels.indexOfFirst { it.ref.key == pending!!.substring(6).substringBeforeLast(':') }
                if (i < 0) return@LaunchedEffect
                if (i != place.at) place.jump(i)
                pending!!.substringAfterLast(':').toLongOrNull()?.let { t -> if (t < ends()) place.time = max(t, if (clock.value in t until t + SLOT_MS / 6) clock.value else starts()) }
            }
            settle(true)
            withFrameNanos { }
            runCatching { requester.requestFocus() }
            if (vm.focus.pending == pending) vm.focus.pending = null
        }
        DisposableEffect(place) { onDispose { vm.anyPace(place, false) } }

        fun scroll(row: Float, view: Float): Float = (row * PITCH + ROW / 2 - view * 0.44f).coerceIn(0f, max(0f, channels.size * PITCH + END - view))
        val none = remember(pen) { pen.write("No guide information", 13.sp, FontWeight.Normal) }
        val times = remember(pen, base, vm.settings.use24h) { HashMap<Int, TextLayoutResult>() }
        // Which day the hours belong to, over the channels: after midnight a time alone doesn't say.
        val midnight = remember(base) { nextMidnight(base) }
        val days = remember(pen, midnight) { HashMap<Int, TextLayoutResult>() }
        val use24 = vm.settings.use24h
        val tick = rising(logos)
        // The programmes that somebody wants to be told about have a small bell.
        val reminders = vm.reminders
        val bells = remember(reminders) { reminders.mapTo(HashSet()) { "${it.start} ${it.channel.key}" } }
        val bell = remember(pen) { Stamps.of(Icons.Filled.Notifications, pen.px(13f).roundToInt()) }

        Canvas(Modifier.fillMaxSize().clipToBounds().graphicsLayer { }) {
            ready.fresh; tick.intValue
            val d = density
            val hours = place.hours.value
            val row = place.row.value
            fun x(slots: Float) = (EDGE + strip * (slots - hours) / SLOTS) * d
            fun x(t: Long) = x((t - base) / SLOT_MS.toFloat())
            val west = EDGE * d
            val east = (EDGE + strip) * d
            val shown = android.os.SystemClock.uptimeMillis()
            val nth = dayNumber(base + ((hours + 0.5f) * SLOT_MS).toLong(), midnight)
            drawText(days.getOrPut(nth) { pen.write(dayName(nth, midnight), 13.sp, FontWeight.Normal) }, if (nth == 0) Riggy.Muted else Color.White, Offset(8 * d, 1 * d))
            // The hours along the top.
            clipRect(left = west - 2 * d, right = size.width) {
                for (s in floor(hours).toInt()..ceil(hours).toInt() + SLOTS) {
                    val t = times.getOrPut(s) { pen.write(formatClock(base + s * SLOT_MS, use24), 13.sp, FontWeight.Normal) }
                    val at = x(s.toFloat())
                    if (at < size.width - t.size.width / 2) drawText(t, Riggy.Muted, Offset(at, 1 * d))
                }
            }
            // The line of the present runs behind the programmes, so it never crosses their names; each one that is on
            // carries it on inside.
            val present = x(now)
            clipRect(top = RULER * d) {
                if (present in west..east) drawRect(Riggy.AccentBright, Offset(present - d, RULER * d), Size(2 * d, size.height))
                val up = (scroll(row, size.height / d - RULER) * d).roundToInt()
                val top = floor(up / d / PITCH).toInt().coerceAtLeast(0)
                val bottom = min(channels.lastIndex, top + seen)
                val h = ROW * d
                val round = CornerRadius(8 * d)
                fun y(i: Float) = ((RULER + i * PITCH) * d).roundToInt() - up.toFloat()
                for (i in top..bottom) {
                    val y = y(i.toFloat())
                    val near = if (focused) 1f - min(1f, abs(i - row)) else 0f
                    drawRoundRect(if (near > 0.5f) Riggy.Panel2 else Riggy.Panel, Offset(2 * d, y), Size((NAMES - 2) * d, h), round)
                    val ink = ready.get(i) ?: continue
                    logo(ink.initials, logos.get(channels[i].logo), shown, Offset(8 * d, y + 10 * d), Size(40 * d, 28 * d), 4 * d)
                    drawText(ink.name, Color.White, Offset(54 * d, y + (h - ink.name.size.height) / 2))
                    var any = false
                    for (c in ink.cells) {
                        val a = max(x(c.p.start), west)
                        val b = min(x(c.p.stop) - 3 * d, east)
                        if (b - a < 1) continue
                        any = true
                        val on = c.p.isOnAt(now)
                        val wide = Size(b - a, h)
                        drawRoundRect(if (on) Color(0xFF3A0C14) else Riggy.Panel, Offset(a, y), wide, round)
                        if (on && present > a) clipRect(a, y, min(present, b), y + h) { drawRoundRect(Color(0x38E8364C), Offset(a, y), wide, round) }
                        if (b - a > 2 * d) drawRoundRect(Color(0x33CEC7C3), Offset(a + 0.5f, y + 0.5f), Size(b - a - 1, h - 1), round, Stroke(d))
                    }
                    if (!any) {
                        drawRoundRect(Riggy.Panel, Offset(west, y), Size(east - west, h), round)
                        drawRoundRect(Color(0x33CEC7C3), Offset(west + 0.5f, y + 0.5f), Size(east - west - 1, h - 1), round, Stroke(d))
                    }
                }
                // The programme the remote is on.
                val a = max(x(place.left.value), west)
                val b = min(x(place.right.value) - 3 * d, east)
                val y = y(row)
                if (focused && b > a) drawRoundRect(Riggy.Accent, Offset(a, y), Size(b - a, h), round)
                clipRect(left = west, right = east) {
                    for (i in top..bottom) {
                        val ink = ready.get(i) ?: continue
                        val line = y(i.toFloat())
                        var any = false
                        for (c in ink.cells) {
                            val l = x(c.p.start)
                            val r = x(c.p.stop) - 3 * d
                            if (r <= west || l >= east) continue
                            any = true
                            if (c.p.isOnAt(now) && present > west) drawRect(Riggy.AccentBright, Offset(present, line + d), Size(2 * d, h - 2 * d), alpha = 0.7f)
                            c.title?.let { drawText(it, Color.White, Offset(x(c.from) + 8 * d, line + (h - it.size.height) / 2)) }
                            if (bells.isNotEmpty() && r - l > 26 * d && "${c.p.start} ${channels[i].ref.key}" in bells) {
                                val e = min(r, east) - 10 * d
                                drawCircle(Riggy.Accent, 9 * d, Offset(e, line + 11 * d))
                                drawImage(bell, Offset(e - bell.width / 2f, line + 11 * d - bell.height / 2f))
                            }
                        }
                        if (!any) drawText(none, if (focused && i == place.at) Color.White else Riggy.Muted, Offset(west + 8 * d, line + (h - none.size.height) / 2))
                    }
                }
                if (focused && b > a) { val s = 3 * d; drawRoundRect(Riggy.Focus, Offset(a + s / 2, y + s / 2), Size(max(1f, b - a - s), h - s), CornerRadius(8 * d - s / 2), Stroke(s)) }
            }
        }
        Box(
            Modifier
                .layout { m, c ->
                    val here = focused
                    val a = (EDGE + strip * ((max(place.time, start) - start) / (SLOTS * SLOT_MS).toFloat()).coerceIn(0f, 0.95f)) * density
                    val box = m.measure(if (here) Constraints.fixed((40 * density).roundToInt(), (ROW * density).roundToInt()) else Constraints.fixed(c.maxWidth, c.maxHeight))
                    layout(c.maxWidth, c.maxHeight) {
                        if (here) box.place(a.roundToInt(), ((RULER + place.at * PITCH - scroll(place.at.toFloat(), c.maxHeight / density - RULER)) * density).roundToInt()) else box.place(0, 0)
                    }
                }
                .focusRequester(requester)
                .onFocusChanged {
                    vm.anyPace(place, it.isFocused)
                    focused = it.isFocused
                    if (it.isFocused) { settle(true); named(current()) }
                }
                .onPreviewKeyEvent { press(it) }
                .focusable()
                .semantics {
                    val c = channels.getOrNull(place.at)
                    val p = current()
                    contentDescription = if (c == null) "" else "${Tidy.channel(c.name).title}. ${p?.let { "${it.title}, ${formatClock(it.start, use24)}" } ?: "No guide information"}"
                    onClick("Open") { c?.let { open.value(it, current()) }; true }
                }
        )
    }
}

/** Programmes' names that have been measured. Moving the hours on needs most of them again. */
private class Titles(private val pen: Pen) {
    private val kept = object : LinkedHashMap<String, TextLayoutResult>(500, 0.75f, true) { override fun removeEldestEntry(e: MutableMap.MutableEntry<String, TextLayoutResult>?) = size > 500 }
    fun of(title: String, room: Int, on: Boolean): TextLayoutResult {
        val key = "$room $on $title"
        synchronized(kept) { kept[key] }?.let { return it }
        val weight = if (on) FontWeight.SemiBold else FontWeight.Normal
        var t = pen.write(title, 13.sp, weight, room, 2, 16.5.sp)
        // On two lines only when that doesn't take a word apart.
        if (t.lineCount > 1) t.getLineEnd(0).let { e -> if (e in 1 until title.length && !title[e - 1].isWhitespace() && title[e - 1] != '-' && !title[e].isWhitespace()) t = pen.write(title, 13.sp, weight, room) }
        synchronized(kept) { kept[key] = t }
        return t
    }
}
