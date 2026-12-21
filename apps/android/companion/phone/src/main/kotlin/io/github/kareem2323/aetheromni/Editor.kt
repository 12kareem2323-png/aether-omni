package io.github.kareem2323.aetheromni

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.*
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.focus.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.*
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import io.github.kareem2323.aetheromni.core.*
import java.time.LocalDate

@Composable
fun Editor(model: NotebookModel, catalog: Catalog, note: Note, files: Documents, dual: Boolean) {
    val p = palette
    var menu by remember(note.id) { mutableStateOf(false) }
    val scroll = rememberScrollState()
    val focus = LocalFocusManager.current
    val active = note.id == model.currentId
    val read = model.reading || note.removed
    val parts = remember(note.raw, note.assets.keys) { note.parts() }
    val cursor = model.selection
    val current = parts.getOrNull(cursor.part)?.value(note.body).orEmpty()
    val suggestion = if (model.titleActive || !cursor.range.collapsed) null else slash(current, cursor.range.start)
    Column(Modifier.fillMaxSize().background(p.canvas).imePadding()) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Glyph(if (dual) Icons.Rounded.Close else Icons.AutoMirrored.Rounded.ArrowBack, "Return to notes") { model.back() }
            val saving = note.id in catalog.pending
            val failed = note.id in catalog.failures
            val status = when {
                failed -> "Not saved"
                note.removed -> "Deleted"
                saving -> "Saving…"
                else -> "Saved"
            }
            Text(status, Modifier.weight(1f), color = if (failed) p.danger else p.dim,
                fontSize = 13.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (!note.removed) {
                Glyph(if (read) Icons.Rounded.Edit else Icons.AutoMirrored.Rounded.MenuBook,
                    if (read) "Edit note" else "Read note", active = read) {
                    focus.clearFocus()
                    model.reading = !model.reading
                }
                Glyph(Icons.Rounded.Hub, "Connections") {
                    focus.clearFocus()
                    model.placingLink = false
                    model.tray = Tray.Links
                }
                Glyph(Icons.Rounded.Checklist, "Page tasks") { focus.clearFocus(); model.tray = Tray.Tasks }
            }
            Box {
                Glyph(Icons.Rounded.MoreHoriz, "Note menu") { menu = true }
                DropdownMenu(menu, { menu = false }) {
                    if (!note.removed) {
                        Option("Move to folder", Icons.AutoMirrored.Rounded.DriveFileMove) {
                            menu = false
                            focus.clearFocus()
                            model.tray = Tray.Move
                        }
                        Option(if (note.pinned) "Unstar" else "Star", Icons.Rounded.StarOutline) {
                            menu = false
                            model.library.edit(note.id) { it.copy(pinned = !it.pinned) }
                        }
                    }
                    Option("Export note and drawings", Icons.Rounded.FolderZip) { menu = false; files.archive(note) }
                    Option("Export text only (.md)", Icons.Rounded.FileDownload) { menu = false; files.markdown(note) }
                    Option("Appearance", Icons.Rounded.Palette) { menu = false; model.tray = Tray.Appearance }
                    if (!note.removed) Option("Move to Deleted", Icons.Rounded.DeleteOutline) { menu = false; model.delete(note.id) }
                }
            }
        }
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(scroll).padding(horizontal = 22.dp),
            horizontalAlignment = Alignment.CenterHorizontally) {
            Column(Modifier.widthIn(max = 790.dp).fillMaxWidth()) {
                Spacer(Modifier.height(10.dp))
                if (note.folder.isNotEmpty()) NoteLocation(note, model)
                if (read) Text(note.displayTitle, fontSize = 29.sp, lineHeight = 35.sp, color = p.text, fontWeight = FontWeight.Bold)
                else TitleField(note, model)
                if (note.index.tasks.isNotEmpty()) {
                    Row(Modifier.fillMaxWidth().heightIn(min = 40.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Rounded.TaskAlt, null, Modifier.size(15.dp), tint = p.accent)
                        Spacer(Modifier.width(6.dp))
                        Text("${note.index.done} of ${note.index.tasks.size} tasks", color = p.accent, fontSize = 13.sp)
                        Spacer(Modifier.width(12.dp))
                        LinearProgressIndicator(progress = { note.index.done.toFloat()/note.index.tasks.size },
                            modifier = Modifier.width(72.dp).height(4.dp), color = p.accent, trackColor = p.control)
                    }
                } else Spacer(Modifier.height(12.dp))
                parts.forEachIndexed { i, part ->
                    val text = part.value(note.body)
                    key(note.id, i) {
                        if (read) {
                            if (text.isNotBlank()) Text(styled(text, p), color = p.text, fontSize = 17.sp, lineHeight = 26.sp,
                                modifier = Modifier.padding(vertical = 10.dp))
                        } else TextBlock(note, model, text, i, part.embed == null, active)
                        part.embed?.let {
                            Embedded(note, it, model, read)
                            Spacer(Modifier.height(12.dp))
                        }
                    }
                }
                Spacer(Modifier.height(60.dp))
            }
        }
        if (note.removed) {
            Pill("Restore note", Icons.Rounded.Restore, Modifier.padding(16.dp).fillMaxWidth(), primary = true) {
                model.library.edit(note.id) { it.copy(removed = false) }
                model.filter = Filter.Notes
            }
        } else if (!read) {
            if (model.lastEdit?.note?.id == note.id && model.lastEdit?.after == note.raw) {
                Row(Modifier.fillMaxWidth().background(p.card).padding(horizontal = 12.dp),verticalAlignment = Alignment.CenterVertically) {
                    Hint("Drawing removed", Modifier.weight(1f))
                    TextButton(onClick = {
                        model.undoUnlink()
                    }) { Text("Undo", color = p.accent) }
                }
            }
            ToolRow(suggestion) { action ->
                if (!active) return@ToolRow
                model.titleActive = false
                val live = model.library.state.value.get(note.id) ?: return@ToolRow
                val part = cursor.part.coerceIn(0,live.parts().lastIndex)
                val segment = live.parts()[part].value(live.body)
                val from = (suggestion?.start ?: cursor.range.min).coerceIn(0, segment.length)
                val to = cursor.range.max.coerceIn(from, segment.length)
                insert(action, live, part, from, to, model, command = suggestion != null)
            }
        }
    }
}

