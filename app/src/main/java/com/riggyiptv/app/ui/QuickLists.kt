@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material.icons.outlined.MoreHoriz
import androidx.compose.material.icons.outlined.Public
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFontFamilyResolver
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.R
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.core.MediaRef
import com.riggyiptv.app.core.Names
import com.riggyiptv.app.core.Programme
import com.riggyiptv.app.core.Tidy
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import java.text.NumberFormat
import kotlin.math.max
import kotlin.math.roundToInt

// The two lists there are: channels with their numbers, and categories. How they move is in Quick.kt.

/** Measures words. It keeps nothing, so any thread can use it. */
internal class Pen(resolver: FontFamily.Resolver, private val density: Density) {
    private val measurer = TextMeasurer(resolver, density, LayoutDirection.Ltr, 0)
    fun write(text: String, size: TextUnit, weight: FontWeight, room: Int = Int.MAX_VALUE, lines: Int = 1, tall: TextUnit = size * 1.27f, wide: Boolean = false): TextLayoutResult = measurer.measure(
        text, TextStyle(fontFamily = if (wide) Faces.Wide else Faces.Text, fontWeight = weight, fontSize = size, lineHeight = tall), overflow = TextOverflow.Ellipsis,
        softWrap = lines > 1, maxLines = lines, constraints = if (room == Int.MAX_VALUE) Constraints() else Constraints(maxWidth = max(1, room))
    )
    fun px(dp: Float): Float = dp * density.density
}

@Composable
internal fun rememberPen(): Pen {
    val density = LocalDensity.current
    val resolver = LocalFontFamilyResolver.current
    return remember(density.density, density.fontScale, resolver) { Pen(resolver, Density(density.density, density.fontScale)) }
}

// ---------- channels ----------

private const val CHANNEL = 46f + GAP
private const val TITLE = 32f
private const val NUMBERS = 74f

/** Everything a channel's line shows. A title between channels has only its words. */
private class ChannelInk(val title: TextLayoutResult, val number: TextLayoutResult? = null, val tag: TextLayoutResult? = null, val flag: IntOffset? = null, val under: TextLayoutResult? = null, val heading: Boolean = false) {
    fun saying(words: TextLayoutResult) = ChannelInk(title, number, tag, flag, words)
}

private fun ink(pen: Pen, vm: AppViewModel, c: Channel, place: Int, width: Int, now: Long, mixed: Boolean, numbers: Boolean): ChannelInk {
    val p = Tidy.channel(c.name)
    if (Names.isHeading(c.name)) return ChannelInk(pen.write(Names.calm(p.title), 12.5.sp, FontWeight.SemiBold, width - pen.px(80f).toInt()), heading = true)
    val n = if (c.number > 0) c.number else place + 1
    val number = if (numbers) pen.write("$n", if (n > 99_999) 12.sp else if (n > 9_999) 14.sp else 16.sp, FontWeight.SemiBold, wide = true) else null
    val tag = p.mark?.let { pen.write(it, 10.sp, FontWeight.SemiBold, tall = 13.sp) }
    val flag = if (mixed) Names.flag(p.place)?.let { Flags.cell(it) } else null
    // The heart always has its room, so that a name doesn't change when it comes.
    val room = width - pen.px((if (numbers) NUMBERS else 14f) + 12f + 21f + (if (flag != null) 21f else 0f)).toInt()
    val title = pen.write(p.title, 15.sp, FontWeight.SemiBold, room - (tag?.let { it.size.width + pen.px(17f).toInt() } ?: 0))
    val on = vm.nowNext(c, now).first
    return ChannelInk(title, number, tag, flag, on?.let { pen.write(it.title, 12.5.sp, FontWeight.Normal, room, tall = 16.sp) })
}

