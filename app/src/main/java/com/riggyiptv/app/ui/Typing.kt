package com.riggyiptv.app.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.view.Window
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import android.view.inputmethod.InputMethodManager
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusManager
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEvent
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.SoftwareKeyboardController
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Opens the keyboard for one field, and closes it before the remote leaves the field.
 *
 * A keyboard is an app of its own, and as long as it has anything to do with a window it is given every press of the
 * remote before the window is. Google's keyboard for TVs can be left half open when a field goes away under it: nothing
 * of it is to be seen, and it still takes every arrow, until something is typed again. So the keyboard is closed first,
 * and only then does the remote go on. And while nothing is being typed, the window has nothing to do with the keyboard
 * at all ([Typing.apart]): presses come straight here, and a keyboard that got stuck earlier can't hold the app up.
 */
@OptIn(ExperimentalFoundationApi::class)
class Typing(private val view: View, private val scope: CoroutineScope, private val around: FocusManager) {
    /** The field is there, in the place of its button. */
    var on by mutableStateOf(false)
        private set
    val field = FocusRequester()
    val button = FocusRequester()
    val sight = BringIntoViewRequester()

    private val keyboard = view.context.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
    private var had = false
    private var leaving: Job? = null

    /** Not every TV tells: a keyboard that fills the screen isn't seen. */
    private val open get() = ViewCompat.getRootWindowInsets(view)?.isVisible(WindowInsetsCompat.Type.ime()) == true

    fun begin() {
        leaving?.cancel(); leaving = null
        had = false
        on = true
    }

    /** Runs while the field is there. */
    suspend fun show(controller: SoftwareKeyboardController?) {
        user = this
        window(view)?.clearFlags(APART)
        // The window has to be laid out once as one that may have a keyboard before there can be one.
        repeat(2) { withFrameNanos { } }
        granted()
        runCatching { field.requestFocus() }
        controller?.show()
        var tall = view.height
        var seen = false
        var since = 0
        while (true) {
            delay(100)
            since++
            if (open) seen = true
            // A TV that's busy can let that pass.
            if (since == 8 && !seen && leaving == null) keyboard.showSoftInput(view, 0)
            // The keyboard takes its part of the page: what's being typed has to be in the other.
            if (view.height != tall) { tall = view.height; runCatching { sight.bringIntoView() } }
        }
    }

    /**
     * From Android 11 on a window is given the keyboard a moment after it may have one. Asked for before that, it would come
     * back by itself after it was closed.
     */
    private suspend fun granted() {
        if (Build.VERSION.SDK_INT < 30) return
        val insets = view.windowInsetsController ?: return
        val has = CompletableDeferred<Unit>()
        val listener = WindowInsetsController.OnControllableInsetsChangedListener { _, types -> if (types and WindowInsets.Type.ime() != 0) has.complete(Unit) }
        insets.addOnControllableInsetsChangedListener(listener)
        try { withTimeoutOrNull(600) { has.await() } } finally { insets.removeOnControllableInsetsChangedListener(listener) }
    }

    /** The field got the remote, or lost it: then the button is there again. */
    fun focus(has: Boolean) {
        if (has) had = true
        else if (had) { had = false; on = false; hide(); rest() }
    }

    /** The keyboard goes, and then the remote goes to wherever [then] sends it. */
    fun finish(then: () -> Unit = { runCatching { button.requestFocus() } }) {
        if (leaving != null) return
        hide()
        leaving = scope.launch {
            val since = SystemClock.uptimeMillis()
            do delay(30) while (SystemClock.uptimeMillis() - since < if (open) 600 else 120)
            leaving = null
            if (on) then()
        }
    }

    /** Arrows only get to the field when the keyboard isn't there, for instance after Back: then they lead on from it. */
    fun key(e: KeyEvent): Boolean {
        if (e.type != KeyEventType.KeyDown || open) return false
        val way = when (e.key) {
            Key.DirectionUp -> FocusDirection.Up
            Key.DirectionDown -> FocusDirection.Down
            Key.DirectionCenter -> { if (leaving == null) keyboard.showSoftInput(view, 0); return true }
            else -> return false
        }
        leaving?.cancel(); leaving = null
        runCatching { button.requestFocus() }
        around.moveFocus(way)
        return true
    }

    /** The page has gone. */
    fun gone() {
        leaving?.cancel(); leaving = null
        if (on) { on = false; hide() }
        rest()
    }

    /** At once, and not with the next picture as Compose does it: by then the field has gone and the keyboard been started anew. */
    private fun hide() {
        view.windowToken?.let { keyboard.hideSoftInputFromWindow(it, 0) }
        if (Build.VERSION.SDK_INT >= 30) view.windowInsetsController?.hide(WindowInsets.Type.ime())
    }

    private fun rest() {
        if (user !== this) return
        // Not before the keyboard has had the time to hear that it's over.
        view.postDelayed({ if (user === this) { user = null; window(view)?.addFlags(APART) } }, 400)
    }

    companion object {
        private const val APART = WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM
        private var user: Typing? = null
        /** Something is being typed, somewhere on the page. */
        val busy: Boolean get() = user != null

        /** The window has nothing to do with the keyboard until there's something to type. */
        fun apart(window: Window) = window.addFlags(APART)

        private fun window(view: View): Window? {
            var c: Context? = view.context
            while (c is ContextWrapper && c !is Activity) c = c.baseContext
            return (c as? Activity)?.window?.takeIf { it.decorView === view.rootView }
        }
    }
}

@Composable
fun rememberTyping(): Typing {
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val around = LocalFocusManager.current
    val typing = remember(view) { Typing(view, scope, around) }
    DisposableEffect(typing) { onDispose { typing.gone() } }
    return typing
}
