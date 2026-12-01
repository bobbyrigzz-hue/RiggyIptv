package com.riggyiptv.app.data

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/**
 * What Android reports about VPNs. RiggyIPTV never runs a VPN itself and can't see which server or
 * country a VPN app uses, so it only reports what the system exposes.
 */
enum class VpnStatus {
    /** This app's default network is a VPN, so its traffic goes through the VPN. */
    ROUTED,
    /** A VPN is running, but this app is excluded from it (split tunnelling). */
    RUNNING_NOT_ROUTED,
    NONE,
    UNKNOWN
}

class VpnMonitor(context: Context) {
    private val cm = context.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    var status by mutableStateOf(VpnStatus.UNKNOWN)
        private set

    private val callback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) = refreshFromCallback()
        override fun onLost(network: Network) = refreshFromCallback()
        override fun onCapabilitiesChanged(network: Network, networkCapabilities: NetworkCapabilities) = refreshFromCallback()
    }
    private var registered = false
    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

    private fun refreshFromCallback() {
        mainHandler.post { refresh() }
    }

    fun start() {
        refresh()
        if (registered || cm == null) return
        try {
            // VPN networks are only reported when NOT_VPN is removed from the request.
            val request = NetworkRequest.Builder()
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                .build()
            cm.registerNetworkCallback(request, callback)
            registered = true
        } catch (_: Exception) {
        }
    }

    fun stop() {
        if (registered) runCatching { cm?.unregisterNetworkCallback(callback) }
        registered = false
    }

    @Suppress("DEPRECATION")
    fun refresh() {
        val manager = cm ?: run { status = VpnStatus.UNKNOWN; return }
        status = try {
            val active = manager.activeNetwork
            val activeIsVpn = active != null && manager.getNetworkCapabilities(active)?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
            val anyVpn = manager.allNetworks.any { manager.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true }
            when {
                activeIsVpn -> VpnStatus.ROUTED
                anyVpn -> VpnStatus.RUNNING_NOT_ROUTED
                else -> VpnStatus.NONE
            }
        } catch (_: Exception) {
            VpnStatus.UNKNOWN
        }
    }
}

/** A VPN with an official app in the Amazon Appstore (Fire TV) and Google Play (Android TV). */
data class VpnApp(val name: String, val packageName: String, val tag: String, val featured: Boolean)

object VpnApps {
    /**
     * VPNs with native Fire TV apps, budget options first. RiggyIPTV has no affiliation with any of
     * them; prices aren't shown in the app because they change often.
     */
    val known = listOf(
        VpnApp("Surfshark", "com.surfshark.vpnclient.android", "Budget · unlimited devices", true),
        VpnApp("Proton VPN", "ch.protonvpn.android", "Free plan · Fire OS 7 or newer", true),
        VpnApp("Private Internet Access", "com.privateinternetaccess.android", "Budget", true),
        VpnApp("NordVPN", "com.nordvpn.android", "Popular for streaming", true),
        VpnApp("ExpressVPN", "com.expressvpn.vpn", "Easy to use", false),
        VpnApp("CyberGhost", "de.mobileconcepts.cyberghost", "Budget", false),
        VpnApp("IPVanish", "com.ixolit.ipvanish", "Budget", false),
        VpnApp("WireGuard", "com.wireguard.android", "Advanced · config files", false),
        VpnApp("OpenVPN Connect", "net.openvpn.openvpn", "Advanced · .ovpn profiles", false)
    )

    val isAmazonDevice: Boolean get() = Build.MANUFACTURER.equals("Amazon", ignoreCase = true)

    @Suppress("DEPRECATION")
    fun isInstalled(context: Context, pkg: String): Boolean = try {
        context.packageManager.getPackageInfo(pkg, 0)
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    /** Opens an app using its phone or TV launcher entry. Returns false if it can't be opened. */
    fun launch(context: Context, pkg: String): Boolean {
        val pm = context.packageManager
        val intent = pm.getLaunchIntentForPackage(pkg) ?: pm.getLeanbackLaunchIntentForPackage(pkg) ?: return false
        return try {
            context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (_: Exception) {
            false
        }
    }

    /**
     * Opens the app in the store: on Fire TV an Amazon Appstore search for its name (works whatever
     * the Fire TV listing's package is), elsewhere its Google Play page.
     */
    fun openStore(context: Context, pkg: String, name: String): Boolean {
        val q = java.net.URLEncoder.encode(name, "UTF-8").replace("+", "%20")
        val uris = if (isAmazonDevice) {
            listOf("amzn://apps/android?s=$q", "amzn://apps/android?p=$pkg", "market://search?q=$q")
        } else {
            listOf("market://details?id=$pkg", "market://search?q=$q", "https://play.google.com/store/apps/details?id=$pkg")
        }
        for (u in uris) {
            try {
                context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (_: ActivityNotFoundException) {
            } catch (_: SecurityException) {
            }
        }
        return false
    }

    /** Opens Android's VPN settings, falling back to the main settings screen on devices without one. */
    fun openVpnSettings(context: Context): Boolean {
        for (action in listOf(Settings.ACTION_VPN_SETTINGS, Settings.ACTION_SETTINGS)) {
            try {
                context.startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }
}
