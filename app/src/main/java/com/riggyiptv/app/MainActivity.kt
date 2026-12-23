package com.riggyiptv.app

import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.util.Rational
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import com.riggyiptv.app.ui.AppViewModel
import com.riggyiptv.app.ui.DemoMode
import com.riggyiptv.app.ui.RiggyApp

class MainActivity : ComponentActivity() {
    private val vm: AppViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { RiggyApp(vm) }
        // Store screenshots only (see DemoMode); release builds never include this.
        if (BuildConfig.DEBUG && savedInstanceState == null) DemoMode.run(lifecycleScope, vm, intent)
    }

    override fun onStart() {
        super.onStart()
        vm.playback.onStart()
        vm.vpn.refresh()
        vm.checkPhonePlaylists()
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
        super.onStop()
    }
}
