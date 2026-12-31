@file:Suppress("DEPRECATION")

package com.riggyiptv.app.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.res.painterResource
import com.riggyiptv.app.R
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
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
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.NotificationsActive
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.NotificationsNone
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.ContentKind
import com.riggyiptv.app.core.Favourite
import com.riggyiptv.app.core.GoingOn
import com.riggyiptv.app.core.Movie
import com.riggyiptv.app.core.Versions
import com.riggyiptv.app.core.WatchEntry
import com.riggyiptv.app.core.XtreamParser
import java.util.Calendar

/** Home: three big pictures into the app, what you were watching, then rows of what you watch. */
@Composable
fun HomeScreen(vm: AppViewModel, compact: Boolean) {
    val now = rememberNow()
    val live = (vm.live as? Load.Ready)?.data?.channels.orEmpty()
    val recentChannels = vm.history.filter { it.ref.kind == ContentKind.LIVE }
    val carryOn = vm.goingOn
    // Before anything has been watched, the first few channels of the playlist stand in.
    // (In 4K and in HD it's still the same channel: the one that was on last stands for both.)
    val mine = (recentChannels.asSequence() + live.asSequence().take(24).map { WatchEntry(it.ref, it.name, it.group, it.logo) }).distinctBy { Versions.same(it.title, it.subtitle) }.take(8).toList()
    val resume = listOfNotNull(carryOn.firstOrNull(), recentChannels.firstOrNull()?.let { GoingOn(it) }).maxByOrNull { it.entry.updatedAt }
        ?: vm.favourites.firstOrNull { it.ref.kind == ContentKind.LIVE }?.let { GoingOn(WatchEntry(it.ref, it.title, it.group, it.image)) }
        ?: mine.firstOrNull()?.let { GoingOn(it) }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        // The pictures and the bar fill the first page, with the next row just showing.
        val tall = (maxHeight - 50.dp - 10.dp - 14.dp - 62.dp - 46.dp).coerceIn(180.dp, 420.dp)
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 28.dp)) {
            Row(Modifier.fillMaxWidth().height(50.dp), verticalAlignment = Alignment.CenterVertically) {
                ScreenTitle(greeting(), Section.HOME)
                Spacer(Modifier.weight(1f))
                VpnPill(vm)
                Spacer(Modifier.width(16.dp))
                Clock(vm.settings.use24h)
            }
            Spacer(Modifier.height(10.dp))
            vm.activePlaylist?.let { p -> remember(p.expiresAt, now / 3_600_000) { XtreamParser.ending(p.expiresAt, System.currentTimeMillis()) } }?.let {
                Text(it, color = Riggy.Amber, fontSize = 15.sp, modifier = Modifier.padding(start = 4.dp, bottom = 10.dp))
            }
            if (vm.activePlaylist == null) Welcome(vm)
            else {
                val cards = listOf(
                    Triple(Section.LIVE, if (compact) R.drawable.card_live_wide else R.drawable.card_live_tall, count(vm.liveShelves?.total, "channel", "channels", "Watch now")),
                    Triple(Section.MOVIES, if (compact) R.drawable.card_movies_wide else R.drawable.card_movies_tall, count(vm.movieShelves?.total, "film", "films", "Films")),
                    Triple(Section.SERIES, if (compact) R.drawable.card_series_wide else R.drawable.card_series_tall, count(vm.seriesShelves?.total, "series", "series", "Box sets"))
                )
                if (compact) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    for ((s, picture, detail) in cards) PictureCard(vm, s, picture, detail, Modifier.fillMaxWidth().height(150.dp))
                } else Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    for ((s, picture, detail) in cards) PictureCard(vm, s, picture, detail, Modifier.weight(1f).height(tall))
                }
                Spacer(Modifier.height(14.dp))
                ResumeBar(vm, resume, now)
            }
            if (mine.isNotEmpty()) {
                HomeRow("Your channels")
                LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = ROW) {
                    items(mine, key = { it.ref.key }) { ChannelCard(vm, it, now) }
                }
            }
            if (vm.tonight.size > 1) {
                HomeRow("Tonight")
                LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp), contentPadding = ROW) {
                    items(vm.tonight, key = { it.key }) { TonightCard(vm, it) }
                }
            }
            if (carryOn.isNotEmpty()) {
                HomeRow("Continue watching")
                LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), contentPadding = ROW) {
                    itemsIndexed(carryOn.take(20), key = { _, g -> g.entry.ref.key }) { i, g ->
                        RecentCard(vm, g.entry, why = g, modifier = Modifier.menuOrHold(vm) {
                            // The one beside it is next, or what's above.
                            val beside = carryOn.getOrNull(i + 1) ?: carryOn.getOrNull(i - 1)
                            vm.setAside(g)
                            vm.focus.request(beside?.let { "home:recent:${it.entry.ref.key}" } ?: "home:resume")
                        })
                    }
                }
            }
            if (vm.favourites.isNotEmpty()) {
                HomeRow("Favourites")
                LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), contentPadding = ROW) {
                    items(vm.favourites.take(20), key = { it.ref.key }) { HomeFavourite(vm, it) }
                }
            }
            val films = remember(vm.movieShelves) { vm.movieShelves?.some.orEmpty().filterIsInstance<Movie>() }
            if (films.isNotEmpty()) {
                HomeRow(if (vm.movieShelves?.hasNew == true) "New films" else "Films to try")
                LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp), contentPadding = ROW) {
                    items(films, key = { it.ref.key }) { m ->
                        PosterCard(m.name, m.year, m.poster, "home:film:${m.ref.key}", false, Modifier.width(118.dp)) { vm.push(Screen.MovieDetail(m)) }
                    }
                }
            }
        }
    }
}

