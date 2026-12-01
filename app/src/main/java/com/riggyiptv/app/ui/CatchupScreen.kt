package com.riggyiptv.app.ui

import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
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
    val days = channel.catchupDays.coerceIn(1, 14)
    val selected = (vm.selectedCatchupDay[channel.ref.key] ?: 0).coerceIn(0, days - 1)
    val load = vm.catchupFor(channel)
    val use24 = vm.settings.use24h

    Column(Modifier.fillMaxSize()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Artwork(channel.logo, channel.name, Modifier.size(width = 64.dp, height = 42.dp).clip(RoundedCornerShape(6.dp)), contentScale = ContentScale.Fit)
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Text("Catch up  ·  ${channel.name}", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text("Your provider keeps up to $days days for this channel. Press OK on a programme to watch it.", color = Riggy.Muted, fontSize = 13.sp)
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
                val shown = remember(load.data, selected, now / 60_000) {
                    load.data
                        .filter { it.start in from until to && Catchup.isWatchable(it, days, now, trustFlag) }
                        .sortedByDescending { it.start }
                }
                if (shown.isEmpty()) {
                    MessageState(
                        "Nothing to catch up for this day",
                        if (load.data.isEmpty()) "Your provider didn't list any past programmes for this channel."
                        else "There are no recorded programmes on this channel for this day. Try another day."
                    )
                } else {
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
                if (p.description.isNotBlank()) {
                    Text(p.description, color = Riggy.Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            if (onNow) {
                Spacer(Modifier.width(10.dp))
                Text("On now · watch from start", color = Riggy.Green, fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}
