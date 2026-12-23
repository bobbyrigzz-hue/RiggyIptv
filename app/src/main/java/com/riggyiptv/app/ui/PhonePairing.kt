package com.riggyiptv.app.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import kotlinx.coroutines.delay

/** Black-on-white QR code drawn module by module, so it stays crisp at any size. */
@Composable
fun QrCode(text: String, modifier: Modifier = Modifier) {
    val matrix = remember(text) {
        runCatching {
            QRCodeWriter().encode(
                text, BarcodeFormat.QR_CODE, 0, 0,
                mapOf(EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M, EncodeHintType.MARGIN to 0)
            )
        }.getOrNull()
    }
    Box(modifier.clip(RoundedCornerShape(10.dp)).background(Color.White).padding(10.dp)) {
        Canvas(Modifier.fillMaxSize()) {
            val m = matrix ?: return@Canvas
            val n = m.width
            val cell = size.minDimension / n
            for (y in 0 until n) {
                for (x in 0 until n) {
                    if (m.get(x, y)) drawRect(Color.Black, topLeft = Offset(x * cell, y * cell), size = Size(cell + 0.6f, cell + 0.6f))
                }
            }
        }
    }
}

/**
 * "Add from your phone" panel for the Add Playlist screen: this TV's QR code and unique code. While
 * it's on screen the app checks for playlists sent from a phone every 10 seconds.
 */
@Composable
fun PhonePairingPanel(vm: AppViewModel, modifier: Modifier = Modifier) {
    val id = vm.pairing
    LaunchedEffect(id?.topic) {
        while (true) {
            vm.checkPhonePlaylists()
            delay(10_000)
        }
    }
    Column(
        modifier
            .background(Riggy.Panel, RoundedCornerShape(16.dp))
            .border(1.dp, Riggy.CardStroke, RoundedCornerShape(16.dp))
            .padding(14.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(5.dp)
    ) {
        Text("Add from your phone", color = Color.White, fontSize = 17.sp, fontWeight = FontWeight.Bold)
        if (id != null) {
            QrCode(vm.pairingLink, Modifier.size(180.dp))
            Text(id.deviceCode, color = Riggy.AccentBright, fontSize = 19.sp, fontWeight = FontWeight.Bold, fontFamily = FontFamily.Monospace)
        }
        Text(
            "Scan with your phone camera, then tap Send to TV on the page that opens.",
            color = Riggy.Muted, fontSize = 13.sp, textAlign = TextAlign.Center
        )
        Text(vm.phoneStatus.ifBlank { "Waiting for your phone…" }, color = Riggy.Dim, fontSize = 12.sp, textAlign = TextAlign.Center, maxLines = 1)
        TvButton("Check now", { vm.checkPhonePlaylists(force = true) }, icon = Icons.Filled.Refresh, focusKey = "phone:check")
    }
}
