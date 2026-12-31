package com.riggyiptv.app.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.outlined.DateRange
import androidx.compose.material.icons.outlined.FileDownload
import androidx.compose.material.icons.outlined.Info
import androidx.compose.material.icons.outlined.List
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.NetworkCheck
import androidx.compose.material.icons.outlined.NewReleases
import androidx.compose.material.icons.outlined.PhoneIphone
import androidx.compose.material.icons.outlined.PlayCircle
import androidx.compose.material.icons.outlined.Public
import androidx.compose.material.icons.outlined.Subtitles
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material.icons.outlined.VolumeUp
import androidx.compose.material.icons.outlined.WbSunny
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.ui.SubtitleView
import com.riggyiptv.app.BuildConfig
import com.riggyiptv.app.R
import com.riggyiptv.app.core.AppLayout
import com.riggyiptv.app.core.Lands
import com.riggyiptv.app.core.LiveFormat
import com.riggyiptv.app.core.Pace
import com.riggyiptv.app.core.PlaylistType
import com.riggyiptv.app.core.Tidy
import com.riggyiptv.app.core.WordSize
import com.riggyiptv.app.core.languageName
import com.riggyiptv.app.data.Trouble
import com.riggyiptv.app.player.TvPace
import com.riggyiptv.app.ui.AppViewModel.Coming
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

/** What there is to tell after an update; goes with [AppViewModel.NEWS]. */
private val NEWS = listOf(
    "Choose your countries: your lists, the guide and search are then only about those. It's on the home, and here under Categories.",
    "What's on tonight on your own channels stands with the TV Guide on the home. OK sets a reminder.",
    "Connection check, here in Settings: does something stop, it finds out whether it's your Wi-Fi, your internet, your provider or your subscription.",
    "Continue watching has the next episode of each series ready, and says when a new one has come out. To take one away, hold OK on it.",
    "The same channel or film in 4K, Full HD or HD: change it with the Quality button. When a channel keeps stopping, a lighter one is offered.",
    "The app brings new versions itself: choose Update now, here in Settings. You don't need Downloader any more.",
    "Your favourite channels can be in your own order: press Menu on one, or choose the arrows beside it, and move it up or down.",
    "The language you choose for the sound is remembered, subtitles stay on for the next episode, and they can be larger or smaller.",
    "Under Sound: Even volume, for loud and quiet channels at the same loudness.",
    "Under Playback: the app can open straight away with the channel you watched last.",
    "The next episode shows itself in the last seconds of this one, and films and series have their trailers when your provider sends them.",
    "In the player: Lip sync for words that don't fit the lips, Speed for films, and Details of the stream."
)

/** One line of the menu down the side, and what's beside it. */
private class Part(val key: String, val label: String, val icon: ImageVector, val red: Boolean = false, val body: @Composable () -> Unit)

private fun parts(vm: AppViewModel): List<Part> = listOfNotNull(
    vm.newer?.let { v -> Part(NEWER, "Update to ${v.name}", Icons.Outlined.FileDownload, red = true) { Newer(vm) } },
    if (vm.hasNews) Part("news", "What's new", Icons.Outlined.NewReleases, red = true) { News(vm) } else null,
    Part("playlist", "Playlists", Icons.Outlined.List) { Lists(vm) },
    if (vm.activePlaylist != null) Part("see", "Categories", Icons.Outlined.Visibility) { Seen(vm) } else null,
    Part("play", "Playback", Icons.Outlined.PlayCircle) { Playing(vm) },
    Part("sound", "Sound", Icons.Outlined.VolumeUp) { Sound(vm) },
    Part("words", "Subtitles", Icons.Outlined.Subtitles) { Words(vm) },
    Part("guide", "Guide and clock", Icons.Outlined.DateRange) { Times(vm) },
    Part("look", "Layout and weather", Icons.Outlined.WbSunny) { Look(vm) },
    Part(LINE, "Connection check", Icons.Outlined.NetworkCheck) { LineCheckPart(vm) },
    Part("phone", "Add from phone", Icons.Outlined.PhoneIphone) { Phone(vm) },
    Part("data", "Data and privacy", Icons.Outlined.Lock) { Data(vm) },
    Part("about", "About", Icons.Outlined.Info) { About() }
)