@Composable
private fun TitleField(note: Note, model: NotebookModel) {
    val p = palette
    val request = remember { FocusRequester() }
    var title by remember(note.id) { mutableStateOf(TextFieldValue(note.title)) }
    val value = if (title.text.trim() == note.title) title else TextFieldValue(note.title)
    BasicTextField(value, { next ->
        if (model.currentId == note.id && model.screen == Page.Note && !model.reading &&
            next.text.length <= maxOf(240, note.title.length)) {
            title = next
            model.library.edit(note.id) { current ->
                if (next.text == current.title) current else current.rename(next.text).takeIf(model::fits) ?: current
            }
        }
    }, Modifier.fillMaxWidth().focusRequester(request).onFocusChanged { if (it.isFocused) model.titleActive = true }
        .semantics { contentDescription = "Note title" }, textStyle = TextStyle(
        color = p.text, fontSize = 29.sp, fontWeight = FontWeight.Bold, letterSpacing = (-.5).sp
    ), singleLine = true, cursorBrush = SolidColor(p.accent),
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Next),
        keyboardActions = KeyboardActions(onNext = {
            model.requestTitle = false
            model.titleActive = false
            model.place(Selection())
        })) { inner ->
        Box(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
            if (value.text.isEmpty()) Text("Title", fontSize = 29.sp, fontWeight = FontWeight.Bold, color = p.dim)
            inner()
        }
    }
    LaunchedEffect(model.focusEvent, note.id) {
        if (model.currentId == note.id && model.requestTitle) {
            request.requestFocus()
            model.requestTitle = false
            model.focusEvent = 0
        }
    }
}

