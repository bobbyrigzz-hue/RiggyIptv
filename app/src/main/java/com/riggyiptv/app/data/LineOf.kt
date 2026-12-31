package com.riggyiptv.app.data

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import com.riggyiptv.app.core.Checkup

/** How the device is on the internet at the moment, as far as Android says so: by Wi-Fi (which kind, and how strong) or by cable. */
object LineOf {
    @Suppress("DEPRECATION")
    fun now(context: Context): Checkup {
        val app = context.applicationContext
        val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return Checkup()
        val all = runCatching { cm.getNetworkCapabilities(cm.activeNetwork) }.getOrNull() ?: return Checkup(line = Checkup.Line.NONE)
        val vpn = all.hasTransport(NetworkCapabilities.TRANSPORT_VPN)
        // A VPN is on top of something else.
        val under = if (!vpn || all.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) || all.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) all
            else runCatching { cm.allNetworks.mapNotNull { cm.getNetworkCapabilities(it) }.firstOrNull { !it.hasTransport(NetworkCapabilities.TRANSPORT_VPN) && it.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) } }.getOrNull() ?: all
        val line = when {
            under.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> Checkup.Line.CABLE
            under.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> Checkup.Line.MOBILE
            else -> Checkup.Line.WIFI
        }
        val wifi = if (line == Checkup.Line.WIFI && under.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) runCatching { (app.getSystemService(Context.WIFI_SERVICE) as? WifiManager)?.connectionInfo }.getOrNull() else null
        return Checkup(line = line, vpn = vpn, band = wifi?.let { Checkup.band(it.frequency) }.orEmpty(), strength = wifi?.let { Checkup.bars(it.rssi) } ?: -1)
    }
}
