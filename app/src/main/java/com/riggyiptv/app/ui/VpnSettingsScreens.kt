package com.riggyiptv.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.VerifiedUser
import androidx.compose.material.icons.outlined.FileDownload
import androidx.compose.material.icons.outlined.Lock
import androidx.compose.material.icons.outlined.OpenInNew
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material.icons.outlined.Visibility
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.BuildConfig
import com.riggyiptv.app.core.LiveFormat
import com.riggyiptv.app.core.Pace
import com.riggyiptv.app.core.Tidy
import com.riggyiptv.app.data.VpnApps
import com.riggyiptv.app.data.VpnStatus
import com.riggyiptv.app.player.TvPace
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

@Composable
private fun Panel(modifier: Modifier = Modifier, readable: Boolean = false, content: @Composable () -> Unit) {
    if (readable) {
        // Text-only panel that the remote can move onto, so the screen scrolls far enough to read it.
        TvSurface(
            onClick = {}, modifier = modifier.fillMaxWidth(), shape = RoundedCornerShape(14.dp),
            color = Riggy.Panel, focusedColor = Riggy.Panel2, scaleOnFocus = 1f
        ) { _ -> Column(Modifier.padding(16.dp)) { content() } }
        return
    }
    Column(
        modifier
            .fillMaxWidth()
            .background(Riggy.Panel, RoundedCornerShape(14.dp))
            .border(1.dp, Riggy.CardStroke, RoundedCornerShape(14.dp))
            .padding(16.dp)
    ) { content() }
}

