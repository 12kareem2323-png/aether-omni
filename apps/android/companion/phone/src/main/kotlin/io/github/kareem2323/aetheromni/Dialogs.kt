package io.github.kareem2323.aetheromni

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.*
import io.github.kareem2323.aetheromni.core.*
import java.time.LocalDate
import kotlinx.coroutines.*

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Dialogs(model: NotebookModel, state: Catalog) {
    val p = palette
    val note = state.get(model.currentId)
    fun close() { model.tray = Tray.None }
    when (model.tray) {
        Tray.None -> Unit
        Tray.Folders -> FolderChooser(model, state, null)
        Tray.Move -> if (note != null) FolderChooser(model, state, note)
        Tray.Class -> {
            var name by rememberSaveable { mutableStateOf("") }
            fun create() {
                close()
                model.new(classNote(name.trim().ifBlank { "Class · ${LocalDate.now()}" }), true, "## Key ideas\n\n".length)
            }
            AlertDialog(onDismissRequest = ::close, title = { Text("Quick Class") },
                text = { Column(Modifier.verticalScroll(rememberScrollState())) {
                    Hint("Start with space for key ideas, questions and tasks.")
                    model.folder?.takeIf { it.isNotEmpty() }?.let { Hint("In $it") }
                    Spacer(Modifier.height(14.dp))
                    OutlinedTextField(name, { name = it.take(140) }, Modifier.fillMaxWidth(), singleLine = true,
                        label = { Text("Class title") }, placeholder = { Text("Beam deflection") },
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done), keyboardActions = KeyboardActions(onDone = { create() }),
                        colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = p.accent,
                            cursorColor = p.accent, focusedLabelColor = p.accent))
                } },
                confirmButton = { Pill("Start", null, primary = true) { create() } },
                dismissButton = { TextButton(onClick = ::close) { Text("Cancel", color = p.accent) } })
        }
        Tray.Unlink -> AlertDialog(onDismissRequest = ::close, title = { Text("Remove drawing?") },
            text = { Text("This removes the link from this note. Other notes stay unchanged.") },
            confirmButton = { TextButton(onClick = {
                val embed = model.toUnlink
                if (note != null && embed in note.embeds) {
                    val result = note.unlink(checkNotNull(embed))
                    model.accept(result, false)
                    model.lastEdit = RemovedLink(note, result.note.raw, result.part, result.caret)
                }
                close()
            }) { Text("Remove",color = p.danger) } },
            dismissButton = { TextButton(onClick = ::close) { Text("Cancel",color = p.accent) } })
        else -> ModalBottomSheet(onDismissRequest = ::close, containerColor = p.card, contentColor = p.text,
            sheetState = rememberBottomSheetState(
                initialValue = SheetValue.Hidden,
                enabledValues = setOf(SheetValue.Hidden, SheetValue.Expanded)
            )) {
            Column(Modifier.fillMaxWidth().navigationBarsPadding().imePadding().padding(horizontal = 20.dp)) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    SectionTitle(when (model.tray) {
                        Tray.Appearance -> "Appearance"
                        Tray.Privacy -> "Privacy policy"
                        Tray.Tasks -> "Page tasks"
                        Tray.Links -> if (model.placingLink) "Link a note" else "Connections"
                        else -> "Aether"
                    }, Modifier.weight(1f))
                    Glyph(Icons.Rounded.Close,"Close") { close() }
                }
                when (model.tray) {
                    Tray.Appearance -> Appearance(model)
                    Tray.Privacy -> PrivacyPolicy()
                    Tray.Tasks -> if (note != null) Tasks(model,note)
                    Tray.Links -> if (note != null) Links(model,note,state.notes)
                    else -> Unit
                }
            }
        }
    }
}

@Composable
private fun Tasks(model: NotebookModel, n: Note) {
    if (n.index.tasks.isEmpty()) Hint("No checkboxes on this page yet.")
    LazyColumn(Modifier.heightIn(max = 320.dp)) {
        items(n.index.tasks) { TaskRow(n,it,model) }
    }
    if (!n.removed) Pill("Add a task", Icons.Rounded.AddTask, Modifier.fillMaxWidth().padding(vertical = 16.dp),
        primary = true) {
        model.tray = Tray.None
        model.reading = false
        val parts = n.parts()
        val end = parts.last().value(n.body).length
        insert(Insert.Task,n,parts.lastIndex,end,end,model)
    }
}

