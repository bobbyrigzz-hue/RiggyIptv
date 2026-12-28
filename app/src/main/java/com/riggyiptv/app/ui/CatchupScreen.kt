@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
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
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Catchup
import com.riggyiptv.app.core.Channel
import com.riggyiptv.app.core.Programme
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import kotlin.math.max
import kotlin.math.min

/** Start of the local day [daysAgo] days before [now]. */
private fun dayStart(now: Long, daysAgo: Int): Long = Calendar.getInstance().apply {
    timeInMillis = now
    set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0); set(Calendar.MILLISECOND, 0)
    add(Calendar.DAY_OF_YEAR, -daysAgo)
}.timeInMillis

@Composable
fun CatchupScreen(vm: AppViewModel, channel: Channel) {
    LaunchedEffect(channel.ref.key) { vm.ensureCatchup(channel) }
    val now = rememberNow()
    val screenKey = Screen.Catchup(channel).key
    val days = channel.catchupDays.coerceIn(1, Catchup.MOST_DAYS)
    val load = vm.catchupFor(channel)
    // Soon after midnight there's nothing of today yet: then it opens at yesterday.
    val opens = remember(load, now / 600_000) {
        val today = dayStart(now, 0)
        if (days > 1 && load is Load.Ready && load.data.any { it.hasArchive }.let { flag -> load.data.none { it.start >= today && Catchup.isWatchable(it, days, now, flag) } } && Catchup.hours(channel.epgId, today, days, now).isEmpty()) 1 else 0
    }
    val selected = (vm.selectedCatchupDay[channel.ref.key] ?: opens).coerceIn(0, days - 1)
    LaunchedEffect(opens) { if (opens == 1 && vm.selectedCatchupDay[channel.ref.key] == null && vm.focus.last == "first:$screenKey") vm.focus.request("cu:day:1") }
    val use24 = vm.settings.use24h

    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Artwork(channel.logo, channel.name, Modifier.size(width = 64.dp, height = 42.dp).clip(RoundedCornerShape(6.dp)), contentScale = ContentScale.Fit)
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                ChannelTitle(channel.name, 22.sp, weight = FontWeight.Bold, wide = true)
                Text("Your provider keeps ${if (days == 1) "one day" else "$days days"} of this channel. Press OK on a programme to watch it.", color = Riggy.Muted, fontSize = 13.sp)
            }
            TvButton("Refresh", { vm.ensureCatchup(channel, force = true) }, icon = Icons.Filled.Refresh, focusKey = "cu:refresh")
        }
        Spacer(Modifier.height(10.dp))
        LazyRow(horizontalArrangement = Arrangement.spacedBy(6.dp), contentPadding = PaddingValues(4.dp)) {
            items((0 until days).toList(), key = { "d$it" }) { d ->
                val label = when (d) {
                    0 -> "Today"
                    1 -> "Yesterday"
                    else -> SimpleDateFormat("EEE d MMM", Locale.getDefault()).format(Date(dayStart(now, d)))
                }
                GroupPill(label, d == selected, { vm.selectedCatchupDay[channel.ref.key] = d }, focusKey = if (d == 0) "first:$screenKey" else "cu:day:$d")
            }
        }
        Spacer(Modifier.height(8.dp))

        when (load) {
            is Load.Loading, Load.Idle -> LoadingState("Loading past programmes…")
            is Load.Failed -> MessageState("Couldn't load catch-up", load.message, isError = true) {
                TvButton("Try again", { vm.ensureCatchup(channel, force = true) }, icon = Icons.Filled.Refresh, focusKey = "cu:retry", style = ButtonStyle.Primary)
            }
            is Load.Ready -> {
                val trustFlag = remember(load.data) { load.data.any { it.hasArchive } }
                val from = dayStart(now, selected)
                val to = from + Catchup.DAY_MS
                val listed = remember(load.data, selected, now / 60_000) {
                    load.data
                        .filter { it.start in from until to && Catchup.isWatchable(it, days, now, trustFlag) }
                        .sortedByDescending { it.start }
                }
                // Many providers keep recordings for longer than the names of what was on: those days go by the hour.
                val shown = listed.ifEmpty { remember(from, days, now / 3_600_000) { Catchup.hours(channel.epgId, from, days, now) } }
                if (listed.isEmpty() && shown.isNotEmpty()) Text(
                    "Your provider has no programme names for this day, so it goes by the hour.", color = Riggy.Dim, fontSize = 13.sp, modifier = Modifier.padding(start = 6.dp, bottom = 4.dp)
                )
                if (shown.isEmpty()) {
                    MessageState("Nothing to catch up for this day", "Your provider has no recordings of this channel for this day. Try another day.", icon = sectionIcon(Section.CATCHUP))
                } else if (LocalRemote.current) PastList(vm, channel, shown, now, use24, vm.roll("catchup:${channel.ref.key}:$selected"), Modifier.fillMaxSize()) { vm.focus.request(if (selected == 0) "first:$screenKey" else "cu:day:$selected") }
                else {
                    LazyColumn(
                        state = vm.listState("catchup:${channel.ref.key}:$selected"),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                        contentPadding = PaddingValues(start = 4.dp, end = 8.dp, top = 4.dp, bottom = 24.dp)
                    ) {
                        items(shown, key = { "p${it.start}" }) { p ->
                            CatchupRow(vm, channel, p, now, use24)
                        }
                    }
                }
            }
        }
    }
}

