package com.riggyiptv.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Backspace
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.riggyiptv.app.core.Pin
import kotlinx.coroutines.delay

/** Figures to go round with the arrows; the remote's own number keys do as well. */
@Composable
private fun PinPad(title: String, note: String, bad: Boolean, key: String, turn: Int, done: (String) -> Unit) {
    var code by remember(turn) { mutableStateOf("") }
    fun type(d: Int) { if (code.length < Pin.LONG) { code += d; if (code.length == Pin.LONG) done(code) } }
    Box(
        Modifier.fillMaxSize().onPreviewKeyEvent {
            val k = it.nativeKeyEvent.keyCode
            val d = when (k) {
                in android.view.KeyEvent.KEYCODE_0..android.view.KeyEvent.KEYCODE_9 -> k - android.view.KeyEvent.KEYCODE_0
                in android.view.KeyEvent.KEYCODE_NUMPAD_0..android.view.KeyEvent.KEYCODE_NUMPAD_9 -> k - android.view.KeyEvent.KEYCODE_NUMPAD_0
                android.view.KeyEvent.KEYCODE_DEL -> -1
                else -> return@onPreviewKeyEvent false
            }
            if (it.type == KeyEventType.KeyDown) { if (d < 0) code = code.dropLast(1) else type(d) }
            true
        },
        contentAlignment = Alignment.Center
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.width(330.dp)) {
                Text(title, color = Color.White, fontSize = 24.sp, lineHeight = 30.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold)
                Spacer(Modifier.height(8.dp))
                Text(note, color = if (bad) Color(0xFFFF9EA2) else Riggy.Muted, fontSize = 15.sp, lineHeight = 21.sp)
                Spacer(Modifier.height(24.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                    for (i in 0 until Pin.LONG) Box(Modifier.size(16.dp).then(if (i < code.length) Modifier.background(Riggy.Lacquer, CircleShape) else Modifier.border(1.5.dp, Riggy.Dim, CircleShape)))
                }
            }
            Spacer(Modifier.width(56.dp))
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                for (row in listOf(listOf(1, 2, 3), listOf(4, 5, 6), listOf(7, 8, 9), listOf(-2, 0, -1))) Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    for (d in row) if (d == -2) Spacer(Modifier.width(78.dp).height(56.dp)) else TvSurface(
                        { if (d < 0) code = code.dropLast(1) else type(d) }, Modifier.width(78.dp).height(56.dp), focusKey = if (d == 1) key else "pin:$d", shape = RoundedCornerShape(14.dp), scaleOnFocus = 1.03f
                    ) { _ ->
                        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                            if (d < 0) Icon(Icons.Outlined.Backspace, "Take back", tint = Color.White, modifier = Modifier.size(22.dp))
                            else Text("$d", color = Color.White, fontSize = 22.sp, fontFamily = Faces.Wide, fontWeight = FontWeight.Bold, textAlign = TextAlign.Center)
                        }
                    }
                }
            }
        }
    }
}

/** Shows [content] once the PIN has been typed, or at once when there's none. */
@Composable
fun PinGate(vm: AppViewModel, key: String, title: String, content: @Composable () -> Unit) {
    if (vm.pin == null || vm.unlocked) { content(); return }
    var turn by remember { mutableIntStateOf(0) }
    var wait by remember { mutableLongStateOf(vm.pinWait()) }
    LaunchedEffect(turn, wait > 0) { while (wait > 0) { delay(500); wait = vm.pinWait() } }
    PinPad(
        title,
        when {
            wait > 0 -> "Too many tries. Wait ${(wait + 999) / 1000} seconds."
            turn > 0 -> "That's not the PIN. Try again."
            else -> "Type the four figures that were set on this TV."
        },
        turn > 0 || wait > 0, key, turn
    ) { code -> if (!vm.unlock(code)) { turn++; wait = vm.pinWait() } else vm.focus.request(key) }
}

/** Twice the same four figures make a PIN. */
@Composable
fun NewPinScreen(vm: AppViewModel) {
    val key = "first:${Screen.NewPin.key}"
    var first by remember { mutableStateOf<String?>(null) }
    var turn by remember { mutableIntStateOf(0) }
    var differed by remember { mutableStateOf(false) }
    PinPad(
        if (first == null) "Choose a PIN" else "Once more",
        when {
            first != null -> "Type the same four figures again."
            differed -> "They weren't the same twice. Choose a PIN again."
            else -> "From then on nobody brings back what you've hidden without it. If it's ever forgotten, removing all data in Settings removes the PIN too."
        },
        differed && first == null, key, turn
    ) { code ->
        val f = first
        turn++
        if (f == null) { first = code; vm.focus.request(key) }
        else if (f == code) vm.choosePin(code)
        else { first = null; differed = true; vm.focus.request(key) }
    }
}