private fun DrawScope.channel(l: ChannelInk, top: Float, near: Float, playing: Boolean, heart: ImageBitmap?, sheet: ImageBitmap?, numbers: Boolean) {
    if (l.heading) {
        val h = (TITLE - GAP).dp.toPx()
        val y = top + (h - l.title.size.height) / 2
        drawText(l.title, Riggy.Dim, Offset(12.dp.toPx(), y))
        val x = 22.dp.toPx() + l.title.size.width
        if (x < size.width - 12.dp.toPx()) drawRect(Color(0x1FFFFFFF), Offset(x, top + h / 2), Size(size.width - 12.dp.toPx() - x, 1.dp.toPx()))
        return
    }
    val h = (CHANNEL - GAP).dp.toPx()
    if (playing) lacquered(top, h) else if (near < 0.5f) lineBack(top, h, Color(0x0BFFFFFF))
    val middle = top + h / 2
    l.number?.let { drawText(it, if (playing) Color.White else lerp(Riggy.AccentBright, Color.White, near), Offset(60.dp.toPx() - it.size.width, middle - it.size.height / 2f)) }
    var x = (if (numbers) NUMBERS else 14f).dp.toPx()
    if (l.flag != null) {
        val side = 14.dp.toPx()
        if (sheet != null) flag(sheet, l.flag, Offset(x, middle - (l.under?.size?.height ?: 0) / 2f - side / 2), side)
        x += 21.dp.toPx()
    }
    val y = middle - (l.title.size.height + (l.under?.size?.height ?: 0)) / 2f
    drawText(l.title, Color.White, Offset(x, y))
    l.tag?.let { t ->
        val left = x + l.title.size.width + 7.dp.toPx()
        val w = t.size.width + 10.dp.toPx()
        val tall = t.size.height + 2.dp.toPx()
        val at = y + (l.title.size.height - tall) / 2
        drawRoundRect(if (playing) Color(0x99FFFFFF) else Color(0x59D6CFCB), Offset(left, at), Size(w, tall), CornerRadius(4.dp.toPx()), Stroke(0.8.dp.toPx()))
        drawText(t, if (playing) Color.White else Color(0xFFCFC6C2), Offset(left + 5.dp.toPx(), at + 1.dp.toPx()))
    }
    l.under?.let { drawText(it, if (playing) Color(0xE6FFFFFF) else Riggy.Dim, Offset(if (numbers) NUMBERS.dp.toPx() else 14.dp.toPx(), y + l.title.size.height)) }
    if (heart != null) drawImage(heart, Offset(size.width - 12.dp.toPx() - heart.width, middle - heart.height / 2f), colorFilter = ColorFilter.tint(if (playing) Color.White else Riggy.AccentBright))
}

/** What a channel that's being carried says instead of what's on. */
private fun hint(count: Int, brief: Boolean = false) = if (count < 2) "OK keeps it. Menu removes it." else if (brief) "Up or down, then OK" else "Up or down, then OK. Menu removes it."