private const val PAST = 66f + GAP

private class PastInk(val time: TextLayoutResult, val title: TextLayoutResult, val about: TextLayoutResult?)

/** The programmes of a day, for the remote. */
@Composable
private fun PastList(vm: AppViewModel, channel: Channel, shown: List<Programme>, now: Long, use24: Boolean, roll: Roll, modifier: Modifier, onUp: () -> Unit) {
    val pen = rememberPen()
    BoxWithConstraints(modifier.padding(start = 4.dp, end = 8.dp, top = 4.dp)) {
        val width = constraints.maxWidth
        val prefix = "cu:${channel.ref.key}"
        val seen = (maxHeight.value / PAST).toInt() + 3
        fun place(key: String?) = shown.indexOfFirst { "${it.start}" == key }
        val rule = remember(shown) { Rule(shown.size, PAST) }
        remember(shown) { place(roll.key).let { if (it >= 0) roll.shift(it - roll.at) else roll.jump(roll.at.coerceIn(0, shown.lastIndex)) } }
        val here = remember(pen) { pen.write("On now, from the start", 13.sp, FontWeight.SemiBold) }
        val ready = remember(shown, width, pen, use24) {
            Ready(shown.size) { i ->
                val p = shown[i]
                val room = width - pen.px(14f + 130f + 14f).toInt() - if (p.isOnAt(now)) here.size.width + pen.px(10f).toInt() else 0
                PastInk(
                    pen.write("${formatClock(p.start, use24)} – ${formatClock(p.stop, use24)}", 14.sp, FontWeight.Normal), pen.write(p.title, 16.sp, FontWeight.SemiBold, room),
                    vm.about(p).ifBlank { null }?.let { pen.write(it, 13.sp, FontWeight.Normal, room, tall = 18.sp) }
                )
            }.also { r -> for (i in max(0, roll.at - seen / 2) until min(shown.size, roll.at + seen)) r.ready(i) }
        }
        val pending = vm.focus.pending
        LaunchedEffect(pending, shown) {
            if (pending == null || !pending.startsWith("$prefix:")) return@LaunchedEffect
            place(pending.substring(prefix.length + 1)).let { if (it >= 0) roll.jump(it) }
        }
        Quick(
            vm, roll, rule, QuickKeys({ vm.playCatchup(channel, shown[it]) }, onUp = onUp), prefix, { "${shown[it].start}" }, { "${shown[it].title}, ${formatClock(shown[it].start, use24)}" }, Modifier, seen, ready
        ) { i, top, near ->
            val l = ready.get(i) ?: return@Quick
            val h = (PAST - GAP).dp.toPx()
            if (near < 0.5f) lineBack(top, h, Color(0x0BFFFFFF))
            val middle = top + h / 2
            drawText(l.time, lerp(Riggy.Muted, Color.White, near), Offset(14.dp.toPx(), middle - l.time.size.height / 2f))
            val y = middle - (l.title.size.height + (l.about?.size?.height ?: 0)) / 2f
            drawText(l.title, Color.White, Offset(144.dp.toPx(), y))
            l.about?.let { drawText(it, Riggy.Muted, Offset(144.dp.toPx(), y + l.title.size.height)) }
            if (shown[i].isOnAt(now)) drawText(here, Riggy.Green, Offset(size.width - 14.dp.toPx() - here.size.width, middle - here.size.height / 2f))
        }
    }
}

@Composable
private fun CatchupRow(vm: AppViewModel, channel: Channel, p: Programme, now: Long, use24: Boolean) {
    val onNow = p.isOnAt(now)
    TvSurface(
        onClick = { vm.playCatchup(channel, p) },
        focusKey = "cu:${channel.ref.key}:${p.start}",
        modifier = Modifier.fillMaxWidth().height(66.dp),
        scaleOnFocus = 1.02f
    ) { focused ->
        Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                "${formatClock(p.start, use24)} – ${formatClock(p.stop, use24)}",
                color = if (focused) Color.White else Riggy.Muted, fontSize = 14.sp, modifier = Modifier.width(130.dp), maxLines = 1
            )
            Column(Modifier.weight(1f)) {
                Text(p.title, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                val about = remember(p) { vm.about(p) }
                if (about.isNotBlank()) {
                    Text(about, color = Riggy.Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            if (onNow) {
                Spacer(Modifier.width(10.dp))
                Text("On now, from the start", color = Riggy.Green, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