private fun count(n: Int?, one: String, many: String, none: String) =
    if (n == null || n == 0) none else counted(n, one, many)

private val ROW = PaddingValues(horizontal = 4.dp, vertical = 8.dp)

@Composable
private fun HomeRow(title: String) {
    Spacer(Modifier.height(16.dp))
    Text(title, color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.Bold)
}

private fun greeting(): String = when (Calendar.getInstance().get(Calendar.HOUR_OF_DAY)) {
    in 5..11 -> "Good morning"
    in 12..17 -> "Good afternoon"
    else -> "Good evening"
}

@Composable
private fun Welcome(vm: AppViewModel) {
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(Color.Black).border(1.dp, Riggy.Metal, RoundedCornerShape(24.dp))) {
        Image(painterResource(R.drawable.card_live_wide), null, Modifier.matchParentSize(), contentScale = ContentScale.Crop, alignment = Alignment.CenterEnd)
        Box(Modifier.matchParentSize().background(Brush.horizontalGradient(0f to Color(0xF2000000), 0.45f to Color(0xD9000000), 1f to Color(0x40000000))))
        Column(Modifier.padding(34.dp)) {
            Text("Your TV, films and series\nin one place", color = Color.White, fontSize = 34.sp, lineHeight = 40.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(10.dp))
            Text(
                "Add the login or M3U link from your TV provider, here or from your phone, and everything appears on this page.",
                color = Color.White.copy(alpha = 0.88f), fontSize = 16.sp, modifier = Modifier.widthIn(max = 480.dp)
            )
            Spacer(Modifier.height(20.dp))
            TvButton("Add a playlist", { vm.push(Screen.EditPlaylist(null)) }, focusKey = "first:HOME", style = ButtonStyle.Light)
        }
    }
}

/** A way into the app: a picture with the section's name and how much is in it. */
@Composable
private fun PictureCard(vm: AppViewModel, section: Section, picture: Int, detail: String, modifier: Modifier) {
    TvSurface(
        onClick = { vm.go(section, focusContent = true) }, focusKey = if (section == Section.LIVE) "first:HOME" else "home:${section.name}",
        modifier = modifier, shape = RoundedCornerShape(22.dp), color = Color.Black, focusedColor = Color.Black, scaleOnFocus = 1.03f
    ) { focused ->
        Image(painterResource(picture), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop, alpha = if (focused) 1f else 0.86f)
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color(0xD9000000))))
        Column(Modifier.align(Alignment.BottomStart).padding(horizontal = 20.dp, vertical = 16.dp)) {
            Text(section.label, color = Color.White, fontSize = 22.sp, lineHeight = 28.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, maxLines = 1)
            Text(detail, color = Riggy.Muted, fontSize = 14.sp, maxLines = 1)
        }
    }
}