@Composable
private fun Steps(title: String, steps: List<String>) {
    Text(title, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
    Spacer(Modifier.height(6.dp))
    steps.forEachIndexed { i, s ->
        Row(Modifier.padding(vertical = 2.dp)) {
            Text("${i + 1}.", color = Riggy.AccentBright, fontSize = 14.sp, fontWeight = FontWeight.Bold, modifier = Modifier.width(22.dp))
            Text(s, color = Riggy.Muted, fontSize = 14.sp)
        }
    }
}

@Composable
fun VpnScreen(vm: AppViewModel) {
    val context = LocalContext.current
    // Re-check while this screen is open, so connecting in a VPN app and coming back updates the status.
    var tick by remember { mutableIntStateOf(0) }
    LaunchedEffect(Unit) {
        while (true) {
            vm.vpn.refresh()
            delay(5_000)
            tick++
        }
    }
    val status = vm.vpn.status
    val (headline, body, color) = when (status) {
        VpnStatus.ROUTED -> Triple(
            "A VPN is active for RiggyIPTV",
            "Android reports that this app's connection goes through a VPN. RiggyIPTV can't see which server or country your VPN uses; check that in your VPN app.",
            Riggy.Green
        )
        VpnStatus.RUNNING_NOT_ROUTED -> Triple(
            "A VPN is running, but not for RiggyIPTV",
            "Your VPN app appears to exclude RiggyIPTV (split tunnelling or an app filter). Include RiggyIPTV in the VPN app's settings, or turn split tunnelling off.",
            Riggy.Amber
        )
        VpnStatus.NONE -> Triple(
            "No VPN detected",
            "RiggyIPTV doesn't include, sell or control a VPN. If you want one, connect with a VPN service you already use, through its own app.",
            Riggy.Muted
        )
        VpnStatus.UNKNOWN -> Triple("VPN status unavailable", "This device didn't report whether a VPN is active.", Riggy.Muted)
    }
    var storeHelpFor by remember { mutableStateOf<String?>(null) }
    val apps = remember(tick) {
        VpnApps.known.map { it to VpnApps.isInstalled(context, it.packageName) }
            .filter { (app, installed) -> app.featured || installed }
            .sortedByDescending { (_, installed) -> installed }
    }

    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(end = 12.dp, bottom = 40.dp)) {
        ScreenTitle("VPN", Section.VPN)
        Text("Use your own VPN subscription with RiggyIPTV.", color = Riggy.Muted, fontSize = 14.sp)
        Spacer(Modifier.height(12.dp))

        Panel {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(if (status == VpnStatus.ROUTED) Icons.Filled.VerifiedUser else Icons.Outlined.Shield, null, tint = color, modifier = Modifier.size(40.dp))
                Spacer(Modifier.width(14.dp))
                Column(Modifier.weight(1f)) {
                    Text(headline, color = color, fontSize = 18.sp, fontWeight = FontWeight.Bold)
                    Text(body, color = Riggy.Muted, fontSize = 14.sp)
                }
                Spacer(Modifier.width(12.dp))
                TvButton("Check again", { vm.vpn.refresh(); vm.show("VPN status checked") }, icon = Icons.Filled.Refresh, focusKey = "first:VPN")
            }
        }

        Spacer(Modifier.height(14.dp))
        SectionTitle("VPN apps for Fire TV and Android TV", trailing = "all in the Amazon Appstore and Google Play")
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), modifier = Modifier.fillMaxWidth()) {
            for ((app, installed) in apps.take(4)) {
                Panel(Modifier.weight(1f)) {
                    Text(app.name, color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold, maxLines = 1)
                    Text(app.tag, color = Riggy.AccentBright, fontSize = 13.sp, lineHeight = 17.sp, minLines = 2, maxLines = 2)
                    Text(if (installed) "Installed" else "Not installed", color = if (installed) Riggy.Green else Riggy.Dim, fontSize = 13.sp)
                    Spacer(Modifier.height(10.dp))
                    if (installed) {
                        TvButton("Open ${app.name}", {
                            if (!VpnApps.launch(context, app.packageName)) vm.show("${app.name} couldn't be opened on this device.", error = true)
                        }, icon = Icons.Outlined.OpenInNew, focusKey = "vpn:open:${app.packageName}", style = ButtonStyle.Primary)
                    } else {
                        TvButton("Get ${app.name}", {
                            storeHelpFor = app.name
                            if (!VpnApps.openStore(context, app.packageName, app.name)) {
                                vm.show("Couldn't open the app store. Search for ${app.name} in the Appstore yourself.", error = true)
                            }
                        }, focusKey = "vpn:get:${app.packageName}")
                    }
                }
            }
        }
        if (apps.size > 4) {
            Spacer(Modifier.height(8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                for ((app, _) in apps.drop(4)) {
                    TvButton("Open ${app.name}", { VpnApps.launch(context, app.packageName) }, focusKey = "vpn:open:${app.packageName}")
                }
            }
        }
        storeHelpFor?.let { name ->
            Spacer(Modifier.height(10.dp))
            Panel(readable = true) {
                Text("If the Appstore says it can't load $name", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                Spacer(Modifier.height(6.dp))
                Steps(
                    "Find it yourself in a few seconds:",
                    listOf(
                        "Press the Home button on your remote.",
                        "Go to Find, then Search (the magnifying glass).",
                        "Type \"$name\" and choose it from the results.",
                        "Select Get or Download, then come back to RiggyIPTV."
                    )
                )
            }
        }
        Spacer(Modifier.height(10.dp))
        TvButton("Open Android VPN settings", {
            if (!VpnApps.openVpnSettings(context)) vm.show("This device doesn't have a VPN settings page.", error = true)
        }, icon = Icons.Outlined.Settings, focusKey = "vpn:settings")
        Text("Some TV devices don't have a VPN settings page; the button then opens the main settings.", color = Riggy.Dim, fontSize = 13.sp, modifier = Modifier.padding(top = 4.dp))

        Spacer(Modifier.height(16.dp))
        SectionTitle("How to set up a VPN on Fire TV")
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Panel(Modifier.weight(1f), readable = true) {
                Steps(
                    "Using a VPN app (easiest)",
                    listOf(
                        "Choose a VPN above. On your phone, sign up on the VPN's website (Proton VPN also has a free plan).",
                        "Select Get on that VPN here. The Appstore opens; select Get or Download there.",
                        "Open the VPN app on the TV, sign in, and connect to a server.",
                        "Accept Android's \"Connection request\" prompt the first time.",
                        "Come back here. The status above should say a VPN is active for RiggyIPTV."
                    )
                )
            }
            Panel(Modifier.weight(1f), readable = true) {
                Steps(
                    "If the status says the VPN isn't used by RiggyIPTV",
                    listOf(
                        "Open the VPN app's settings and look for Split tunnelling, Bypasser or App filter.",
                        "Make sure RiggyIPTV is not excluded, or turn that feature off.",
                        "Reconnect the VPN, then come back here and select Check again.",
                        "Advanced users: WireGuard and OpenVPN Connect aren't in the Amazon Appstore; install them from their official websites with the Downloader app."
                    )
                )
            }
        }
        Spacer(Modifier.height(12.dp))
        Panel(readable = true) {
            Text("Good to know", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(6.dp))
            listOf(
                "If your VPN provider has its own Fire TV or Android TV app, that's usually the easiest option: sign in and connect.",
                "Importing files can be difficult on some TV devices because they lack a file picker. A provider's own app avoids this.",
                "Connect the VPN before starting RiggyIPTV playback. Switching VPN servers during playback can interrupt the stream.",
                "RiggyIPTV only reports what Android tells it. It never creates a VPN connection, and it can't confirm your VPN's location."
            ).forEach { Text("•  $it", color = Riggy.Muted, fontSize = 14.sp, modifier = Modifier.padding(vertical = 2.dp).widthIn(max = 760.dp)) }
        }
    }
}

