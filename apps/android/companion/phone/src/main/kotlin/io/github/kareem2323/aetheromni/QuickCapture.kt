package io.github.kareem2323.aetheromni

import android.content.Intent
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import io.github.kareem2323.aetheromni.core.*

data class SharedText(val title: String, val text: String)

/** Only accept a text value for review. Never dereference streams, external
 * URIs, nested intents or markup supplied by the sending application. */
internal fun NotebookModel.receive(intent: Intent) {
    when (intent.action) {
        Intent.ACTION_SEND -> {
            val share = runCatching {
                require(intent.type == "text/plain")
                val body = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString().orEmpty()
                require(body.length <= 120_000 && body.isNotBlank() && '\u0000' !in body)
                body.encodeToByteArray(throwOnInvalidSequence = true)
                val title = intent.getStringExtra(Intent.EXTRA_SUBJECT).orEmpty().lineSequence()
                    .first().take(120).dropLastWhile(Char::isHighSurrogate).trim()
                SharedText(title, body)
            }.getOrNull()
            if (share == null) message("Share plain text or a link of up to 120,000 characters.")
            else {
                tray = Tray.None
                incoming = share
            }
        }
        "io.github.kareem2323.aetheromni.CLASS" -> tray = Tray.Class
        "io.github.kareem2323.aetheromni.BEAM" -> { tray = Tray.None; screen = Page.Lab }
        "io.github.kareem2323.aetheromni.RECEIVE" -> { tray = Tray.None; scan() }
    }
}

@Composable
fun ReviewShare(model: NotebookModel, share: SharedText) {
    var name by rememberSaveable(share.title, share.text) { mutableStateOf(share.title) }
    val p = palette
    AlertDialog(
        onDismissRequest = { model.incoming = null },
        title = { Text("Save to Aether") },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                OutlinedTextField(name, { name = it.take(120).dropLastWhile(Char::isHighSurrogate) },
                    label = { Text("Note title") }, placeholder = { Text("Shared note") },
                    singleLine = true, modifier = Modifier.fillMaxWidth(),
                    colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = p.accent, cursorColor = p.accent,
                        focusedLabelColor = p.accent))
                Text(share.text.take(1400).dropLastWhile(Char::isHighSurrogate), color = p.text, fontSize = 16.sp)
                if (share.text.length > 1400) Hint("Preview of ${share.text.length} characters. The note will include the full text.")
                Hint("This saves a copy on this device.")
                model.folder?.takeIf { it.isNotEmpty() }?.let { Hint("In $it") }
            }
        },
        confirmButton = { Pill("Create note", null, primary = true) {
            if (model.incoming === share) {
                model.incoming = null
                model.new(blankNote(name.trim().ifBlank { "Shared note" }, share.text))
            }
        } },
        dismissButton = { TextButton(onClick = { model.incoming = null }) { Text("Cancel", color = p.accent) } }
    )
}
