package io.github.kareem2323.aetheromni.wear

import android.graphics.Bitmap
import android.view.WindowManager
import androidx.activity.compose.LocalActivity
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.*
import androidx.wear.compose.material3.Text
import com.google.zxing.*
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import io.github.kareem2323.aetheromni.core.*
import kotlinx.coroutines.*

@Composable
fun CodeScreen(note: Note, close: () -> Unit) {
    val frames = remember(note.raw) { WristEntry.from(note).frames() }
    var page by rememberSaveable(note.id) { mutableIntStateOf(0) }
    val window = LocalActivity.current?.window
    DisposableEffect(window) {
        window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        onDispose { window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
    }
    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        val size = minOf(maxWidth, maxHeight) * .675f
        val pixels = with(LocalDensity.current) { size.roundToPx() }
        val code by produceState<ImageBitmap?>(null, page, pixels) {
            value = null
            val part = frames[page]
            value = withContext(Dispatchers.Default) {
                val matrix = QRCodeWriter().encode(part, BarcodeFormat.QR_CODE, pixels, pixels,
                    mapOf(EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M))
                val colors = IntArray(pixels*pixels) { if (matrix[it % pixels, it / pixels]) 0xff000000.toInt() else -1 }
                Bitmap.createBitmap(colors, pixels, pixels, Bitmap.Config.ARGB_8888).asImageBitmap()
            }
        }
        Column(Modifier.fillMaxSize().background(Color.Black).clickable(
            role = Role.Button, onClickLabel = if (frames.size == 1) "Close" else "Next code"
        ) { if (frames.size == 1) close() else page = (page + 1) % frames.size },
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
            Text(if (frames.size > 1) "${page+1} of ${frames.size}" else "Scan", color = Color.White,
                fontSize = 12.sp, lineHeight = 14.sp, maxLines = 1)
            Box(Modifier.size(size)) {
                code?.let { Image(it, "QR for this entry", Modifier.fillMaxSize(), filterQuality = FilterQuality.None) }
            }
            Text(if (frames.size == 1) "Tap to close" else "Tap for next", color = Color.White,
                fontSize = 12.sp, lineHeight = 14.sp, maxLines = 1)
        }
    }
}