@Composable
private fun SettingsLink(vm: AppViewModel, s: Section, detail: String, modifier: Modifier, key: String) {
    TvSurface(onClick = { vm.go(s, focusContent = true) }, focusKey = key, modifier = modifier.height(70.dp), shape = RoundedCornerShape(16.dp), scaleOnFocus = 1.03f) { _ ->
        Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(38.dp).background(Color(0xFF1F191A), RoundedCornerShape(11.dp)).border(1.dp, Riggy.Metal, RoundedCornerShape(11.dp)), contentAlignment = Alignment.Center) {
                Icon(sectionIcon(s), null, tint = Riggy.Muted, modifier = Modifier.size(20.dp))
            }
            Spacer(Modifier.width(12.dp))
            Column {
                Text(s.label, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(detail, color = Riggy.Dim, fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
    }
}

/** What there is to tell after an update; goes with [AppViewModel.NEWS]. */
private val NEWS = listOf(
    "Even volume: loud and quiet channels at the same loudness. It's below, under Sound.",
    "The app can open straight away with the channel you watched last.",
    "The next episode shows itself in the last seconds of this one, also after Continue watching.",
    "Trailers on the pages of films and series, when your provider has them.",
    "Is the TV guide an hour early or late? Now you can move it.",
    "In the player: Lip sync for words that don't fit the lips, Speed for films, and Details of the stream."
)

/** "1 h 30 min later" */
internal fun spoken(minutes: Int): String {
    val m = kotlin.math.abs(minutes)
    return listOfNotNull(if (m >= 60) "${m / 60} h" else null, if (m % 60 != 0) "${m % 60} min" else null).joinToString(" ") + if (minutes > 0) " later" else " earlier"
}

@Composable
fun SettingsScreen(vm: AppViewModel) {
    var confirmErase by remember { mutableStateOf(false) }
    var confirmNewLink by remember { mutableStateOf(false) }
    LaunchedEffect(confirmErase) { if (confirmErase) { delay(6_000); confirmErase = false } }
    LaunchedEffect(confirmNewLink) { if (confirmNewLink) { delay(6_000); confirmNewLink = false } }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(end = 12.dp, bottom = 40.dp)) {
        ScreenTitle("Settings", Section.SETTINGS)
        Spacer(Modifier.height(12.dp))

        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            SettingsLink(vm, Section.PLAYLISTS, vm.activePlaylist?.name ?: "Add your first playlist", Modifier.weight(1f), "first:SETTINGS")
            SettingsLink(vm, Section.RECENT, "What you've watched", Modifier.weight(1f), "settings:link:RECENT")
            SettingsLink(vm, Section.VPN, "Status and set-up", Modifier.weight(1f), "settings:link:VPN")
        }
        Spacer(Modifier.height(12.dp))

        vm.newer?.let { v ->
            Panel {
                val c = vm.coming
                Text("RiggyIPTV ${v.name} is out", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                Text(
                    when (c) {
                        AppViewModel.Coming.No -> "It takes about a minute. Your playlists, favourites and settings stay as they are."
                        is AppViewModel.Coming.Part -> "Downloading" + if (c.percent >= 0) ": ${c.percent} %" else "…"
                        is AppViewModel.Coming.Here -> "It's here, and your TV asks before it installs it. If it says that RiggyIPTV may not install apps, choose Settings there, turn RiggyIPTV on, and press Back."
                        is AppViewModel.Coming.Wrong -> c.why
                    },
                    color = Riggy.Muted, fontSize = 14.sp, lineHeight = 20.sp
                )
                Spacer(Modifier.height(10.dp))
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                    TvButton(
                        when (c) { AppViewModel.Coming.No -> "Update now"; is AppViewModel.Coming.Part -> "Stop"; is AppViewModel.Coming.Here -> "Install"; is AppViewModel.Coming.Wrong -> "Try again" },
                        { vm.update() }, icon = if (c is AppViewModel.Coming.Part) Icons.Filled.Close else Icons.Outlined.FileDownload, focusKey = "settings:newer", style = ButtonStyle.Primary
                    )
                    if (c is AppViewModel.Coming.Part) Box(Modifier.width(320.dp).height(5.dp).clip(RoundedCornerShape(3.dp)).background(Color(0x26FFFFFF))) {
                        Box(Modifier.fillMaxHeight().fillMaxWidth(c.percent.coerceIn(0, 100) / 100f).clip(RoundedCornerShape(3.dp)).background(Riggy.AccentBright))
                    }
                }
            }
            Spacer(Modifier.height(12.dp))
        }

        if (vm.hasNews) {
            Panel {
                Text("New in this version", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                Spacer(Modifier.height(4.dp))
                for (line in NEWS) Row(Modifier.padding(vertical = 2.dp)) {
                    Text("•", color = Riggy.AccentBright, fontSize = 14.sp, modifier = Modifier.width(16.dp))
                    Text(line, color = Riggy.Muted, fontSize = 14.sp, lineHeight = 20.sp)
                }
                Spacer(Modifier.height(10.dp))
                TvButton("Got it", { vm.newsRead(); vm.focus.request("first:SETTINGS") }, focusKey = "settings:news")
            }
            Spacer(Modifier.height(12.dp))
        }

        vm.activePlaylist?.let { p ->
            Panel {
                Text("Channels, movies, series and TV guide", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                val at = remember(vm.live, vm.updating) { vm.updatedAt() }
                Text(
                    if (p.type == com.riggyiptv.app.core.PlaylistType.M3U_FILE) "${p.name} was added from a file. To change what's in it, add the newer file in Playlists."
                    else if (vm.updating) "Getting everything from ${p.name}…"
                    else (if (at != null) "Last updated ${formatWhen(at, vm.settings.use24h)}. " else "") + "The app also does this by itself a few times a day.",
                    color = Riggy.Muted, fontSize = 14.sp
                )
                Spacer(Modifier.height(10.dp))
                TvButton(if (vm.updating) "Updating…" else "Update content", { vm.updateContent() }, icon = Icons.Filled.Refresh, focusKey = "settings:update")
            }
            Spacer(Modifier.height(12.dp))
        }

        if (vm.activePlaylist != null) {
            Panel {
                val n = listOf(Section.LIVE, Section.MOVIES, Section.SERIES).sumOf { vm.hiddenIn(it).size }
                Text("Categories", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                Text(
                    (if (n == 0) "Hide the countries and categories you don't watch, so that what you do watch is quicker to find."
                    else "${counted(n, "category is", "categories are")} hidden. They're still there when you want them back.") + if (vm.pin != null) " Changing that takes the PIN." else "",
                    color = Riggy.Muted, fontSize = 14.sp
                )
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    TvButton("Choose what you see", { vm.push(Screen.CategoryChoice) }, icon = Icons.Outlined.Visibility, focusKey = "settings:categories")
                    if (vm.pin == null) TvButton("Set a PIN", { vm.push(Screen.NewPin) }, icon = Icons.Outlined.Lock, focusKey = "settings:pin")
                }
            }
            Spacer(Modifier.height(12.dp))
        }

        Panel {
            Text("Live stream format", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Text(
                "For Xtream Codes playlists. Automatic uses MPEG-TS when your provider allows it. If live channels don't play, try HLS.",
                color = Riggy.Muted, fontSize = 14.sp
            )
            Spacer(Modifier.height(10.dp))
            Choices(LiveFormat.entries.map { it.label to "settings:fmt:${it.name}" }, vm.settings.liveFormat.ordinal, { vm.setLiveFormat(LiveFormat.entries[it]) })
        }
        Spacer(Modifier.height(12.dp))
        Panel {
            Text("Sound", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Text(
                "Automatic sends Dolby sound to your TV or receiver as it is. If some channels or films have a picture but no sound, choose Always decode.",
                color = Riggy.Muted, fontSize = 14.sp
            )
            Spacer(Modifier.height(10.dp))
            Choices(listOf("Automatic" to "settings:sound", "Always decode" to "settings:sound:plain"), if (vm.settings.plainSound) 1 else 0, { vm.setPlainSound(it == 1) })
            Spacer(Modifier.height(14.dp))
            Text("Even volume", color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text("Loud and quiet channels are played equally loud. Dolby sound is then turned into ordinary sound for your TV.", color = Riggy.Muted, fontSize = 14.sp)
            Spacer(Modifier.height(8.dp))
            Choices(listOf("On" to "settings:even", "Off" to "settings:even:off"), if (vm.settings.evenSound) 0 else 1, { vm.setEvenSound(it == 0) })
        }
        Spacer(Modifier.height(12.dp))
        Panel {
            Text("When the app opens", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Text("Begin on the home page, or straight away with the channel you watched last.", color = Riggy.Muted, fontSize = 14.sp)
            Spacer(Modifier.height(8.dp))
            Choices(listOf("Home page" to "settings:start", "Last channel" to "settings:start:last"), if (vm.settings.openLast) 1 else 0, { vm.setOpenLast(it == 1) })
        }
        Spacer(Modifier.height(12.dp))
        Panel {
            Text("Next episode", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Text("When an episode ends, the next one begins by itself. You see it coming in the last seconds and can stop it.", color = Riggy.Muted, fontSize = 14.sp)
            Spacer(Modifier.height(8.dp))
            Choices(listOf("On" to "settings:next", "Off" to "settings:next:off"), if (vm.settings.autoplayNext) 0 else 1, { vm.setAutoplayNext(it == 0) })
        }
        Spacer(Modifier.height(12.dp))
        if (vm.epg is Load.Ready || (vm.activePlaylist?.guideShift ?: 0) != 0) {
            Panel {
                val moved = vm.activePlaylist?.guideShift ?: 0
                val example = remember(vm.epg, vm.epgMap) { vm.guideExample() }
                Text("TV guide times", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                Text(
                    "If programmes are shown too early or too late, move the whole guide. " +
                        (if (moved == 0) "It's as your provider sends it." else "It's moved ${spoken(moved)}.") +
                        (example?.let { (c, p) -> " On ${Tidy.channel(c.name).title} now: ${p.title}, ${formatClock(p.start, vm.settings.use24h)} – ${formatClock(p.stop, vm.settings.use24h)}." }.orEmpty()),
                    color = Riggy.Muted, fontSize = 14.sp
                )
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    TvButton("30 min earlier", { vm.moveGuide(moved - 30) }, focusKey = "settings:guide:earlier")
                    TvButton("30 min later", { vm.moveGuide(moved + 30) }, focusKey = "settings:guide:later")
                    if (moved != 0) TvButton("As the provider sends it", { vm.moveGuide(0); vm.focus.request("settings:guide:later") }, focusKey = "settings:guide:zero")
                }
            }
            Spacer(Modifier.height(12.dp))
        }
        if (LocalRemote.current) {
            Panel {
                val activity = LocalContext.current as? android.app.Activity
                // The TV may just be changing over: asked again after a while.
                val now by produceState(activity?.let { TvPace.now(it) }, vm.settings.matchPace) { while (true) { delay(1_500); value = activity?.let { TvPace.now(it) } } }
                val choice = remember { activity != null && now?.let { Pace.hasChoice(it, TvPace.all(activity)) } == true }
                Text("Smoother motion", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                Text(
                    if (choice) "For football and moving cameras. In full screen the TV changes to the channel's own speed. The screen goes black for a second when that happens, usually only once."
                    else "This TV has only one speed, so there's nothing to change.",
                    color = Riggy.Muted, fontSize = 14.sp
                )
                if (choice) {
                    Spacer(Modifier.height(8.dp))
                    Choices(listOf("On" to "settings:pace", "Off" to "settings:pace:off"), if (vm.settings.matchPace) 0 else 1, { vm.setMatchPace(it == 0) }) {
                        now?.let { Text("The TV is at ${it.hz.roundToInt()} Hz now.", color = Riggy.Dim, fontSize = 13.sp, modifier = Modifier.padding(start = 8.dp)) }
                    }
                }
            }
            Spacer(Modifier.height(12.dp))
        }
        Panel {
            Text("Layout", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Text("Classic box has the sections along the bottom with their lists above, numbered channels beside the picture, and channel numbers. Modern has the menu down the side.", color = Riggy.Muted, fontSize = 14.sp)
            Spacer(Modifier.height(8.dp))
            Choices(com.riggyiptv.app.core.AppLayout.entries.map { it.label to "settings:layout:${it.name}" }, vm.settings.layout.ordinal, { vm.setLayout(com.riggyiptv.app.core.AppLayout.entries[it]) })
        }
        Spacer(Modifier.height(12.dp))
        Panel {
            Text("Weather", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Text("Shown on the Classic box's home. The forecast is from the Norwegian Meteorological Institute (MET Norway) and the towns are from GeoNames, both under CC BY 4.0.", color = Riggy.Muted, fontSize = 14.sp)
            Spacer(Modifier.height(8.dp))
            Choices(listOf("On" to "settings:weather", "Off" to "settings:weather:off"), if (vm.settings.weather) 0 else 1, { vm.setWeather(it == 0) }) {
                TvButton(vm.town?.let { "Town: ${it.name}" } ?: "Choose your town", { vm.push(Screen.TownChoice) }, focusKey = "settings:town")
            }
        }
        Spacer(Modifier.height(12.dp))
        Panel {
            Text("Clock", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(8.dp))
            Choices(listOf("24-hour" to "settings:24h", "12-hour" to "settings:12h"), if (vm.settings.use24h) 0 else 1, { vm.setUse24h(it == 0) })
        }
        Spacer(Modifier.height(12.dp))
        Panel {
            Text("Your data", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Text(
                "Playlists, logins, favourites and watch history are stored only on this device, encrypted with a key held in the Android Keystore. They're excluded from cloud backups.",
                color = Riggy.Muted, fontSize = 14.sp
            )
            Spacer(Modifier.height(10.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                TvButton("Clear recently watched", { vm.clearHistory() }, focusKey = "settings:clearHistory")
                TvButton("Clear favourites", { vm.clearFavourites() }, focusKey = "settings:clearFav")
                TvButton(
                    if (confirmErase) "Press again to remove everything" else "Remove all data",
                    { if (confirmErase) { confirmErase = false; vm.eraseEverything() } else { confirmErase = true } },
                    icon = Icons.Filled.Delete, focusKey = "settings:erase", style = ButtonStyle.Danger
                )
            }
        }
        Spacer(Modifier.height(12.dp))
        Panel {
            Text("Add from phone", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Text(
                "This TV's code is ${vm.pairing?.deviceCode ?: "unavailable"}. If you shared its QR code or link with someone you no longer trust, make a new one; the old one stops working.",
                color = Riggy.Muted, fontSize = 14.sp
            )
            Spacer(Modifier.height(10.dp))
            TvButton(
                if (confirmNewLink) "Press again to make a new link" else "Make a new phone link",
                { if (confirmNewLink) { confirmNewLink = false; vm.resetPhoneLink() } else { confirmNewLink = true } },
                focusKey = "settings:newlink"
            )
        }
        Spacer(Modifier.height(12.dp))
        Panel(readable = true) {
            Text("Privacy", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(4.dp))
            Text(
                "RiggyIPTV has no accounts, no ads and no analytics. It connects to the playlist, TV guide, artwork and stream addresses from your playlists, " +
                    "and to the ntfy.sh relay to collect playlists sent from a phone. Those are encrypted on the phone so only this TV can read them. " +
                    "For the weather it asks our own server, or the Norwegian Meteorological Institute itself, giving only the rough position of the town that's set. If you installed it from a file, it looks once a day whether there's a newer one. Passwords are never written to logs.",
                color = Riggy.Muted, fontSize = 14.sp
            )
        }
        Spacer(Modifier.height(12.dp))
        Panel(readable = true) {
            Text("About", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
            Spacer(Modifier.height(4.dp))
            Text("RiggyIPTV ${BuildConfig.VERSION_NAME} (build ${BuildConfig.VERSION_CODE})", color = Riggy.Muted, fontSize = 14.sp)
            Text(
                "A free player for IPTV playlists you're authorised to use. RiggyIPTV doesn't provide, sell or host any channels or content.",
                color = Riggy.Muted, fontSize = 14.sp
            )
            Text("Lettering: Archivo (SIL Open Font License). Flags: circle-flags (MIT). Sound: FFmpeg (LGPL 2.1). Weather: MET Norway. Towns: GeoNames.", color = Riggy.Dim, fontSize = 13.sp, modifier = Modifier.padding(top = 6.dp))
        }
        val trouble = com.riggyiptv.app.data.Trouble.last
        if (trouble != null) {
            Spacer(Modifier.height(12.dp))
            Panel(readable = true) {
                Text("The last time the app stopped by itself", color = Color.White, fontSize = 16.sp, fontWeight = FontWeight.Bold)
                Text("For whoever looks into it. This is only kept on this TV.", color = Riggy.Muted, fontSize = 14.sp)
                Spacer(Modifier.height(6.dp))
                Text(trouble, color = Riggy.Dim, fontSize = 12.sp, lineHeight = 16.sp)
            }
        }
    }
}