@Composable
private fun Links(model: NotebookModel, n: Note, all: List<Note>) {
    val p = palette
    val placing = model.placingLink
    var compare by remember(n.id) { mutableStateOf(false) }
    if (hasTopics && compare) {
        RelatedIdeas(model, n, all) { compare = false }
        return
    }
    var search by rememberSaveable { mutableStateOf("") }
    val related by produceState<List<Connection>?>(null, n.raw, all) {
        value = withContext(Dispatchers.Default) { connections(n,all) }
    }
    val titles = remember(all) { all.filterNot { it.removed }.groupingBy { normalized(it.title) }.eachCount() }
    val available = remember(all, search, n.id) { all.filter {
        it.id != n.id && !it.removed && normalized(it.displayTitle).contains(normalized(search))
    } }
    if (placing) OutlinedTextField(search, { search = it }, singleLine = true, modifier = Modifier.fillMaxWidth(),
        placeholder = { Text("Find a title") },
        colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = p.accent,cursorColor = p.accent))
    else Hint("See the links you wrote and other pages with words in common.", Modifier.padding(bottom = 10.dp))
    LazyColumn(Modifier.fillMaxWidth().heightIn(max = 410.dp), contentPadding = PaddingValues(bottom = 20.dp)) {
        if (placing) {
            if (available.isEmpty()) item { Hint("No other notes match.",Modifier.padding(vertical = 16.dp)) }
            items(available, key = { it.id }) { other ->
                val allowed = other.hasLinkTitle() && titles[normalized(other.title)] == 1
                Column(Modifier.fillMaxWidth().clickable(enabled = allowed) {
                    val position = model.selection
                    val link = "[[${other.title}]]"
                    val part = n.parts().getOrNull(position.part) ?: return@clickable
                    val from = position.range.min.coerceAtMost(part.end - part.start)
                    val to = position.range.max.coerceIn(from,part.end-part.start)
                    val gap = if (part.value(n.body).substring(from,to).endsWith('\n')) "\n" else ""
                    model.tray = Tray.None
                    model.accept(n.replace(position.part,from,to,link+gap))
                }.padding(vertical = 14.dp)) {
                    SectionTitle(other.displayTitle)
                    if (!allowed) Hint("Give this note a unique title without brackets, # or |.")
                }
            }
        } else {
            if (hasTopics) item {
                Pill("Find related ideas", Icons.Rounded.AutoAwesome,
                    Modifier.fillMaxWidth().padding(bottom = 6.dp), primary = true) { compare = true }
                Hint("Compare passages with MiniLM on this device.", Modifier.padding(bottom = 12.dp))
            }
            if (related == null) item { Hint("Looking through notes…") }
            else if (related.isNullOrEmpty()) item { Hint("No connections yet. Link another note or compare two pages on a topic.") }
            items(related.orEmpty(),key = { it.note.id }) { c ->
                Column(Modifier.fillMaxWidth().clickable { model.open(c.note,true) }.padding(vertical = 10.dp)) {
                    SectionTitle(c.note.displayTitle)
                    Hint(when {
                        c.incoming && c.outgoing -> "Linked both ways"
                        c.incoming -> "Links to this note"
                        c.outgoing -> "Linked from this note"
                        else -> "Shared words · " + c.common.take(4).joinToString()
                    })
                    Hint(c.note.index.excerpt, lines = 2)
                }
            }
            item { Pill("Link a note", Icons.Rounded.Link,Modifier.fillMaxWidth().padding(vertical = 10.dp)) {
                model.reading = false
                model.placingLink = true
            } }
        }
    }
}

@Composable
private fun Appearance(model: NotebookModel) {
    val p = palette
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(bottom = 24.dp)) {
        Row(Modifier.fillMaxWidth().padding(vertical = 14.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            for (style in listOf(blueHour,stickerBook)) {
                val chosen = model.sticker == style.sticker
                Column(Modifier.weight(1f).surface(style, style.canvas).then(if (chosen)
                    Modifier.border(2.dp,p.accent,style.corner) else Modifier)
                    .semantics { selected = chosen }.clickable { model.theme(style.sticker) }.padding(8.dp)) {
                    Image(painterResource(if (style.sticker) R.drawable.ribbon else R.drawable.blue_hour),
                        null, Modifier.fillMaxWidth().height(70.dp).surface(style,style.canvas),
                        contentScale = if (style.sticker) ContentScale.Fit else ContentScale.Crop)
                    Text(if (style.sticker) "Sticker Book" else "Blue Hour", Modifier.padding(6.dp),
                        fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = style.text)
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).padding(end = 12.dp)) {
                SectionTitle("Motion")
                Hint("Animate page changes and the Beam Lab demonstration.")
            }
            Switch(model.motion, model::animate, Modifier.semantics { contentDescription = "Motion" })
        }
        Spacer(Modifier.height(18.dp))
        Hint("Notes live on this device. Export a ZIP before uninstalling or moving to another device.")
        NotesRoleSetting()
    }
}