/** The part of Settings where a newer version is got ([AppViewModel.settingsPart]). */
const val NEWER = "newer"
/** And the one with the check of the connection. */
const val LINE = "line"

/** A menu down the side, and what belongs to its line beside it. On a phone everything is one long page. */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun SettingsScreen(vm: AppViewModel) {
    val parts = parts(vm)
    if (!LocalRemote.current && LocalConfiguration.current.screenWidthDp < 700) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(end = 12.dp, bottom = 40.dp)) {
            ScreenTitle("Settings", Section.SETTINGS)
            for (p in parts) { Spacer(Modifier.height(12.dp)); p.body() }
        }
        return
    }
    val now = parts.firstOrNull { it.key == vm.settingsPart } ?: parts.first()
    val chosen = remember { FocusRequester() }
    val beside = remember { FocusRequester() }
    Row(Modifier.fillMaxSize()) {
        Column(
            Modifier.width(236.dp).fillMaxHeight().focusProperties { enter = { chosen }; exit = { if (it == FocusDirection.Right) beside else FocusRequester.Default } }.focusGroup()
                .verticalScroll(rememberScrollState()).padding(start = 3.dp, end = 3.dp, bottom = 16.dp)
        ) {
            ScreenTitle("Settings", Section.SETTINGS)
            Spacer(Modifier.height(10.dp))
            for (p in parts) key(p.key) { Line(p, p === now, chosen, { vm.settingsPart = p.key }) { runCatching { beside.requestFocus() } } }
        }
        Spacer(Modifier.width(18.dp))
        key(now.key) {
            val come = remember { Animatable(0f) }
            LaunchedEffect(Unit) { come.animateTo(1f, tween(160)) }
            Column(
                Modifier.weight(1f).fillMaxHeight()
                    .graphicsLayer { alpha = come.value; translationX = (1f - come.value) * 14.dp.toPx() }
                    .focusRequester(beside).focusProperties { exit = { if (it == FocusDirection.Left) chosen else FocusRequester.Default } }.focusGroup()
                    .verticalScroll(rememberScrollState()).padding(start = 4.dp, end = 8.dp, top = 2.dp, bottom = 40.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) { now.body() }
        }
    }
}