/** Channels one under the other, for the remote. [prefix] and a channel's key are what the page asks for it by. */
@Composable
fun ChannelList(vm: AppViewModel, channels: List<Channel>, roll: Roll, prefix: String, now: Long, playing: MediaRef?, mixed: Boolean, numbers: Boolean, modifier: Modifier, keys: QuickKeys) {
    val pen = rememberPen()
    BoxWithConstraints(modifier) {
        val width = constraints.maxWidth
        val seen = (maxHeight.value / CHANNEL).toInt() + 3
        val rule = remember(channels) { Rule(channels.size, CHANNEL, TITLE) { Names.isHeading(channels[it].name) } }
        remember(channels) { stay(roll, channels, playing) }
        val guide = vm.epg
        val kept = remember(channels, width, pen) { arrayOfNulls<Ready<ChannelInk>>(1) }
        val ready = remember(kept, guide, vm.epgMap, now) {
            Ready(channels.size) { i -> ink(pen, vm, channels[i], i, width, now, mixed, numbers) }.also { new ->
                val old = kept[0]
                old?.before = null
                new.before = old
                kept[0] = new
                // The first ones are there at once.
                if (old == null && channels.isNotEmpty()) { val top = rule.at(rule.scroll(roll.at.toFloat(), maxHeight.value, 22f)); for (i in top..minOf(top + seen - 2, channels.lastIndex)) new.ready(i) }
            }
        }
        FindChannel(vm, channels, roll, prefix)
        val sheet = picture(R.drawable.flags)
        val density = LocalDensity.current
        val heart = remember(density.density) { Stamps.of(Icons.Filled.Favorite, with(density) { 13.dp.roundToPx() }) }
        val arrows = remember(density.density) { Stamps.of(Icons.Filled.SwapVert, with(density) { 21.dp.roundToPx() }) }
        val how = remember(pen, width, channels.size) { pen.write(hint(channels.size), 12.5.sp, FontWeight.Normal, width - pen.px((if (numbers) NUMBERS else 14f) + 42f).toInt(), tall = 16.sp) }
        val liked = vm.favouriteKeys
        Quick(
            vm, roll, rule, keys, prefix, { channels[it].ref.key }, { i -> val c = channels[i]; "${c.number} ${Tidy.channel(c.name).title}" }, Modifier, seen, ready,
            stands = { !Names.isHeading(channels[it].name) }
        ) { i, top, near ->
            val c = channels[i]
            ready.get(i)?.let {
                if (roll.carry?.line == i) channel(it.saying(how), top, near, false, arrows, sheet, numbers)
                else channel(it, top, near, playing != null && c.ref.same(playing), if (liked.isNotEmpty() && c.ref.key in liked) heart else null, sheet, numbers)
            }
        }
    }
}

// ---------- channels with their logos, for the Modern layout ----------

private const val LOGOS = 66f + GAP

private class LogoInk(val title: TextLayoutResult, val initials: TextLayoutResult?, val tag: TextLayoutResult? = null, val flag: IntOffset? = null, val under: TextLayoutResult? = null, val on: Programme? = null)