/** What to carry on with, one press away. Live channels show the programme that's on now. */
@Composable
private fun ResumeBar(vm: AppViewModel, line: GoingOn?, now: Long) {
    val shape = RoundedCornerShape(20.dp)
    if (line == null) {
        val failed = vm.live as? Load.Failed
        Row(Modifier.fillMaxWidth().heightIn(min = 62.dp).background(Riggy.Panel, shape).border(1.dp, Riggy.Metal, shape).padding(horizontal = 18.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
            if (failed != null) {
                Column(Modifier.weight(1f)) {
                    Text("Couldn't load your playlist", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                    Text(failed.message, color = Riggy.Muted, fontSize = 13.sp, maxLines = 3, overflow = TextOverflow.Ellipsis)
                }
                Spacer(Modifier.width(14.dp))
                TvButton("Try again", { vm.retryLive() }, focusKey = "home:retry", style = ButtonStyle.Primary)
            } else {
                CircularProgressIndicator(color = Color.White, strokeWidth = 2.dp, modifier = Modifier.size(24.dp))
                Spacer(Modifier.width(14.dp))
                Text("Loading your channels…", color = Color.White, fontSize = 15.sp)
            }
        }
        return
    }
    val entry = line.entry
    val live = entry.ref.kind == ContentKind.LIVE
    val on = if (live) vm.channelByRef(entry.ref)?.let { vm.nowNext(it, now).first } else null
    TvSurface(onClick = { vm.playEntry(entry) }, focusKey = "home:resume", modifier = Modifier.fillMaxWidth().height(62.dp), shape = shape, scaleOnFocus = 1.01f) { _ ->
        Row(Modifier.fillMaxSize().padding(start = 12.dp, end = 20.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(40.dp).background(Color.White, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.PlayArrow, if (live) "Watch" else if (line.why == GoingOn.Why.BEGUN) "Resume" else "Play", tint = Color.Black, modifier = Modifier.size(24.dp))
            }
            Spacer(Modifier.width(14.dp))
            Column(Modifier.weight(1f)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(called(entry).first, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
                    Spacer(Modifier.width(12.dp))
                    Text(
                        if (live) on?.title ?: "Live" else if (entry.durationMs > 0 || line.why != GoingOn.Why.BEGUN) line.short() else "",
                        color = if (line.why == GoingOn.Why.NEW) Riggy.AccentBright else Riggy.Muted, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.widthIn(max = 260.dp)
                    )
                }
                val f = if (live) on?.progressAt(now) else if (line.why == GoingOn.Why.BEGUN) entry.progress else null
                if (f != null) { Spacer(Modifier.height(6.dp)); ProgressLine(f, Modifier.fillMaxWidth(), height = 3.dp) }
            }
        }
    }
}

/** A programme of this evening: when, what, and where. OK sets a reminder, or takes it away again. */
@Composable
private fun TonightCard(vm: AppViewModel, e: AppViewModel.Evening) {
    val set = vm.isReminded(e.channel, e.programme)
    TvSurface(onClick = { vm.remind(e.channel, e.programme) }, focusKey = "home:tonight:${e.key}", modifier = Modifier.width(226.dp).height(116.dp), shape = RoundedCornerShape(16.dp), scaleOnFocus = 1.04f) { focused ->
        Column(Modifier.fillMaxSize().padding(start = 14.dp, end = 12.dp, top = 9.dp, bottom = 11.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(formatClock(e.programme.start, vm.settings.use24h), fontSize = 19.sp, lineHeight = 25.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, style = androidx.compose.ui.text.TextStyle(brush = Riggy.MetalText), modifier = Modifier.weight(1f))
                Icon(if (set) Icons.Filled.NotificationsActive else Icons.Outlined.NotificationsNone, if (set) "Reminder set" else "Remind me", tint = if (set) Riggy.AccentBright else if (focused) Color.White else Riggy.Dim, modifier = Modifier.size(20.dp))
            }
            Text(e.programme.title, color = Color.White, fontSize = 14.5.sp, lineHeight = 18.sp, fontWeight = FontWeight.SemiBold, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(top = 2.dp))
            Spacer(Modifier.weight(1f))
            Row(verticalAlignment = Alignment.CenterVertically) {
                Artwork(e.channel.logo, e.channel.name, Modifier.size(20.dp).clip(RoundedCornerShape(5.dp)), contentScale = ContentScale.Fit)
                Spacer(Modifier.width(8.dp))
                ChannelTitle(e.channel.name, 12.5.sp, Modifier.weight(1f), weight = FontWeight.Medium, tag = false)
                Text("${(e.programme.stop - e.programme.start) / 60_000} min", color = Riggy.Dim, fontSize = 12.sp, maxLines = 1)
            }
        }
    }
}

@Composable
internal fun ChannelCard(vm: AppViewModel, e: WatchEntry, now: Long) {
    val on = vm.channelByRef(e.ref)?.let { vm.nowNext(it, now).first }
    TvSurface(onClick = { vm.playEntry(e) }, focusKey = "home:ch:${e.ref.key}", modifier = Modifier.width(210.dp).height(72.dp), shape = RoundedCornerShape(16.dp), scaleOnFocus = 1.04f) { _ ->
        Row(Modifier.fillMaxSize().padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically) {
            Artwork(e.image, e.title, Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)), contentScale = ContentScale.Fit)
            Spacer(Modifier.width(11.dp))
            Column(Modifier.weight(1f)) {
                ChannelTitle(e.title, 14.sp, weight = FontWeight.Bold)
                Text(on?.title ?: com.riggyiptv.app.core.Tidy.group(e.subtitle).title.ifBlank { "Live" }, color = Riggy.Dim, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (on != null) { Spacer(Modifier.height(5.dp)); ProgressLine(on.progressAt(now), Modifier.fillMaxWidth(), height = 3.dp) }
            }
        }
    }
}

@Composable
private fun HomeFavourite(vm: AppViewModel, f: Favourite) {
    val live = f.ref.kind == ContentKind.LIVE
    // Channels and films share one height, so a mixed row lines up.
    TvSurface(onClick = { vm.playFavourite(f) }, focusKey = "home:fav:${f.ref.key}", modifier = Modifier.width(118.dp), shape = RoundedCornerShape(12.dp), scaleOnFocus = 1.05f) { _ ->
        Column {
            Box(Modifier.fillMaxWidth().height(148.dp).background(Riggy.Panel2), contentAlignment = Alignment.Center) {
                Artwork(f.image, f.title, if (live) Modifier.size(78.dp).clip(RoundedCornerShape(16.dp)) else Modifier.fillMaxSize(), contentScale = if (live) ContentScale.Fit else ContentScale.Crop)
            }
            Text(shownName(f.ref, f.title), color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 9.dp, vertical = 8.dp))
        }
    }
}

