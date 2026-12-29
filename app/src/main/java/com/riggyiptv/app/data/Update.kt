package com.riggyiptv.app.data

import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import androidx.core.content.FileProvider
import com.riggyiptv.app.BuildConfig
import com.riggyiptv.app.core.UserFacingException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException

/**
 * Puts a newer version on this TV without Downloader: it gets the file, looks whether that really is this app and newer, and
 * hands it to Android, which asks whoever is watching and does the rest. Only for those who got the app as a file (see
 * [Newest]). App stores bring new versions themselves, and the build for them has none of this (see src/store).
 */
object Update {
    private const val NAME = "RiggyIPTV.apk"
    val possible get() = BuildConfig.OWN_UPDATES

    /** Android 6 can't be handed a file from the app's own folder. */
    private fun folder(context: Context) = File(if (Build.VERSION.SDK_INT >= 24) context.cacheDir else context.externalCacheDir ?: context.cacheDir, "update")

    /** What was got the last time has been put in by now, or isn't wanted. */
    fun tidy(context: Context) { runCatching { folder(context).deleteRecursively() } }

    /** That version, if it was got and isn't in yet. */
    fun waiting(context: Context, v: Newest.Version): File? = File(folder(context), NAME).takeIf { it.exists() && runCatching { ours(context, it, v.build) }.getOrDefault(false) }

    /** Whether Android lets this app bring others. From Android 8 on somebody has to allow it, once. */
    fun may(context: Context): Boolean = Build.VERSION.SDK_INT < 26 || runCatching { context.packageManager.canRequestPackageInstalls() }.getOrDefault(true)

    /**
     * Somebody wanted it, and Android didn't let the app bring it yet. That's kept in a file: when it's allowed, Android 11
     * closes the app, and whoever opens it again within a quarter of an hour wants the update to go on.
     */
    fun refused(context: Context, on: Boolean) { runCatching { File(folder(context), "refused").let { if (on) { it.parentFile?.mkdirs(); it.writeText("") } else it.delete() } } }
    fun wasRefused(context: Context): Boolean = File(folder(context), "refused").let { it.exists() && System.currentTimeMillis() - it.lastModified() in 0..15 * 60_000L }

    /** Gets it. [progress] is told how much of it is here, in percent, or -1 when that can't be known. */
    suspend fun fetch(context: Context, v: Newest.Version, progress: (Int) -> Unit): File = withContext(Dispatchers.IO) {
        val here = this
        val dir = folder(context).apply { mkdirs() }
        // Its own name: one that was stopped may still be waiting for the network.
        val part = File(dir, "part-${System.nanoTime()}")
        try {
            var whole = -1L
            Http.stream(Newest.file(v), length = { whole = it }) { input ->
                if (whole > 0 && dir.usableSpace in 1 until whole) throw full()
                part.outputStream().use { out ->
                    val b = ByteArray(64 * 1024)
                    var got = 0L
                    var said = -2
                    while (true) {
                        here.ensureActive()
                        val n = input.read(b)
                        if (n < 0) break
                        out.write(b, 0, n)
                        got += n
                        val p = if (whole > 0) (got * 100 / whole).toInt().coerceAtMost(100) else -1
                        if (p != said) { said = p; progress(p) }
                    }
                    if (whole > 0 && got != whole) throw IOException("cut off")
                }
            }
            if (!ours(context, part)) throw UserFacingException("What came isn't the new version. Try again later.")
            File(dir, NAME).also { it.delete(); if (!part.renameTo(it)) throw IOException("can't rename") }
        } catch (e: Throwable) {
            part.delete()
            // A full TV says so in its own words, somewhere inside.
            throw if (generateSequence(e) { it.cause }.any { it.message.orEmpty().contains("ENOSPC") }) full() else e
        }
    }

    private fun full() = UserFacingException("There isn't enough room on this TV. Remove an app you don't use, then try again.")

    /** This app, newer, and signed by the same hand. Android looks too, but only says that it can't be installed. */
    @Suppress("DEPRECATION")
    private fun ours(context: Context, f: File, only: Int? = null): Boolean {
        val pm = context.packageManager
        val there = pm.getPackageArchiveInfo(f.path, PackageManager.GET_SIGNATURES) ?: return false
        val here = pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNATURES)
        fun build(p: PackageInfo) = if (Build.VERSION.SDK_INT >= 28) p.longVersionCode else p.versionCode.toLong()
        fun hand(p: PackageInfo) = p.signatures?.map { it.toCharsString() }?.toSet()?.takeIf { it.isNotEmpty() }
        val a = hand(there)
        val b = hand(here)
        return there.packageName == context.packageName && build(there) > build(here) && (only == null || build(there) == only.toLong()) && (a == null || b == null || a == b)
    }

    /** Android asks whether it may be put in, and does so. False when this TV has nothing that can. */
    fun hand(context: Context, f: File): Boolean {
        val uri = if (Build.VERSION.SDK_INT >= 24) FileProvider.getUriForFile(context, "${context.packageName}.update", f) else Uri.fromFile(f)
        @Suppress("DEPRECATION")
        return listOf(Intent.ACTION_INSTALL_PACKAGE, Intent.ACTION_VIEW).any { what ->
            runCatching {
                context.startActivity(
                    Intent(what).setDataAndType(uri, "application/vnd.android.package-archive")
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                )
            }.isSuccess
        }
    }
}
