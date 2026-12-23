package com.riggyiptv.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay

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
    var returnFocus by remember { mutableStateOf(false) }
    var hadFocus by remember { mutableStateOf(false) }
    val fieldFocus = remember { FocusRequester() }
    val buttonFocus = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current

    fun finish() {
        keyboard?.hide()
        hadFocus = false
        editing = false
        returnFocus = true
        onDone?.invoke()
    }

    if (editing) {
        BackHandler(enabled = true) { finish() }
        LaunchedEffect(Unit) {
            delay(50)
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
            textStyle = androidx.compose.ui.text.TextStyle(fontSize = 16.sp, color = Color.White),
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
            modifier = modifier
                .fillMaxWidth()
                .focusRequester(fieldFocus)
                .onFocusChanged {
                    // Leaving the field (D-pad away or touch elsewhere) also ends editing.
                    if (it.isFocused) hadFocus = true
                    else if (hadFocus) { hadFocus = false; editing = false; keyboard?.hide() }
                }
        )
    } else {
        LaunchedEffect(returnFocus) {
            if (returnFocus) {
                delay(50)
                runCatching { buttonFocus.requestFocus() }
                returnFocus = false
            }
        }
        val shown = when {
            value.isEmpty() -> placeholder.ifEmpty { "Press OK to type" }
            password -> "•".repeat(value.length.coerceAtMost(16))
            else -> value
        }
        TvSurface(
            onClick = { editing = true },
            focusKey = focusKey,
            modifier = modifier.fillMaxWidth().focusRequester(buttonFocus),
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
    }
}