@Composable
fun LogoList(vm: AppViewModel, channels: List<Channel>, roll: Roll, prefix: String, now: Long, playing: MediaRef?, mixed: Boolean, modifier: Modifier, keys: QuickKeys) {
    val pen = rememberPen()
    val context = LocalContext.current.applicationContext
    BoxWithConstraints(modifier) {
        val width = constraints.maxWidth
        val seen = (maxHeight.value / LOGOS).toInt() + 3
        val rule = remember(channels) { Rule(channels.size, LOGOS, TITLE) { Names.isHeading(channels[it].name) } }
        remember(channels) { stay(roll, channels, playing) }
        val guide = vm.epg
        val kept = remember(channels, width, pen) { arrayOfNulls<Ready<LogoInk>>(1) }
        val ready = remember(kept, guide, vm.epgMap, now) {
            Ready(channels.size) { i ->
                val c = channels[i]
                val p = Tidy.channel(c.name)
                if (Names.isHeading(c.name)) return@Ready LogoInk(pen.write(Names.calm(p.title), 12.5.sp, FontWeight.SemiBold, width - pen.px(80f).toInt()), null)
                val tag = p.mark?.let { pen.write(it, 10.sp, FontWeight.SemiBold, tall = 13.sp) }
                val flag = if (mixed) Names.flag(p.place)?.let { Flags.cell(it) } else null
                val room = width - pen.px(76f + 10f).toInt()
                val on = vm.nowNext(c, now).first
                LogoInk(
                    pen.write(p.title, 14.5.sp, FontWeight.SemiBold, room - pen.px(20f + if (flag != null) 21f else 0f).toInt() - (tag?.let { it.size.width + pen.px(17f).toInt() } ?: 0), 2, 18.sp),
                    pen.write(letters(p.title), 18.sp, FontWeight.Bold), tag, flag, pen.write(on?.title ?: Tidy.group(c.group).title, 12.5.sp, FontWeight.Normal, room, tall = 17.sp), on
                )
            }.also { new ->
                val old = kept[0]
                old?.before = null
                new.before = old
                kept[0] = new
                if (old == null && channels.isNotEmpty()) { val top = rule.at(rule.scroll(roll.at.toFloat(), maxHeight.value, 22f)); for (i in top..minOf(top + seen - 2, channels.lastIndex)) new.ready(i) }
            }
        }
        FindChannel(vm, channels, roll, prefix)
        val scope = rememberCoroutineScope()
        val logos = remember(pen) { PictureShelf(context, scope, pen.px(54f).roundToInt(), pen.px(40f).roundToInt(), pen.px(8f), true) }
        LaunchedEffect(roll, channels, logos, seen) {
            snapshotFlow { roll.at }.collectLatest { r ->
                delay(if (roll.still) 0 else 70)
                val want = ArrayList<String>()
                for (k in 0..seen + 4) for (i in if (k == 0) intArrayOf(r) else intArrayOf(r + k * roll.way, r - k * roll.way)) channels.getOrNull(i)?.logo?.let { want += it }
                logos.want(want)
            }
        }
        val tick = rising(logos)
        val sheet = picture(R.drawable.flags)
        val density = LocalDensity.current
        val heart = remember(density.density) { Stamps.of(Icons.Filled.Favorite, with(density) { 12.dp.roundToPx() }) }
        val arrows = remember(density.density) { Stamps.of(Icons.Filled.SwapVert, with(density) { 21.dp.roundToPx() }) }
        val how = remember(pen, width, channels.size) {
            val room = width - pen.px(76f + 38f).toInt()
            // On two lines, unless the name has two already.
            listOf(pen.write(hint(channels.size), 12.5.sp, FontWeight.Normal, room, 2, 16.sp), pen.write(hint(channels.size, true), 12.5.sp, FontWeight.Normal, room, tall = 17.sp))
        }
        val liked = vm.favouriteKeys
        Quick(
            vm, roll, rule, keys, prefix, { channels[it].ref.key }, { i -> Tidy.channel(channels[i].name).title }, Modifier, seen, ready,
            stands = { !Names.isHeading(channels[it].name) }
        ) { i, top, near ->
            tick.intValue
            val c = channels[i]
            val l = ready.get(i) ?: return@Quick
            if (l.initials == null) { channel(ChannelInk(l.title, heading = true), top, near, false, null, null, false); return@Quick }
            val h = (LOGOS - GAP).dp.toPx()
            val carried = roll.carry?.line == i
            val under = if (carried) how[l.title.lineCount - 1] else l.under
            if (!carried && playing != null && c.ref.same(playing)) lineBack(top, h, Color(0x47D3142D))
            logo(l.initials, logos.get(c.logo), android.os.SystemClock.uptimeMillis(), Offset(10.dp.toPx(), top + 13.dp.toPx()), Size(54.dp.toPx(), 40.dp.toPx()), 8.dp.toPx())
            val left = 76.dp.toPx()
            val bar = if (l.on != null && !carried) 5.5.dp.toPx() else 0f
            val y = top + (h - l.title.size.height - (under?.size?.height ?: 0) - bar) / 2
            val middle = y + l.title.size.height / 2f
            var x = left
            if (l.flag != null) { val s = 14.dp.toPx(); if (sheet != null) flag(sheet, l.flag, Offset(x, middle - s / 2), s); x += 21.dp.toPx() }
            drawText(l.title, Color.White, Offset(x, y))
            x += l.title.size.width + 7.dp.toPx()
            l.tag?.let { tag(it, x, middle, Color(0x59D6CFCB), Color(0xFFCFC6C2)); x += it.size.width + 17.dp.toPx() }
            if (carried) drawImage(arrows, Offset(size.width - 12.dp.toPx() - arrows.width, top + (h - arrows.height) / 2f), colorFilter = ColorFilter.tint(Riggy.AccentBright))
            else if (liked.isNotEmpty() && c.ref.key in liked) drawImage(heart, Offset(x, middle - heart.height / 2f), colorFilter = ColorFilter.tint(Riggy.AccentBright))
            under?.let { drawText(it, if (carried) Riggy.Muted else Riggy.Dim, Offset(left, y + l.title.size.height)) }
            if (l.on != null && !carried) {
                // How far through it is.
                val at = Offset(left, y + l.title.size.height + (l.under?.size?.height ?: 0) + 3.dp.toPx())
                val full = size.width - left - 10.dp.toPx()
                val r = CornerRadius(1.25.dp.toPx())
                drawRoundRect(Color(0x24FFFFFF), at, Size(full, 2.5.dp.toPx()), r)
                drawRoundRect(Riggy.AccentBright, at, Size(full * l.on.progressAt(now), 2.5.dp.toPx()), r)
            }
        }
    }
}

