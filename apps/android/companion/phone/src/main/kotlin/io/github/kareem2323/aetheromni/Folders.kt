package io.github.kareem2323.aetheromni

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import io.github.kareem2323.aetheromni.core.*

@Composable
fun FolderHeader(name: String, scoped: Boolean, count: Int, choose: () -> Unit) {
    val p = palette
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp)
        .clickable(role = Role.Button, onClickLabel = "Choose folder", onClick = choose)
        .semantics { contentDescription = "Choose folder" },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        if (scoped) Icon(Icons.Rounded.FolderOpen, null, tint = p.accent, modifier = Modifier.size(20.dp))
        Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(name, Modifier.weight(1f, fill = false), color = p.text, fontSize = 17.sp, fontWeight = FontWeight.SemiBold,
                maxLines = 1, overflow = TextOverflow.Ellipsis)
            Icon(Icons.Rounded.ExpandMore, null, tint = p.dim, modifier = Modifier.size(19.dp))
        }
        Hint(count.toString())
    }
}

@Composable
fun NoteLocation(note: Note, model: NotebookModel) {
    val p = palette
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(enabled = !note.removed,
        onClickLabel = "Move to folder", role = Role.Button) { model.tray = Tray.Move },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(Icons.Rounded.FolderOpen, null, tint = p.accent, modifier = Modifier.size(17.dp))
        Text(note.folder, Modifier.weight(1f, fill = false), fontSize = 14.sp, lineHeight = 18.sp,
            color = p.accent, maxLines = 2, overflow = TextOverflow.Ellipsis)
        if (!note.removed) Icon(Icons.Rounded.ExpandMore, null, tint = p.accent, modifier = Modifier.size(17.dp))
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FolderChooser(model: NotebookModel, catalog: Catalog, note: Note?) {
    val p = palette
    val move = note != null
    val deleted = !move && model.filter == Filter.Bin
    val active = note?.folder ?: model.folder
    val counts = remember(catalog.notes, deleted) { Folders.counts(catalog.notes, deleted) }
    var entering by rememberSaveable { mutableStateOf(false) }
    var path by rememberSaveable { mutableStateOf("") }
    val clean = Folders.clean(path)
    fun close() { model.tray = Tray.None }
    fun choose(folder: String?) = model.chooseFolder(folder, move)
    if (entering) {
        fun apply() { if (!clean.isNullOrEmpty()) choose(clean) }
        AlertDialog(onDismissRequest = { entering = false },
            title = { Text(if (move) "Move to a folder" else "New folder") },
            text = {
                Column(Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    OutlinedTextField(path, { if (it.length <= 160) path = it }, Modifier.fillMaxWidth(),
                        singleLine = true, label = { Text("Folder name") },
                        placeholder = { Text("Physics/Forces") },
                        isError = clean == null,
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { apply() }),
                        colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = p.accent,
                            cursorColor = p.accent, focusedLabelColor = p.accent))
                    if (clean == null) Text("Use short names separated by one slash. Skip hidden or reserved names.", color = p.danger)
                    else Hint("Use a slash for subfolders, like Physics/Forces.")
                    if (!move) Hint("The folder stays in your list once you add a note.")
                }
            },
            confirmButton = { Pill(if (move) "Move" else "Open", null, primary = true, enabled = !clean.isNullOrBlank()) { apply() } },
            dismissButton = { TextButton(onClick = { entering = false }) { Text("Back", color = p.accent) } })
        return
    }
    ModalBottomSheet(onDismissRequest = ::close, containerColor = p.card, contentColor = p.text,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = 20.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                SectionTitle(if (move) "Move to folder" else "Folders", Modifier.weight(1f))
                Glyph(Icons.Rounded.Close, "Close") { close() }
            }
            val paths = buildList<String?> {
                if (!move) add(null)
                add("")
                if (!active.isNullOrBlank() && active !in counts) add(active)
                addAll(counts.keys.filter(String::isNotEmpty))
            }
            LazyColumn(Modifier.fillMaxWidth().heightIn(max = 460.dp).semantics { contentDescription = "Folder list" },
                contentPadding = PaddingValues(top = 8.dp, bottom = 20.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                if (!deleted) item {
                    Pill("New folder", Icons.Rounded.CreateNewFolder, Modifier.fillMaxWidth(), primary = true) {
                        entering = true
                    }
                }
                items(paths) { folder ->
                    val selected = folder == active
                    val label = folder?.ifEmpty { "Unfiled" } ?: "All folders"
                    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp)
                        .surface(p, if (selected) p.highlight else p.card)
                        .clickable(role = Role.Button) { choose(folder) }
                        .semantics { this.selected = selected }
                        .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(when (folder) {
                            null -> Icons.Rounded.LibraryBooks
                            "" -> Icons.Rounded.Inbox
                            else -> Icons.Rounded.Folder
                        }, null, Modifier.size(20.dp), tint = if (selected) p.accent else p.dim)
                        Text(label, Modifier.weight(1f), color = p.text, fontSize = 16.sp)
                        if (folder != null) Hint((counts[folder] ?: 0).toString())
                        if (selected) Icon(Icons.Rounded.Check, null, Modifier.size(19.dp), tint = p.accent)
                    }
                }
            }
        }
    }
}
