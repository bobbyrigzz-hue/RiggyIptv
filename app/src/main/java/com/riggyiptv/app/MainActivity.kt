package com.riggyiptv.app

import android.app.ActivityManager
import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.PixelFormat
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.util.Rational
import android.view.KeyEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import coil.Coil
import coil.ImageLoader
import coil.intercept.Interceptor
import coil.memory.MemoryCache
import coil.request.ErrorResult
import coil.request.ImageResult
import coil.size.Dimension
import com.riggyiptv.app.core.PosterSize
import com.riggyiptv.app.core.Tidy
import com.riggyiptv.app.data.OldTrust
import com.riggyiptv.app.data.Trouble
import com.riggyiptv.app.ui.AppViewModel
import com.riggyiptv.app.ui.DemoMode
import com.riggyiptv.app.ui.PictureMemory
import com.riggyiptv.app.ui.RiggyApp
import com.riggyiptv.app.ui.Typing
import kotlinx.coroutines.Dispatchers

/** Asks for a picture that's as large as it's shown (see [PosterSize]), and for the one that was linked to if there isn't one. */
private object RightSize : Interceptor {
    override suspend fun intercept(chain: Interceptor.Chain): ImageResult {
        val url = chain.request.data as? String ?: return chain.proceed(chain.request)
        val better = PosterSize.fit(url, (chain.size.width as? Dimension.Pixels)?.px ?: 0)
        if (better == url) return chain.proceed(chain.request)
        val r = chain.proceed(chain.request.newBuilder().data(better).build())
        return if (r is ErrorResult) chain.proceed(chain.request) else r
    }
}

class MainActivity : ComponentActivity() {
    private val vm: AppViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Trouble.begin(applicationContext)
        OldTrust.begin(applicationContext)
        limitPosters()
        // The picture shows through the window. Said now, or the whole screen blinks when the first channel starts.
        window.setFormat(PixelFormat.TRANSLUCENT)
        Typing.apart(window)
        setContent { RiggyApp(vm) }
        // Store screenshots only (see DemoMode); release builds never include this.
        if (BuildConfig.DEBUG && savedInstanceState == null) DemoMode.run(lifecycleScope, vm, intent)
    }

    /** Steps that came before the last one was on the screen. */
    private val waiting = ArrayDeque<KeyEvent>()
    private var stepping = false
    private val next = Runnable { stepping = false; waiting.removeFirstOrNull()?.let { step(it) } }

    /**
     * One step for every picture. A page of posters looks for the next one among those that are there; asked again
     * before the last answer has been drawn, it can go through the whole list looking, and the app stands still for
     * as long as that takes. That is what a held key, or quick presses on a busy TV, did. The app's own lists don't
     * need this (see Quick.kt).
     */
    private fun step(event: KeyEvent): Boolean {
        if (event.action != KeyEvent.ACTION_DOWN || event.keyCode !in STEPS || vm.anyPace) return super.dispatchKeyEvent(event)
        if (stepping) {
            if (waiting.isEmpty() || event.repeatCount == 0 && waiting.size < 5) waiting += KeyEvent(event)
            return true
        }
        stepping = true
        window.decorView.postOnAnimation(next)
        return super.dispatchKeyEvent(event)
    }

    /**
     * Back always goes back, and at once. Compose would first take the remote out of the list it is in, and leave the
     * list there until Back was pressed a second time.
     */
    private fun back(event: KeyEvent): Boolean {
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) onBackPressedDispatcher.onBackPressed()
        return true
    }

    /** During the opening the remote does nothing behind it. Back, or OK after a while, goes on to the app. */
    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        vm.touched = SystemClock.elapsedRealtime()
        if (vm.calling != null && vm.answerKey(event.keyCode, event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0)) return true
        val o = vm.opening ?: return if (event.keyCode == KeyEvent.KEYCODE_BACK) back(event) else step(event)
        if (event.keyCode in SYSTEM_KEYS) return super.dispatchKeyEvent(event)
        if (event.action == KeyEvent.ACTION_DOWN && !o.isLeaving) when (event.keyCode) {
            KeyEvent.KEYCODE_BACK, KeyEvent.KEYCODE_ESCAPE -> o.leaveNow()
            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER, KeyEvent.KEYCODE_BUTTON_A -> if (o.canLeave) o.leaveNow()
        }
        return true
    }

    /** Posters are kept in memory for scrolling back, but not a hundred megabytes of them. */
    private fun limitPosters() {
        if (postersLimited) return
        postersLimited = true
        val small = (getSystemService(ACTIVITY_SERVICE) as ActivityManager).let { a -> ActivityManager.MemoryInfo().also(a::getMemoryInfo).totalMem < 2_300L * 1024 * 1024 }
        Coil.setImageLoader(
            ImageLoader.Builder(applicationContext)
                .memoryCache { MemoryCache.Builder(applicationContext).maxSizeBytes((if (small) 20 else 40) * 1024 * 1024).build() }
                .allowRgb565(small)
                .components { add(RightSize) }
                .decoderDispatcher(Dispatchers.IO.limitedParallelism(2))
                .build()
        )
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= TRIM_MEMORY_RUNNING_LOW) { Coil.imageLoader(applicationContext).memoryCache?.clear(); Tidy.forget(); PictureMemory.forget() }
    }

    override fun onStart() {
        super.onStart()
        Trouble.watch()
        vm.playback.onStart()
        vm.vpn.refresh()
        vm.checkPhonePlaylists()
        vm.arrive()
    }

    override fun onResume() {
        super.onResume()
        vm.returned()
    }

    /** On phones and tablets, leaving the app keeps the picture going in the system's small window. */
    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        val pm = packageManager
        if (Build.VERSION.SDK_INT < 26 || pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK) ||
            pm.hasSystemFeature("amazon.hardware.fire_tv") || !pm.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)) return
        if (!vm.playback.isOpen || !vm.playback.ui.playing) return
        vm.expandPlayer()
        runCatching { enterPictureInPictureMode(PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build()) }
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        vm.inPictureInPicture = isInPictureInPictureMode
    }

    override fun onStop() {
        // Pause playback when the user presses Home or the TV switches input, so audio never plays in the background.
        vm.playback.onStop()
        vm.leave()
        Trouble.rest()
        super.onStop()
    }

    private companion object {
        var postersLimited = false
        val STEPS = setOf(KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT)
        val SYSTEM_KEYS = setOf(KeyEvent.KEYCODE_VOLUME_UP, KeyEvent.KEYCODE_VOLUME_DOWN, KeyEvent.KEYCODE_VOLUME_MUTE, KeyEvent.KEYCODE_POWER, KeyEvent.KEYCODE_HOME)
    }
}