/** What's beside the menu follows the remote as it goes along. */
@Composable
private fun Line(p: Part, on: Boolean, chosen: FocusRequester, here: () -> Unit, open: () -> Unit) {
    TvSurface(
        onClick = { here(); open() }, focusKey = "settings:part:${p.key}",
        modifier = Modifier.fillMaxWidth().padding(vertical = 1.5.dp).height(41.dp)
            .then(if (on) Modifier.focusRequester(chosen).focusKey("first:SETTINGS") else Modifier)
            .onFocusChanged { if (it.isFocused) here() },
        shape = RoundedCornerShape(12.dp), color = Color.Transparent, focusedColor = Color.Transparent, brush = if (on) Riggy.Lacquer else null,
        scaleOnFocus = 1.01f, idleBorder = Color.Transparent
    ) { _ ->
        Row(Modifier.fillMaxSize().padding(horizontal = 13.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(p.icon, null, tint = if (on) Color.White else if (p.red) Riggy.AccentBright else Riggy.Muted, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(12.dp))
            Text(p.label, color = if (on || p.red) Color.White else Riggy.Muted, fontSize = 15.sp, fontWeight = if (on) FontWeight.Bold else FontWeight.Medium, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

@Composable
private fun Title(text: String) = Text(text, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)

@Composable
private fun Says(text: String) = Text(text, color = Riggy.Muted, fontSize = 14.sp, lineHeight = 20.sp, modifier = Modifier.padding(top = 2.dp))

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Buttons(content: @Composable () -> Unit) =
    FlowRow(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(9.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { content() }

@Composable
private fun Pick(names: List<Pair<String, String>>, chosen: Int, onChoose: (Int) -> Unit) = Box(Modifier.padding(top = 9.dp)) { Choices(names, chosen, onChoose) }

@Composable
private fun OnOff(key: String, on: Boolean, set: (Boolean) -> Unit) = Pick(listOf("On" to "settings:$key", "Off" to "settings:$key:off"), if (on) 0 else 1) { set(it == 0) }

// ---------- a newer version, and what's new in this one ----------

@Composable
private fun Newer(vm: AppViewModel) {
    val v = vm.newer ?: return
    val c = vm.coming
    Block {
        Title("RiggyIPTV ${v.name} is out")
        Says(
            when (c) {
                Coming.No -> "It takes about a minute. Your playlists, favourites and settings stay as they are."
                is Coming.Part -> "Downloading" + if (c.percent >= 0) ": ${c.percent} %" else "…"
                is Coming.Here -> "It's here, and your TV asks before it installs it."
                is Coming.Wrong -> c.why
            }
        )
        Row(Modifier.padding(top = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(18.dp)) {
            TvButton(
                when (c) { Coming.No -> "Update now"; is Coming.Part -> "Stop"; is Coming.Here -> "Install"; is Coming.Wrong -> "Try again" },
                { vm.update() }, icon = if (c is Coming.Part) Icons.Filled.Close else Icons.Outlined.FileDownload, focusKey = "settings:newer", style = ButtonStyle.Primary
            )
            if (c is Coming.Part) Box(Modifier.width(280.dp).height(5.dp).clip(RoundedCornerShape(3.dp)).background(Color(0x26FFFFFF))) {
                Box(Modifier.fillMaxHeight().fillMaxWidth(c.percent.coerceIn(0, 100) / 100f).clip(RoundedCornerShape(3.dp)).background(Riggy.AccentBright))
            }
        }
    }
    // Android asks this only once.
    if (c is Coming.Here) Block(readable = true) {
        Title("If your TV says no")
        Says("The first time it may say that RiggyIPTV isn't allowed to install apps. Choose Settings there, turn RiggyIPTV on, and press Back. If RiggyIPTV closes then, open it again and the update goes on.")
    }
}

@Composable
private fun News(vm: AppViewModel) = Block {
    Title("New in this version")
    Spacer(Modifier.height(5.dp))
    for (line in NEWS) Row(Modifier.padding(vertical = 2.5.dp)) {
        Text("•", color = Riggy.AccentBright, fontSize = 14.sp, modifier = Modifier.width(16.dp))
        Text(line, color = Riggy.Muted, fontSize = 14.sp, lineHeight = 20.sp)
    }
    Buttons { TvButton("Got it", { vm.settingsPart = null; vm.newsRead(); vm.focus.request("first:SETTINGS") }, focusKey = "settings:news") }
}

// ---------- the playlist ----------

@Composable
private fun Lists(vm: AppViewModel) {
    val p = vm.activePlaylist
    Link(vm, Section.PLAYLISTS, p?.name ?: "Add your first playlist")
    Link(vm, Section.RECENT, "What you've watched")
    Link(vm, Section.VPN, "Status and set-up")
    if (p != null) Block {
        val at = remember(vm.live, vm.updating) { vm.updatedAt() }
        Title("Channels, movies, series and TV guide")
        Says(
            if (p.type == PlaylistType.M3U_FILE) "${p.name} was added from a file. To change what's in it, add the newer file in Playlists."
            else if (vm.updating) "Getting everything from ${p.name}…"
            else (if (at != null) "Last updated ${formatWhen(at, vm.settings.use24h)}. " else "") + "The app also does this by itself a few times a day."
        )
        Buttons { TvButton(if (vm.updating) "Updating…" else "Update content", { vm.updateContent() }, icon = Icons.Filled.Refresh, focusKey = "settings:update") }
    }
}

@Composable
private fun Link(vm: AppViewModel, s: Section, detail: String) {
    TvSurface(onClick = { vm.go(s, focusContent = true) }, focusKey = "settings:link:${s.name}", modifier = Modifier.fillMaxWidth().height(62.dp), shape = RoundedCornerShape(16.dp), scaleOnFocus = 1.01f) { _ ->
        Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(36.dp).background(Color(0xFF1F191A), RoundedCornerShape(11.dp)).border(1.dp, Riggy.Metal, RoundedCornerShape(11.dp)), contentAlignment = Alignment.Center) {
                Icon(sectionIcon(s), null, tint = Riggy.Muted, modifier = Modifier.size(19.dp))
            }
            Spacer(Modifier.width(13.dp))
            Column {
                Text(s.label, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(detail, color = Riggy.Dim, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

@Composable
private fun Seen(vm: AppViewModel) {
    val n = listOf(Section.LIVE, Section.MOVIES, Section.SERIES).sumOf { vm.hiddenIn(it).size }
    val lands = vm.lands
    if (vm.landsThere > 1 || lands != null) Block {
        Title("Countries")
        Says(
            (if (lands == null) "This playlist has channels from ${vm.landsThere} countries. Choose the ones you watch, and your lists, the guide and search are only about those."
            else "You see what's from ${Lands.words(lands)}. Your favourites always stay.") + if (vm.pin != null) " Changing that takes the PIN." else ""
        )
        Buttons { TvButton("Choose countries", { vm.push(Screen.LandsChoice) }, icon = Icons.Outlined.Public, focusKey = "settings:lands") }
    }
    Block {
        Title("Categories")
        Says(
            (if (n == 0) "Hide the countries and categories you don't watch, so that what you do watch is quicker to find."
            else "${counted(n, "category is", "categories are")} hidden. They're still there when you want them back.") + if (vm.pin != null) " Changing that takes the PIN." else ""
        )
        Buttons { TvButton("Choose what you see", { vm.push(Screen.CategoryChoice) }, icon = Icons.Outlined.Visibility, focusKey = "settings:categories") }
    }
    if (vm.pin == null) Block {
        Title("PIN")
        Says("With a PIN, only you can show again what's hidden.")
        Buttons { TvButton("Set a PIN", { vm.push(Screen.NewPin) }, icon = Icons.Outlined.Lock, focusKey = "settings:pin") }
    }
}

// ---------- playing ----------

@Composable
private fun Playing(vm: AppViewModel) {
    Block {
        Title("When the app opens")
        Says("Begin on the home page, or straight away with the channel you watched last.")
        Pick(listOf("Home page" to "settings:start", "Last channel" to "settings:start:last"), if (vm.settings.openLast) 1 else 0) { vm.setOpenLast(it == 1) }
    }
    Block {
        Title("Next episode")
        Says("When an episode ends, the next one begins by itself. You see it coming in the last seconds and can stop it.")
        OnOff("next", vm.settings.autoplayNext, vm::setAutoplayNext)
    }
    if (LocalRemote.current) Block {
        val activity = LocalContext.current as? android.app.Activity
        // The TV may just be changing over: asked again after a while.
        val now by produceState(activity?.let { TvPace.now(it) }, vm.settings.matchPace) { while (true) { delay(1_500); value = activity?.let { TvPace.now(it) } } }
        val choice = remember { activity != null && now?.let { Pace.hasChoice(it, TvPace.all(activity)) } == true }
        Title("Smoother motion")
        Says(
            if (choice) "For football and moving cameras. In full screen the TV changes to the channel's own speed. The screen goes black for a second when that happens, usually only once." +
                now?.let { " The TV is at ${it.hz.roundToInt()} Hz now." }.orEmpty()
            else "This TV has only one speed, so there's nothing to change."
        )
        if (choice) OnOff("pace", vm.settings.matchPace, vm::setMatchPace)
    }
    Block {
        Title("Live stream format")
        Says("For Xtream Codes playlists. Automatic uses MPEG-TS when your provider allows it. If live channels don't play, try HLS.")
        Pick(LiveFormat.entries.map { it.label to "settings:fmt:${it.name}" }, vm.settings.liveFormat.ordinal) { vm.setLiveFormat(LiveFormat.entries[it]) }
    }
}

// ---------- sound and subtitles ----------

@Composable
private fun Sound(vm: AppViewModel) {
    Block {
        Title("Even volume")
        Says("Loud and quiet channels are played equally loud. Dolby sound is then turned into ordinary sound for your TV.")
        OnOff("even", vm.settings.evenSound, vm::setEvenSound)
    }
    Block {
        Title("Dolby sound")
        Says("Automatic sends it to your TV or receiver as it is. If some channels or films have a picture but no sound, choose Always decode.")
        Pick(listOf("Automatic" to "settings:sound", "Always decode" to "settings:sound:plain"), if (vm.settings.plainSound) 1 else 0) { vm.setPlainSound(it == 1) }
    }
    val spoken = vm.settings.soundIn
    if (spoken.isEmpty()) Block(readable = true) {
        Title("Language")
        Says("When a film or channel has several, choose one with Sound in the player. The next one then begins in it too.")
    } else Block {
        val language = remember(spoken) { languageName(spoken) }
        Title("Language: $language")
        Says("You chose $language in the player. Whatever has several languages begins in $language now.")
        Buttons { TvButton("Begin as it's sent", { vm.forgetSound(); vm.focus.request(if (vm.settings.plainSound) "settings:sound:plain" else "settings:sound") }, focusKey = "settings:language") }
    }
}

@Composable
private fun Words(vm: AppViewModel) = Block {
    Title("Subtitles")
    Says("They're off until you turn them on in the player. For that film, series or channel they then stay on.")
    Sample(vm.settings.words, vm.settings.wordsBoxed)
    Pick(WordSize.entries.map { it.label to "settings:words:$it" }, vm.settings.words.ordinal) { vm.setWords(WordSize.entries[it]) }
    Pick(listOf("Black outline" to "settings:words:outline", "Dark box" to "settings:words:box"), if (vm.settings.wordsBoxed) 1 else 0) { vm.setWordsBoxed(it == 1) }
}

/** A line of subtitles as large as it is over a film. */
@Composable
private fun Sample(size: WordSize, boxed: Boolean) {
    val shape = RoundedCornerShape(12.dp)
    Box(Modifier.padding(top = 12.dp, bottom = 3.dp).fillMaxWidth().height(124.dp).clip(shape).border(1.dp, Riggy.CardStroke, shape), contentAlignment = Alignment.Center) {
        androidx.compose.foundation.Image(painterResource(R.drawable.sky_1), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        val text = "Is anybody there?"
        // As large as it is on this screen: a share of its height.
        val high = LocalConfiguration.current.screenHeightDp * SubtitleView.DEFAULT_TEXT_SIZE_FRACTION * size.times
        val style = TextStyle(fontSize = with(LocalDensity.current) { high.dp.toSp() }, fontWeight = FontWeight.Medium)
        if (boxed) Text(text, color = Color.White, style = style, maxLines = 1, modifier = Modifier.background(Color(0xB8000000)).padding(horizontal = 6.dp))
        else {
            Text(text, color = Color.Black, style = style.copy(drawStyle = Stroke(with(LocalDensity.current) { 3.dp.toPx() }, join = StrokeJoin.Round)), maxLines = 1)
            Text(text, color = Color.White, style = style, maxLines = 1)
        }
    }
}

// ---------- the guide's times and the clock ----------

/** "1 h 30 min later" */
private fun spoken(minutes: Int): String {
    val m = kotlin.math.abs(minutes)
    return listOfNotNull(if (m >= 60) "${m / 60} h" else null, if (m % 60 != 0) "${m % 60} min" else null).joinToString(" ") + if (minutes > 0) " later" else " earlier"
}

@Composable
private fun Times(vm: AppViewModel) {
    val moved = vm.activePlaylist?.guideShift ?: 0
    if (vm.epg is Load.Ready || moved != 0) Block {
        val example = remember(vm.epg, vm.epgMap) { vm.guideExample() }
        Title("TV guide times")
        Says(
            "If programmes are shown too early or too late, move the whole guide. " +
                (if (moved == 0) "It's as your provider sends it." else "It's moved ${spoken(moved)}.") +
                (example?.let { (c, p) -> " On ${Tidy.channel(c.name).title} now: ${p.title}, ${formatClock(p.start, vm.settings.use24h)} – ${formatClock(p.stop, vm.settings.use24h)}." }.orEmpty())
        )
        Buttons {
            TvButton("30 min earlier", { vm.moveGuide(moved - 30) }, focusKey = "settings:guide:earlier")
            TvButton("30 min later", { vm.moveGuide(moved + 30) }, focusKey = "settings:guide:later")
            if (moved != 0) TvButton("As the provider sends it", { vm.moveGuide(0); vm.focus.request("settings:guide:later") }, focusKey = "settings:guide:zero")
        }
    }
    Block {
        Title("Clock")
        Pick(listOf("24-hour" to "settings:24h", "12-hour" to "settings:12h"), if (vm.settings.use24h) 0 else 1) { vm.setUse24h(it == 0) }
    }
}

// ---------- how it looks ----------

@Composable
private fun Look(vm: AppViewModel) {
    Block {
        Title("Layout")
        Says("Classic box has the sections along the bottom with their lists above, numbered channels beside the picture, and channel numbers. Modern has the menu down the side.")
        Pick(AppLayout.entries.map { it.label to "settings:layout:${it.name}" }, vm.settings.layout.ordinal) { vm.setLayout(AppLayout.entries[it]) }
    }
    Block {
        Title("Weather")
        Says("Shown on the Classic box's home. The forecast is from the Norwegian Meteorological Institute (MET Norway) and the towns are from GeoNames, both under CC BY 4.0.")
        OnOff("weather", vm.settings.weather, vm::setWeather)
        if (vm.settings.weather) Buttons { TvButton(vm.town?.let { "Town: ${it.name}" } ?: "Choose your town", { vm.push(Screen.TownChoice) }, focusKey = "settings:town") }
    }
}

// ---------- the phone, what's kept, and the rest ----------

@Composable
private fun Phone(vm: AppViewModel) {
    var sure by remember { mutableStateOf(false) }
    LaunchedEffect(sure) { if (sure) { delay(6_000); sure = false } }
    Block {
        Title("This TV's code: ${vm.pairing?.deviceCode ?: "unavailable"}")
        Says("In Playlists, choose Add from phone and scan the code there: you type on the phone, and the playlist appears here. If you shared the code or its link with someone you no longer trust, make a new one. The old one then stops working.")
        Buttons { TvButton(if (sure) "Press again to make a new code" else "Make a new code", { if (sure) { sure = false; vm.resetPhoneLink() } else sure = true }, focusKey = "settings:newlink") }
    }
}

@Composable
private fun Data(vm: AppViewModel) {
    var sure by remember { mutableStateOf(false) }
    LaunchedEffect(sure) { if (sure) { delay(6_000); sure = false } }
    Block {
        Title("Your data")
        Says("Playlists, logins, favourites and watch history are stored only on this device, encrypted with a key held in the Android Keystore. They're excluded from cloud backups.")
        Buttons {
            TvButton("Clear recently watched", { vm.clearHistory() }, focusKey = "settings:clearHistory")
            TvButton("Clear favourites", { vm.clearFavourites() }, focusKey = "settings:clearFav")
            TvButton(
                if (sure) "Press again to remove everything" else "Remove all data",
                { if (sure) { sure = false; vm.settingsPart = null; vm.eraseEverything() } else sure = true },
                icon = Icons.Filled.Delete, focusKey = "settings:erase", style = ButtonStyle.Danger
            )
        }
    }
    Block(readable = true) {
        Title("Privacy")
        Says(
            "RiggyIPTV has no accounts, no ads and no analytics. It connects to the playlist, TV guide, artwork and stream addresses from your playlists, " +
                "and to the ntfy.sh relay to collect playlists sent from a phone. Those are encrypted on the phone so only this TV can read them. " +
                "For the weather it asks our own server, or the Norwegian Meteorological Institute itself, giving only the rough position of the town that's set. If you installed it from a file, it looks on GitHub once a day whether there's a newer one, and gets it when you choose Update now. Passwords are never written to logs."
        )
    }
}

@Composable
private fun About() {
    Block(readable = true) {
        Title("RiggyIPTV ${BuildConfig.VERSION_NAME} (build ${BuildConfig.VERSION_CODE})")
        Says("A free player for IPTV playlists you're authorised to use. RiggyIPTV doesn't provide, sell or host any channels or content.")
        Text("Lettering: Archivo (SIL Open Font License). Flags: circle-flags (MIT). Sound: FFmpeg (LGPL 2.1). Weather: MET Norway. Towns: GeoNames.", color = Riggy.Dim, fontSize = 13.sp, lineHeight = 18.sp, modifier = Modifier.padding(top = 6.dp))
    }
    Trouble.last?.let {
        Block(readable = true) {
            Title("The last time the app stopped by itself")
            Says("For whoever looks into it. This is only kept on this TV.")
            Text(it, color = Riggy.Dim, fontSize = 12.sp, lineHeight = 16.sp, modifier = Modifier.padding(top = 6.dp))
        }
    }
}