private class RichText(val p: Colours) : VisualTransformation {
    override fun filter(text: AnnotatedString) = TransformedText(styled(text.text,p), OffsetMapping.Identity)
}
private val styleTokens = Regex("""(?m)^#{1,3} .+$|^> .+$|\[\[[^\n\]]+]]|\*\*[^*\n]+\*\*|\[[xX ]]""")
private fun styled(text: String, p: Colours): AnnotatedString = buildAnnotatedString {
    append(text)
    for (match in styleTokens.findAll(text).take(800)) {
        val style = when {
            match.value.startsWith('#') -> SpanStyle(fontWeight = FontWeight.Bold, fontSize = 20.sp)
            match.value.startsWith('>') -> SpanStyle(fontStyle = FontStyle.Italic, color = p.dim)
            match.value.startsWith('*') -> SpanStyle(fontWeight = FontWeight.Bold)
            else -> SpanStyle(color = p.accent, fontWeight = FontWeight.Medium)
        }
        addStyle(style,match.range.first,match.range.last+1)
    }
}

@Composable
private fun TextBlock(note: Note, model: NotebookModel, text: String, index: Int, last: Boolean, active: Boolean) {
    val p = palette
    val request = remember { FocusRequester() }
    val keyboard = LocalSoftwareKeyboardController.current
    val selected = model.selection.part == index
    val sel = if (selected) model.selection.range else TextRange.Zero
    var field by remember { mutableStateOf(TextFieldValue(text,sel)) }
    val value = if (field.text == text) field else TextFieldValue(text,sel)
    val style = remember(p) { RichText(p) }
    BasicTextField(value, { next ->
        // Some IMEs send a final value when focus leaves. A slash command
        // may already have opened a new page or split this text part in two.
        if (!active || model.screen != Page.Note || model.currentId != note.id ||
            model.reading || model.tray != Tray.None) return@BasicTextField
        field = next
        model.titleActive = false
        model.lastEdit = null
        model.selection = Selection(index, next.selection)
        if (next.text == text) return@BasicTextField
        val live = model.library.state.value.get(note.id) ?: return@BasicTextField
        val part = live.parts().getOrNull(index) ?: return@BasicTextField
        if (live.removed || live.embeds.size != note.embeds.size) return@BasicTextField
        val fresh = live.editPart(part, next.text)
        if (!model.fits(fresh)) {
            field = value
            model.selection = Selection(index, value.selection)
            return@BasicTextField
        }
        val cursor = next.selection.start
        val command = if (cursor > 1 && next.selection.collapsed && next.text.length == text.length+1 &&
            next.text[cursor-1] == '\n') slash(next.text, cursor-1) else null
        val action = command?.options?.singleOrNull()?.takeIf { it.command.length == cursor - command.start - 2 }
        if (action != null) {
            if (action == Insert.Link) {
                model.library.save(fresh)
                model.selection = Selection(index, TextRange(command.start, cursor))
            }
            insert(action, fresh,index,command.start,cursor,model, command = true)
        } else model.library.save(fresh)
    }, Modifier.fillMaxWidth().heightIn(min = if (last) 170.dp else 38.dp)
        .focusRequester(request).onFocusChanged {
            if (it.isFocused && active) {
                model.titleActive = false
                if (!selected) model.selection = Selection(index,value.selection)
            }
        }.semantics { contentDescription = if (index == 0) "Note body" else "Text below drawing $index" },
        textStyle = TextStyle(color = p.text, fontSize = 17.sp, lineHeight = 26.sp),
        visualTransformation = style, cursorBrush = SolidColor(p.accent),
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, autoCorrectEnabled = true)
    ) { inner ->
        Box(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
            if (text.isEmpty()) Hint(when {
                !last -> "Write above the drawing"
                index > 0 -> "Continue below the drawing…"
                else -> "Start writing, or type / for tools"
            })
            inner()
        }
    }
    LaunchedEffect(model.focusEvent) {
        if (active && model.focusEvent > 0 && selected && !model.requestTitle && !model.titleActive &&
            model.screen == Page.Note && model.tray == Tray.None) {
            field = TextFieldValue(text, sel)
            request.requestFocus()
            keyboard?.show()
            model.focusEvent = 0
        }
    }
}