/** The same channel as before in a list that has changed, otherwise the one that's on, or the first. */
private fun stay(roll: Roll, channels: List<Channel>, playing: MediaRef?) {
    roll.carry = null
    val last = roll.key
    var i = if (last != null) channels.indexOfFirst { it.ref.key == last } else -1
    if (i >= 0) { roll.shift(i - roll.at); return }
    if (playing != null && !roll.placed) i = channels.indexOfFirst { it.ref.same(playing) }
    if (i < 0) i = roll.at.coerceIn(0, max(0, channels.size - 1))
    while (i < channels.lastIndex && Names.isHeading(channels[i].name)) i++
    roll.jump(i)
}

/** Asked for by name, the remote goes to that channel's line. */
@Composable
private fun FindChannel(vm: AppViewModel, channels: List<Channel>, roll: Roll, prefix: String) {
    val pending = vm.focus.pending
    LaunchedEffect(pending, channels) {
        if (pending == null || !pending.startsWith("$prefix:")) return@LaunchedEffect
        val key = pending.substring(prefix.length + 1)
        if (channels.getOrNull(roll.at)?.ref?.key == key) return@LaunchedEffect
        val i = channels.indexOfFirst { it.ref.key == key }
        if (i >= 0) roll.jump(i)
    }
}

// ---------- categories ----------

private const val CHOICE = 41f + GAP

private class ChoiceInk(val title: TextLayoutResult, val count: TextLayoutResult?, val flag: IntOffset?, val icon: ImageBitmap?, val left: Float)

private fun ink(pen: Pen, r: HomeRow, width: Int, narrow: Boolean): ChoiceInk {
    val marked = r.icon != null || (r.place != null && !(r.inside && r.place.isEmpty()))
    val left = pen.px((if (r.inside) 24f else 12f) + if (marked) 30f else 0f)
    val count = if (narrow) null else r.count?.let { pen.write(NumberFormat.getIntegerInstance().format(it), 12.sp, FontWeight.Normal) }
    val room = width - left - pen.px(12f) - (count?.let { it.size.width + pen.px(8f) } ?: 0f) - if (r.opens != null) pen.px(19f) else 0f
    val flag = if (r.icon == null) r.place?.let { Names.flag(it) }?.let { Flags.cell(it) } else null
    val sign: ImageVector? = if (!marked || flag != null) null else r.icon ?: if (r.place.isNullOrEmpty()) Icons.Outlined.MoreHoriz else Icons.Outlined.Public
    return ChoiceInk(pen.write(r.title, 15.sp, FontWeight.Medium, room.toInt(), 2, 18.sp), count, flag, sign?.let { Stamps.of(it, pen.px(19f).roundToInt()) }, left)
}

