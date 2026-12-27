package com.riggyiptv.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

/**
 * A search box in one line. Like [TvTextField] it's a button until OK is pressed on it. What is typed is looked for at
 * every letter; the keyboard's own search key goes on to what was found.
 */
@Composable
fun SearchBar(value: String, onValueChange: (String) -> Unit, hint: String, focusKey: String, modifier: Modifier = Modifier, begin: Boolean = false, onBegun: () -> Unit = {}, onDone: () -> Unit) {
    var editing by remember { mutableStateOf(false) }
    LaunchedEffect(begin) { if (begin) { delay(60); editing = true; onBegun() } }
    var hadFocus by remember { mutableStateOf(false) }
    val fieldFocus = remember { FocusRequester() }
    val buttonFocus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    val shape = RoundedCornerShape(21.dp)
    // The remote goes straight from the field to where it goes next, and the field leaves when it has. If the field left
    // first, the remote would light up something else on the page for a moment.
    fun finish(go: Boolean) {
        keyboard?.hide()
        if (go && value.isNotBlank()) onDone() else runCatching { buttonFocus.requestFocus() }
    }
    Row(modifier, verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.weight(1f)) {
            TvSurface({ editing = true }, Modifier.fillMaxWidth().height(42.dp).focusRequester(buttonFocus), focusKey = focusKey, shape = shape, color = Color(0xFF141112), scaleOnFocus = 1f) { focused ->
                Row(Modifier.fillMaxSize().padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Outlined.Search, null, tint = if (focused || value.isNotEmpty()) Color.White else Riggy.Muted, modifier = Modifier.size(20.dp))
                    Spacer(Modifier.width(10.dp))
                    Text(value.ifEmpty { hint }, color = if (focused || value.isNotEmpty()) Color.White else Riggy.Muted, fontSize = 15.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            if (editing) {
                BackHandler(enabled = true) { finish(false) }
                LaunchedEffect(Unit) {
                    withFrameNanos { }
                    runCatching { fieldFocus.requestFocus() }
                    keyboard?.show()
                }
                BasicTextField(
                    value = value, onValueChange = { onValueChange(it.take(60)) }, singleLine = true,
                    textStyle = TextStyle(fontFamily = Faces.Text, fontSize = 15.sp, color = Color.White), cursorBrush = SolidColor(Riggy.AccentBright),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onNext = { finish(true) }, onDone = { finish(true) }, onSearch = { finish(true) }, onGo = { finish(true) }),
                    modifier = Modifier.fillMaxWidth().focusRequester(fieldFocus).onFocusChanged {
                        if (it.isFocused) hadFocus = true
                        else if (hadFocus) { hadFocus = false; editing = false; keyboard?.hide() }
                    }
                ) { field ->
                    Row(Modifier.fillMaxWidth().height(42.dp).background(Riggy.Panel2, shape).border(3.dp, Riggy.Focus, shape).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Outlined.Search, null, tint = Color.White, modifier = Modifier.size(20.dp))
                        Spacer(Modifier.width(10.dp))
                        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) { if (value.isEmpty()) Text(hint, color = Riggy.Dim, fontSize = 15.sp, maxLines = 1); field() }
                    }
                }
            }
        }
        if (value.isNotEmpty() && !editing) {
            Spacer(Modifier.width(8.dp))
            RoundIconButton(Icons.Filled.Close, "Clear the search", focusKey = "$focusKey:clear", size = 40.dp) { runCatching { buttonFocus.requestFocus() }; onValueChange("") }
        }
    }
}

/**
 * Text field built for a TV remote. Until it's selected it behaves like a button, so the D-pad moves
 * freely between fields in any order. Pressing OK opens the keyboard for that field only; the
 * keyboard's Done/Next key or Back closes it and returns focus to the same field.
 */
@Composable
fun TvTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    modifier: Modifier = Modifier,
    focusKey: String? = null,
    placeholder: String = "",
    password: Boolean = false,
    keyboardType: KeyboardType = KeyboardType.Text,
    imeAction: ImeAction = ImeAction.Done,
    onDone: (() -> Unit)? = null
) {
    var editing by remember { mutableStateOf(false) }
    var hadFocus by remember { mutableStateOf(false) }
    val fieldFocus = remember { FocusRequester() }
    val buttonFocus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current

    // Back to the button first; the field leaves when the remote has left it (see SearchBar).
    fun finish() {
        keyboard?.hide()
        runCatching { buttonFocus.requestFocus() }
        onDone?.invoke()
    }

    Box(modifier) {
        val shown = when {
            value.isEmpty() -> placeholder.ifEmpty { "Press OK to type" }
            password -> "•".repeat(value.length.coerceAtMost(16))
            else -> value
        }
        TvSurface(
            onClick = { editing = true },
            focusKey = focusKey,
            modifier = Modifier.fillMaxWidth().then(if (editing) Modifier.alpha(0f).clearAndSetSemantics { } else Modifier).focusRequester(buttonFocus),
            shape = RoundedCornerShape(8.dp),
            scaleOnFocus = 1.01f
        ) { focused ->
            Column(Modifier.padding(horizontal = 14.dp, vertical = 8.dp)) {
                Text(
                    if (focused) "$label   ·   press OK to type" else label,
                    color = if (focused) Color.White else Riggy.Muted, fontSize = 13.sp
                )
                Text(
                    shown, color = if (value.isEmpty()) Riggy.Dim else Color.White, fontSize = 16.sp,
                    maxLines = 1, overflow = TextOverflow.Ellipsis
                )
            }
        }
        if (editing) {
            BackHandler(enabled = true) { finish() }
            LaunchedEffect(Unit) {
                withFrameNanos { }
                runCatching { fieldFocus.requestFocus() }
                keyboard?.show()
            }
            OutlinedTextField(
                value = value,
                onValueChange = onValueChange,
                label = { Text(label) },
                placeholder = { if (placeholder.isNotEmpty()) Text(placeholder, color = Riggy.Dim) },
                singleLine = true,
                visualTransformation = if (password) PasswordVisualTransformation() else VisualTransformation.None,
                keyboardOptions = KeyboardOptions(
                    keyboardType = if (password) KeyboardType.Password else keyboardType,
                    imeAction = imeAction
                ),
                keyboardActions = KeyboardActions(
                    onNext = { finish() }, onDone = { finish() }, onSearch = { finish() }, onGo = { finish() }
                ),
                textStyle = TextStyle(fontSize = 16.sp, color = Color.White),
                colors = OutlinedTextFieldDefaults.colors(
                    focusedTextColor = Color.White,
                    unfocusedTextColor = Color.White,
                    focusedBorderColor = Color.White,
                    unfocusedBorderColor = Riggy.Stroke,
                    focusedLabelColor = Color.White,
                    unfocusedLabelColor = Riggy.Muted,
                    cursorColor = Riggy.AccentBright,
                    focusedContainerColor = Riggy.Panel2,
                    unfocusedContainerColor = Riggy.Panel
                ),
                modifier = Modifier
                    .fillMaxWidth()
                    .focusRequester(fieldFocus)
                    .onFocusChanged {
                        // Leaving the field (D-pad away or touch elsewhere) also ends editing.
                        if (it.isFocused) hadFocus = true
                        else if (hadFocus) { hadFocus = false; editing = false; keyboard?.hide() }
                    }
            )
        }
    }
}
