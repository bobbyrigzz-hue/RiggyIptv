package com.riggyiptv.app.data

import android.content.Context
import android.os.Build
import com.riggyiptv.app.R
import java.security.KeyStore
import java.security.cert.CertificateFactory
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLSocketFactory
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

/**
 * Most providers with https have a certificate from Let's Encrypt, whose own is only known to Android since 7.1.1. From
 * Android 7 on the app can say so in its settings (network_security_config.xml); the boxes that still run Android 6 need this.
 * What the system trusts goes on being trusted, and nothing else is.
 */
object OldTrust {
    class Trust(val sockets: SSLSocketFactory, val manager: X509TrustManager)
    var added: Trust? = null; private set

    private fun managerFor(keys: KeyStore?): X509TrustManager =
        TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(keys) }.trustManagers.filterIsInstance<X509TrustManager>().first()

    fun begin(context: Context) {
        if (Build.VERSION.SDK_INT >= 24 || added != null) return
        runCatching {
            val all = KeyStore.getInstance(KeyStore.getDefaultType()).apply { load(null) }
            managerFor(null).acceptedIssuers.forEachIndexed { i, c -> all.setCertificateEntry("system$i", c) }
            val res = context.resources
            // The second is the pretend provider's, which only the app that is built for a test has.
            for (id in listOf(R.raw.lets_encrypt, res.getIdentifier("test_ca", "raw", context.packageName))) if (id != 0)
                res.openRawResource(id).use { CertificateFactory.getInstance("X.509").generateCertificates(it) }.forEachIndexed { i, c -> all.setCertificateEntry("more$id-$i", c) }
            val manager = managerFor(all)
            val made = Trust(SSLContext.getInstance("TLS").apply { init(null, arrayOf(manager), null) }.socketFactory, manager)
            HttpsURLConnection.setDefaultSSLSocketFactory(made.sockets)
            added = made
        }
    }
}