@Composable
fun Tag(text: String, modifier: Modifier = Modifier, color: Color = Riggy.Accent) {
    Text(text, color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.ExtraBold, maxLines = 1, modifier = modifier.background(color, RoundedCornerShape(8.dp)).padding(horizontal = 9.dp, vertical = 4.dp))
}

@Composable
fun RecentCard(vm: AppViewModel, entry: WatchEntry, focusKey: String = "home:recent:${entry.ref.key}", width: Int = 196, why: GoingOn = GoingOn(entry), modifier: Modifier = Modifier) {
    val (name, detail) = called(entry)
    TvSurface(
        onClick = { vm.playEntry(entry) },
        focusKey = focusKey,
        modifier = modifier.width(width.dp).height(112.dp),
        shape = RoundedCornerShape(14.dp)
    ) { _ ->
        // Channels and recordings only have a logo, which must not be cropped like film artwork.
        val live = entry.ref.kind == ContentKind.LIVE || entry.ref.kind == ContentKind.CATCHUP
        Box(Modifier.fillMaxSize()) {
            Artwork(entry.image, if (live) "" else name, if (live) Modifier.padding(start = 11.dp, top = 10.dp).size(width = 60.dp, height = 40.dp) else Modifier.fillMaxSize(), contentScale = if (live) ContentScale.Fit else ContentScale.Crop,
                placeholder = Brush.linearGradient(if (live) listOf(Color.Transparent, Color.Transparent) else listOf(Riggy.Panel2, Color(0xFF231C1E))))
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color(0xE6050405)))))
            Column(Modifier.align(Alignment.BottomStart).padding(horizontal = 11.dp, vertical = 9.dp)) {
                Text(name, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (why.why != GoingOn.Why.BEGUN) Text(why.short(), color = if (why.why == GoingOn.Why.NEW) Riggy.AccentBright else Color.White, fontSize = 12.5.sp, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                else if (detail.isNotBlank()) Text(detail, color = Riggy.Muted, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (entry.durationMs > 0) {
                    Spacer(Modifier.height(5.dp))
                    ProgressLine(entry.progress, Modifier.fillMaxWidth())
                }
            }
        }
    }
}