internal fun insert(action: Insert, note: Note, index: Int, from: Int, to: Int, model: NotebookModel,
                    command: Boolean = false) {
    if (model.screen != Page.Note || note.id != model.currentId || note.removed) return
    val segment = note.parts().getOrNull(index)?.value(note.body) ?: return
    if (from !in 0..to || to > segment.length) return
    val selected = if (command) "" else segment.substring(from, to)
    val gap = if (from > 0 && segment[from - 1] != '\n') "\n" else ""
    when (action) {
        Insert.Board -> {
            val board = model.blankBoard("Sketch · " + note.displayTitle.take(60).dropLastWhile(Char::isHighSurrogate))
            val change = note.insertBoard(index,if (command) from else to,to,board)
            if (change.note.embeds.any { it.path == board.path } && model.fits(change.note)) {
                model.accept(change,false)
                model.draw(board.path)
            } else model.message("Insert a whiteboard outside a code block.")
        }
        Insert.Link -> {
            model.selection = Selection(index, TextRange(if (command) from else to,to))
            model.placingLink = true
            model.tray = Tray.Links
        }
        else -> {
            val value = when (action) {
                Insert.Task -> gap + "- [ ] " + selected
                Insert.Heading -> gap + "## " + selected
                Insert.Bullet -> gap + "- " + selected
                Insert.Quote -> gap + "> " + selected
                Insert.Bold -> "**$selected**"
                Insert.Today -> selected + LocalDate.now().toString()
                Insert.Divider -> gap + "---\n" + selected
                Insert.Code -> "\u0060$selected\u0060"
            }
            val inside = when (action) { Insert.Bold -> 2; Insert.Code -> 1; else -> 0 }
            model.accept(note.replace(index,from,to,value,value.length-inside))
        }
    }
}

internal val tools = listOf(
    Triple(Insert.Board,"Whiteboard",Icons.Rounded.Gesture),
    Triple(Insert.Task,"Checklist",Icons.Rounded.Checklist),
    Triple(Insert.Heading,"Heading",Icons.Rounded.Title),
    Triple(Insert.Bullet,"Bullet list",Icons.AutoMirrored.Rounded.FormatListBulleted),
    Triple(Insert.Bold,"Bold",Icons.Rounded.FormatBold),
    Triple(Insert.Link,"Link a note",Icons.Rounded.Link),
    Triple(Insert.Today,"Today",Icons.Rounded.Today),
    Triple(Insert.Quote,"Quote",Icons.Rounded.FormatQuote),
    Triple(Insert.Code,"Code",Icons.Rounded.Code),
    Triple(Insert.Divider,"Divider",Icons.Rounded.HorizontalRule)
)

@Composable
private fun ToolRow(suggestion: Slash?, onChoose: (Insert) -> Unit) {
    val p = palette
    val scroll = rememberScrollState()
    LaunchedEffect(suggestion != null) { scroll.scrollTo(0) }
    Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 8.dp).surface(p, p.control, CircleShape)
        .horizontalScroll(scroll).padding(horizontal = 6.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center) {
        for ((action, label, icon) in tools) {
            if (suggestion == null) Glyph(icon, label, tint = if (action == Insert.Board) p.accent else p.text) { onChoose(action) }
            else if (action in suggestion.options) Pill("/" + action.command, icon) { onChoose(action) }
        }
    }
}