private fun DrawScope.choice(l: ChoiceInk, r: HomeRow, top: Float, near: Float, chosen: Boolean, sheet: ImageBitmap?) {
    val h = (CHOICE - GAP).dp.toPx()
    val middle = top + h / 2
    if (chosen) lacquered(top, h)
    val lit = if (chosen) 1f else near
    val x = l.left - 30.dp.toPx()
    val side = 19.dp.toPx()
    if (l.flag != null) { if (sheet != null) flag(sheet, l.flag, Offset(x, middle - side / 2), side) }
    else if (l.icon != null) drawImage(l.icon, Offset(x, (middle - side / 2).roundToInt().toFloat()), colorFilter = ColorFilter.tint(lerp(if (r.red) Riggy.AccentBright else Riggy.Muted, Color.White, lit)))
    drawText(l.title, lerp(Riggy.Muted, Color.White, lit), Offset(l.left, (middle - l.title.size.height / 2f).roundToInt().toFloat()))
    val end = size.width - 12.dp.toPx() - if (r.opens != null) 19.dp.toPx() else 0f
    l.count?.let { drawText(it, lerp(Riggy.Dim, Color(0xE0FFFFFF), lit), Offset(end - it.size.width, middle - it.size.height / 2f)) }
    if (r.opens != null) {
        val c = lerp(Riggy.Dim, Color.White, lit)
        val s = 1.8.dp.toPx()
        val w = 10.dp.toPx() - s
        val tall = 6.dp.toPx() - s
        val left = size.width - 12.dp.toPx() - 10.dp.toPx() + s / 2
        val (a, b) = if (r.opens) middle + tall / 2 to middle - tall / 2 else middle - tall / 2 to middle + tall / 2
        drawLine(c, Offset(left, a), Offset(left + w / 2, b), s, StrokeCap.Round)
        drawLine(c, Offset(left + w / 2, b), Offset(left + w, a), s, StrokeCap.Round)
    }
}

/** Categories one under the other, for the remote. [selected] is red; coming in from the side goes to it. */
@Composable
fun ChoiceList(vm: AppViewModel, rows: List<HomeRow>, roll: Roll, prefix: String, selected: String, modifier: Modifier, onPick: (HomeRow) -> Unit) {
    val pen = rememberPen()
    BoxWithConstraints(modifier) {
        val width = constraints.maxWidth
        val narrow = maxWidth.value < 170f
        val seen = (maxHeight.value / CHOICE).toInt() + 3
        val rule = remember(rows) { Rule(rows.size, CHOICE) }
        fun place(key: String?) = rows.indexOfFirst { it.key == key }
        remember(rows) {
            // A country opened or closed: the remote stays on the line it was on.
            val i = roll.key?.let(::place) ?: -1
            if (i >= 0) roll.shift(i - roll.at) else roll.jump(place(selected).coerceAtLeast(0))
        }
        val kept = remember(width, pen) { arrayOfNulls<Ready<ChoiceInk>>(1) }
        val ready = remember(kept, rows) {
            Ready(rows.size) { i -> ink(pen, rows[i], width, narrow) }.also { new ->
                kept[0] = new
                if (rows.isNotEmpty()) { val top = rule.at(rule.scroll(roll.at.toFloat(), maxHeight.value, 22f)); for (i in top..minOf(top + seen - 2, rows.lastIndex)) new.ready(i) }
            }
        }
        val pending = vm.focus.pending
        LaunchedEffect(pending, rows) {
            if (pending == null || !pending.startsWith("$prefix:")) return@LaunchedEffect
            val i = place(pending.substring(prefix.length + 1)).let { if (it < 0) place(selected) else it }
            if (i >= 0 && i != roll.at) roll.jump(i)
        }
        val sheet = picture(R.drawable.flags)
        Quick(
            vm, roll, rule, QuickKeys({ i -> rows.getOrNull(i)?.let(onPick) }), prefix, { rows[it].key }, { i -> val r = rows[i]; "${r.title} ${r.count ?: ""}" }, Modifier, seen, ready,
            enter = { place(selected).takeIf { it >= 0 } }
        ) { i, top, near -> ready.get(i)?.let { choice(it, rows[i], top, near, rows[i].key == selected, sheet) } }
    }
}
