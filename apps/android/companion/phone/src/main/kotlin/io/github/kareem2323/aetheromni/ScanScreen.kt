package io.github.kareem2323.aetheromni

import android.Manifest
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.Size
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.*
import androidx.camera.core.*
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.*
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.zxing.*
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import io.github.kareem2323.aetheromni.core.WristEntry
import kotlinx.coroutines.*
import java.io.InputStream
import java.util.concurrent.Executors

private fun decode(source: LuminanceSource): String? = try {
    QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source))).text
} catch (_: ReaderException) { null }

internal fun screenshot(open: () -> InputStream?): String? {
    val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    open()?.use { BitmapFactory.decodeStream(it, null, opts) }
    if (opts.outWidth !in 1..32000 || opts.outHeight !in 1..32000) return null
    opts.inJustDecodeBounds = false
    opts.inSampleSize = 1
    while (maxOf(opts.outHeight, opts.outWidth) / opts.inSampleSize > 1500) opts.inSampleSize *= 2
    val bitmap = open()?.use { BitmapFactory.decodeStream(it, null, opts) } ?: return null
    try {
        val pixels = IntArray(bitmap.width * bitmap.height)
        bitmap.getPixels(pixels,0,bitmap.width,0,0,bitmap.width,bitmap.height)
        return decode(RGBLuminanceSource(bitmap.width,bitmap.height,pixels))
    } finally { bitmap.recycle() }
}

@Composable
fun ScanScreen(model: NotebookModel) {
    val ctx = LocalContext.current
    val scope = rememberCoroutineScope()
    val p = palette
    var camera by remember { mutableStateOf(false) }
    var reading by remember { mutableStateOf(false) }
    val permission = rememberLauncherForActivityResult(RequestPermission()) { granted ->
        camera = granted
        if (!granted) model.scanMessage = "Camera off. You can choose a screenshot instead."
    }
    val pick = rememberLauncherForActivityResult(OpenDocument()) { uri: Uri? ->
        if (uri == null) return@rememberLauncherForActivityResult
        reading = true
        scope.launch {
            try {
                val code = withContext(Dispatchers.IO) { screenshot { ctx.contentResolver.openInputStream(uri) } }
                if (code == null) model.scanMessage = "No code found. Choose a clear picture of the watch."
                else model.onCode(code)
            } catch (cancel: CancellationException) { throw cancel }
            catch (_: Exception) { model.scanMessage = "Couldn’t read the selected picture." }
            finally { reading = false }
        }
    }
    val entry = remember(model.scan) { if (model.scan.complete) model.scan.entry() else null }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(18.dp),
        horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.widthIn(max = 460.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Glyph(Icons.AutoMirrored.Rounded.ArrowBack, "Back") { model.back() }
                SectionTitle("From your watch")
            }
            if (entry != null) {
                Hint("Review this copy before adding it to your notes.")
                Column(Modifier.fillMaxWidth().surface(p).padding(20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Hint(when (entry.kind) {
                        WristEntry.Kind.NOTE -> "Note"
                        WristEntry.Kind.TASK -> "Task"
                        WristEntry.Kind.DONE -> "Completed task"
                    })
                    Text(entry.text, color = p.text, fontSize = 20.sp, lineHeight = 28.sp)
                }
                Pill("Add to notebook", Icons.Rounded.Add, Modifier.fillMaxWidth(), primary = true) {
                    model.acceptEntry(entry)
                }
                Pill("Cancel", null, modifier = Modifier.fillMaxWidth()) { model.back() }
            } else {
                Hint("On your watch, open a note or task and tap Show QR. Anyone who scans it can read the text.")
                Hint("Aether uses the camera only to read the code on this device. It doesn’t save images. You can choose a screenshot instead.")
                if (camera) {
                    CameraPane(model::onCode) {
                        camera = false
                        model.scanMessage = "Camera unavailable. Choose a picture of the code."
                    }
                    TextButton(onClick = { camera = false }) { Text("Stop camera", color = p.accent) }
                } else Pill("Scan watch", Icons.Rounded.QrCodeScanner, Modifier.fillMaxWidth(), primary = true) {
                    model.scanMessage = ""
                    if (ContextCompat.checkSelfPermission(ctx,Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED)
                        camera = true else permission.launch(Manifest.permission.CAMERA)
                }
                if (model.scan.count > 0) {
                    SectionTitle("${model.scan.parts.size} of ${model.scan.count} codes")
                    Hint("Tap the code on your watch to see the next one.")
                    TextButton(onClick = { model.scan() }) { Text("Start again", color = p.accent) }
                }
                if (model.scanMessage.isNotEmpty()) Text(model.scanMessage,color = p.danger)
                Pill(if (reading) "Reading…" else "Choose QR image", Icons.Rounded.Image, Modifier.fillMaxWidth(), enabled = !reading) {
                    camera = false
                    pick.launch(arrayOf("image/*"))
                }
                Hint("This sends one copy. Later changes on either device stay on that device.")
            }
        }
    }
}

@Composable
private fun CameraPane(found: (String) -> Unit, unavailable: () -> Unit) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    val viewer = remember(context) { PreviewView(context).apply { implementationMode = PreviewView.ImplementationMode.COMPATIBLE } }
    val ready by rememberUpdatedState(found)
    val failed by rememberUpdatedState(unavailable)
    AndroidView(factory = { viewer }, modifier = Modifier.fillMaxWidth().aspectRatio(1f).clip(palette.corner))
    DisposableEffect(viewer, owner) {
        val main = ContextCompat.getMainExecutor(context)
        val executor = Executors.newSingleThreadExecutor()
        val provider = ProcessCameraProvider.getInstance(context)
        val preview = Preview.Builder().build().also { it.surfaceProvider = viewer.surfaceProvider }
        val analysis = ImageAnalysis.Builder().setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .setResolutionSelector(ResolutionSelector.Builder().setResolutionStrategy(
                ResolutionStrategy(Size(960,720),ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER)).build())
            .build()
        var disposed = false
        var camera: ProcessCameraProvider? = null
        var lastRead = 0L
        analysis.setAnalyzer(executor) { image ->
            try {
                val now = android.os.SystemClock.elapsedRealtime()
                if (now - lastRead < 180) return@setAnalyzer
                lastRead = now
                val plane = image.planes.first()
                val stride = plane.rowStride
                if (plane.pixelStride != 1 || stride < image.width) return@setAnalyzer
                val bytes = ByteArray(plane.buffer.remaining())
                plane.buffer.get(bytes)
                if (bytes.size < (image.height - 1) * stride + image.width) return@setAnalyzer
                val source = PlanarYUVLuminanceSource(bytes, stride, image.height,0,0,image.width,image.height,false)
                decode(source)?.let { code -> main.execute { if (!disposed) ready(code) } }
            } catch (_: Exception) {
                main.execute { if (!disposed) failed() }
            } finally { image.close() }
        }
        provider.addListener({
            if (!disposed) try {
                camera = provider.get().also { it.bindToLifecycle(owner, CameraSelector.DEFAULT_BACK_CAMERA, preview, analysis) }
            } catch (_: Exception) { failed() }
        }, main)
        onDispose {
            disposed = true
            analysis.clearAnalyzer()
            camera?.unbind(preview,analysis)
            executor.shutdownNow()
        }
    }
}
