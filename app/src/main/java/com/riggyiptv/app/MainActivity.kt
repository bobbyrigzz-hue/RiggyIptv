package com.riggyiptv.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import com.riggyiptv.app.ui.AppViewModel
import com.riggyiptv.app.ui.RiggyApp

class MainActivity : ComponentActivity() {
    private val vm: AppViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent { RiggyApp(vm) }
    }

    override fun onStart() {
        super.onStart()
        vm.playback.onStart()
        vm.vpn.refresh()
        vm.checkPhonePlaylists()
    }

    override fun onStop() {
        // Pause playback when the user presses Home or the TV switches input, so audio never plays in the background.
        vm.playback.onStop()
        super.onStop()
    }
}
