package com.riggyiptv.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.VerifiedUser
import androidx.compose.material.icons.outlined.OpenInNew
import androidx.compose.material.icons.outlined.Settings
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.data.VpnApps
import com.riggyiptv.app.data.VpnStatus
import kotlinx.coroutines.delay

/** A few lines that belong together. [readable]: with nothing to press in it, it can be gone to, to be read. */
@Composable
internal fun Block(modifier: Modifier = Modifier, readable: Boolean = false, content: @Composable () -> Unit) {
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

        Block {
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
                Block(Modifier.weight(1f)) {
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
            Block(readable = true) {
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
            Block(Modifier.weight(1f), readable = true) {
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
            Block(Modifier.weight(1f), readable = true) {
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
        Block(readable = true) {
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
