package com.riggyiptv.app.data

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import android.os.Debug
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import com.riggyiptv.app.BuildConfig
import com.riggyiptv.app.core.Redact
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

/**
 * What the app was doing when it stopped by itself, to be read in Settings afterwards. It stays on this device, and
 * says nothing about the playlist: no addresses, no names.
 */
object Trouble {
    private const val MB = 1024 * 1024
    private lateinit var dir: File
    private lateinit var system: ActivityManager
    private var begun = false

    /** The last time it happened, or nothing. */
    var last: String? = null; private set
    /** "4K channel, full screen": set by the player and the pages. */
    @Volatile var doing = "in the menus"
    @Volatile private var watching = false
    @Volatile private var turn = 0
    /** The longest time the app stood still since it was opened, and where. */
    @Volatile private var stood = 0L
    @Volatile private var stoodAt = ""

    private val broken get() = File(dir, "broken.txt")
    private val alive get() = File(dir, "alive.txt")
    private val kept get() = File(dir, "last.txt")

    /** Once, when the app is opened. */
    fun begin(context: Context) {
        if (begun) return
        begun = true
        dir = File(context.filesDir, "trouble").apply { mkdirs() }
        system = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        runCatching {
            val text = when {
                broken.exists() -> broken.readText()
                // Still marked as open: it was ended from outside, without a word.
                alive.exists() -> "Ended by the TV" + why(context) + "\n" + alive.readText()
                else -> null
            }
            if (text != null) kept.writeText(text.take(3_000))
            broken.delete(); alive.delete()
            last = kept.takeIf { it.exists() }?.readText()
        }
        val before = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            runCatching { broken.writeText("${what(e)}\nin ${t.name}\n${state()}\n${stack(e)}") }
            before?.uncaughtException(t, e)
        }
    }

    /** What Android itself wrote down about it (Android 11 and later). */
    private fun why(context: Context): String {
        if (Build.VERSION.SDK_INT < 30) return ""
        return runCatching {
            val i = system.getHistoricalProcessExitReasons(context.packageName, 0, 1).firstOrNull() ?: return ""
            val reason = when (i.reason) {
                ApplicationExitInfo.REASON_LOW_MEMORY -> "it needed the memory"
                ApplicationExitInfo.REASON_ANR -> "the app didn't answer"
                ApplicationExitInfo.REASON_CRASH_NATIVE -> "a fault outside the app's own code"
                ApplicationExitInfo.REASON_SIGNALED -> "signal ${i.status}"
                ApplicationExitInfo.REASON_USER_REQUESTED -> "it was closed"
                else -> "reason ${i.reason}"
            }
            ": $reason (${i.pss / 1024} MB in use)" + i.description?.let { ". ${Redact.text(it).take(160)}" }.orEmpty()
        }.getOrDefault("")
    }

    private fun what(e: Throwable): String = Redact.text("${e.javaClass.name}: ${e.message.orEmpty()}").take(300)

    private fun stack(e: Throwable): String {
        val out = StringBuilder()
        var c: Throwable? = e
        var depth = 0
        while (c != null && depth < 3) {
            if (depth > 0) out.append("because ").append(what(c)).append('\n')
            c.stackTrace.take(if (depth == 0) 12 else 6).forEach { out.append("  ").append(it).append('\n') }
            c = c.cause.takeIf { it !== c }
            depth++
        }
        return out.toString()
    }

    private fun state(): String {
        val r = Runtime.getRuntime()
        val m = ActivityManager.MemoryInfo().also { runCatching { system.getMemoryInfo(it) } }
        return "${SimpleDateFormat("EEE d MMM HH:mm:ss", Locale.UK).format(Date())}, version ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE}), $doing\n" +
            "${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE} (${Build.VERSION.SDK_INT}), ${m.totalMem / MB} MB\n" +
            "app ${(r.totalMemory() - r.freeMemory()) / MB} of ${r.maxMemory() / MB} MB, pictures ${Debug.getNativeHeapAllocatedSize() / MB} MB, free on the TV ${m.availMem / MB} MB${if (m.lowMemory) ", low" else ""}" +
            if (stood > 0) "\nlongest stop $stood ms: $stoodAt" else ""
    }

    /** While the app is on the screen: notes how it is doing, and when it stands still. */
    fun watch() {
        if (!begun || watching) return
        watching = true
        val mine = ++turn
        thread(name = "riggy-watch", isDaemon = true, priority = Thread.MIN_PRIORITY) {
            val main = Handler(Looper.getMainLooper())
            var round = 0
            while (watching && mine == turn) {
                val asked = SystemClock.uptimeMillis()
                var answered = 0L
                main.post { answered = SystemClock.uptimeMillis() }
                Thread.sleep(500)
                if (answered == 0L && watching) {
                    val where = Looper.getMainLooper().thread.stackTrace.take(40).let { all -> all.filter { "riggyiptv" in it.className || "media3" in it.className }.take(4).ifEmpty { all.take(4) } }
                    while (answered == 0L && watching && SystemClock.uptimeMillis() - asked < 60_000) Thread.sleep(50)
                    val ms = (if (answered > 0) answered else SystemClock.uptimeMillis()) - asked
                    if (ms > stood) { stood = ms; stoodAt = where.joinToString(" < ") { "${it.className.substringAfterLast('.')}.${it.methodName}:${it.lineNumber}" } }
                    if (BuildConfig.DEBUG) android.util.Log.w("RiggyWatch", "stood still $ms ms: $stoodAt")
                    round = 0
                }
                if (round++ % 20 == 0) runCatching { alive.writeText(state()) }
                Thread.sleep(500)
            }
            if (!watching) alive.delete()
        }
    }

    /** The app leaves the screen. What happens to it there is the system's business. */
    fun rest() { watching = false; if (begun) runCatching { alive.delete() } }
}
