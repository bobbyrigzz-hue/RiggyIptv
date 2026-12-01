package com.riggyiptv.app.ui

import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.unit.sp

/**
 * Text field that works with a TV remote: OK opens the on-screen keyboard, and the keyboard's
 * Next/Done/Search key closes it and moves focus on so the D-pad keeps working.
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
    imeAction: ImeAction = ImeAction.Next,
    onDone: (() -> Unit)? = null
) {
    val focusManager = LocalFocusManager.current
    val keyboard = LocalSoftwareKeyboardController.current
    val keyed = if (focusKey != null) Modifier.focusKey(focusKey) else Modifier
    val move = {
        keyboard?.hide()
        if (onDone != null) onDone() else focusManager.moveFocus(FocusDirection.Down)
        Unit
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
        keyboardActions = KeyboardActions(onNext = { move() }, onDone = { move() }, onSearch = { move() }, onGo = { move() }),
        textStyle = androidx.compose.ui.text.TextStyle(fontSize = 16.sp, color = Color.White),
        colors = OutlinedTextFieldDefaults.colors(
            focusedTextColor = Color.White,
            unfocusedTextColor = Color.White,
            focusedBorderColor = Color.White,
            unfocusedBorderColor = Riggy.Stroke,
            focusedLabelColor = Color.White,
            unfocusedLabelColor = Riggy.Muted,
            cursorColor = Riggy.BlueBright,
            focusedContainerColor = Riggy.Panel2,
            unfocusedContainerColor = Riggy.Panel
        ),
        modifier = modifier.then(keyed).fillMaxWidth()
    )
}
