package io.github.kareem2323.aetheromni

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.*
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.*
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import io.github.kareem2323.aetheromni.core.*
import kotlinx.coroutines.*
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle

@Composable
fun LibraryScreen(model: NotebookModel, catalog: Catalog, files: Documents, dual: Boolean) {
    val p = palette
    val filter = model.filter
    val query = model.query
    val folder = model.folder
    val visible by produceState<List<Note>?>(null, catalog.notes, filter, query, folder) {
        value = withContext(Dispatchers.Default) {
            val terms = Index.searchTerms(query)
            catalog.notes.filter {
                ensureActive()
                it.removed == (filter == Filter.Bin) &&
                    Folders.contains(folder, it.folder) &&
                    (terms.isEmpty() || it.index.matches(terms)) &&
                    when (filter) {
                        Filter.Tasks -> it.index.tasks.isNotEmpty()
                        Filter.Drawings -> it.embeds.isNotEmpty()
                        else -> true
                    }
            }.onEach { it.index }.sortedByDescending { it.pinned }
        }
    }
    val list = rememberLazyListState()
    val keyboard = LocalSoftwareKeyboardController.current
    val focus = LocalFocusManager.current
    var menu by remember { mutableStateOf(false) }
    LaunchedEffect(filter, query, folder) { list.scrollToItem(0) }
    val notes = visible.orEmpty()
    val noNotes = catalog.notes.none { !it.removed }
    val ready = visible != null
    val owner = LocalLifecycleOwner.current
    val minute by produceState(System.currentTimeMillis() / 60_000, owner) {
        owner.lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            while (isActive) {
                val now = System.currentTimeMillis()
                value = now / 60_000
                delay(60_000 - now % 60_000)
            }
        }
    }
    BoxWithConstraints(Modifier.fillMaxSize().background(p.canvas).imePadding()) {
        val libraryWidth = maxWidth
        val compact = maxHeight < 415.dp
        val edge = if (maxWidth < 355.dp) 13.dp else 20.dp
        val motion = moving
        Column(Modifier.fillMaxSize()) {
            Row(Modifier.fillMaxWidth().padding(start = edge, end = 8.dp, top = if (compact) 0.dp else 8.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Image(painterResource(R.drawable.aether), null, Modifier.size(34.dp))
                Spacer(Modifier.width(8.dp))
                Text("Aether", Modifier.weight(1f), color = p.text,
                    fontSize = if (libraryWidth < 330.dp) 23.sp else 28.sp,
                    fontWeight = if (p.sticker) FontWeight.ExtraBold else FontWeight.SemiBold,
                    letterSpacing = (-.6).sp, maxLines = 1)
                if (compact) Glyph(Icons.Rounded.Add, "New note") { model.new(blankNote(), true) }
                else if (libraryWidth > 290.dp) Glyph(Icons.Rounded.QrCodeScanner, "Receive from watch") { model.scan() }
                Box {
                    Glyph(Icons.Rounded.MoreHoriz, "Library menu") { menu = true }
                    DropdownMenu(menu, { menu = false }) {
                        Option("New note", Icons.Rounded.EditNote) { menu = false; model.new(blankNote(), true) }
                        Option("Quick Class", Icons.Rounded.School) { menu = false; model.tray = Tray.Class }
                        Option("Beam Lab", Icons.Rounded.Architecture) { menu = false; model.screen = Page.Lab }
                        Option("New drawing", Icons.Rounded.Gesture) { menu = false; model.newBoard() }
                        Option("Folders", Icons.Rounded.FolderOpen) { menu = false; focus.clearFocus(); model.tray = Tray.Folders }
                        if (folder != null && catalog.notes.any { !it.removed && Folders.contains(folder, it.folder) }) {
                            Option("Export this folder", Icons.Rounded.FolderZip) { menu = false; files.subject(folder) }
                        }
                        Option("Import Markdown or ZIP", Icons.Rounded.FileOpen) { menu = false; files.open() }
                        if (!noNotes) Option("Export active notes", Icons.Rounded.FileDownload) { menu = false; files.archive(null) }
                        Option("Receive from watch", Icons.Rounded.Watch) { menu = false; model.scan() }
                        Option("Appearance", Icons.Rounded.Palette) { menu = false; model.tray = Tray.Appearance }
                        Option("Privacy policy", Icons.Rounded.PrivacyTip) { menu = false; model.tray = Tray.Privacy }
                    }
                }
            }
            Row(Modifier.padding(horizontal = edge, vertical = if (compact) 3.dp else 12.dp)
                .heightIn(min = 48.dp).surface(p, p.control, CircleShape).padding(start = 15.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Search, null, Modifier.size(20.dp), tint = p.dim)
                Spacer(Modifier.width(9.dp))
                BasicTextField(
                    query, { model.query = it.take(200) }, Modifier.weight(1f).semantics { contentDescription = "Search notes" },
                    textStyle = TextStyle(color = p.text, fontSize = 16.sp), cursorBrush = SolidColor(p.accent),
                    singleLine = true, keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                    keyboardActions = KeyboardActions(onSearch = { keyboard?.hide() })
                ) { inner ->
                    Box(Modifier.padding(vertical = 12.dp)) {
                        if (query.isEmpty()) Hint("Search notes and tasks", lines = 1)
                        inner()
                    }
                }
                if (query.isNotEmpty()) Glyph(Icons.Rounded.Close, "Clear search") {
                    model.query = ""
                    focus.clearFocus()
                } else Spacer(Modifier.width(14.dp))
            }
            Filters(model, edge)
            LazyColumn(state = list, modifier = Modifier.fillMaxSize(), contentPadding = PaddingValues(
                start = edge, end = edge, top = 10.dp, bottom = if (compact) 66.dp else 105.dp
            ), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (!compact && filter == Filter.Notes && query.isBlank()) {
                    item(key = "banner") { StartClass(model) }
                }
                if (catalog.unreadable > 0) item {
                    Hint("Some files couldn’t open and have been kept on this device.")
                }
                if (ready && (notes.isNotEmpty() || folder != null)) item(key = "label") {
                    val name = when {
                        folder != null -> folder.ifBlank { "Unfiled" }
                        query.isNotBlank() -> "Search results"
                        filter == Filter.Notes -> "Your notes"
                        filter == Filter.Tasks -> "Tasks by note"
                        else -> filter.label
                    }
                    FolderHeader(name, folder != null, notes.size) {
                        focus.clearFocus()
                        model.tray = Tray.Folders
                    }
                }
                if (ready && notes.isEmpty()) item {
                    Column(Modifier.fillMaxWidth().padding(top = if (compact) 2.dp else 14.dp),
                        horizontalAlignment = Alignment.CenterHorizontally) {
                        val emptyStart = noNotes && query.isBlank() && filter == Filter.Notes
                        SectionTitle(when {
                            query.isNotBlank() -> "No matching notes"
                            filter == Filter.Tasks -> "No tasks yet"
                            filter == Filter.Drawings -> "No drawings yet"
                            filter == Filter.Bin -> "No deleted notes"
                            folder != null -> "No notes in this folder"
                            else -> "Your notebook"
                        })
                        Spacer(Modifier.height(8.dp))
                        Text(when {
                            query.isNotBlank() -> "Try a different word or choose another filter."
                            filter == Filter.Bin -> "Deleted pages stay here until you restore them."
                            filter == Filter.Tasks -> "Add a checkbox in a note to see it here."
                            filter == Filter.Drawings -> "Type /whiteboard on a new line or start a sketch."
                            folder != null -> "Create a note here or tap the folder above to switch."
                            else -> "Write a note, sketch an idea or bring in a Markdown file."
                        }, Modifier.widthIn(max = 270.dp), color = p.dim, fontSize = 15.sp,
                            lineHeight = 21.sp, textAlign = TextAlign.Center)
                        if (emptyStart) {
                            Spacer(Modifier.height(20.dp))
                            Pill("New note", Icons.Rounded.EditNote, primary = true) { model.new(blankNote(), true) }
                            TextButton(onClick = files.open, modifier = Modifier.heightIn(min = 48.dp)) {
                                Icon(Icons.Rounded.FileOpen, null, Modifier.size(18.dp), tint = p.accent)
                                Spacer(Modifier.width(8.dp))
                                Text("Import Markdown or ZIP", color = p.accent)
                            }
                        }
                    }
                }
                items(notes, key = { it.id }) { note ->
                    val selected = dual && note.id == model.currentId && model.screen == Page.Note
                    NoteCard(model, note, selected, filter == Filter.Tasks, minute,
                        if (motion) Modifier.animateItem(fadeInSpec = tween(130), placementSpec = spring(stiffness = 460f),
                            fadeOutSpec = tween(100)) else Modifier)
                }
            }
        }
        if (!compact && filter != Filter.Bin && !(noNotes && filter == Filter.Notes && query.isBlank())) {
            val title = when (filter) {
                Filter.Tasks -> "New task"
                Filter.Drawings -> "New sketch"
                else -> "New note"
            }
            Pill(title, Icons.Rounded.Add, Modifier.align(Alignment.BottomEnd).padding(end = edge, bottom = 16.dp),
                primary = true) {
                when (filter) {
                    Filter.Tasks -> model.new(blankNote("Tasks", "- [ ] "), focus = true, caret = 6)
                    Filter.Drawings -> model.newBoard()
                    else -> model.new(blankNote(), true)
                }
            }
        }
    }
}

@Composable
private fun Filters(model: NotebookModel, edge: Dp) {
    val p = palette
    BoxWithConstraints(Modifier.fillMaxWidth().padding(horizontal = edge).surface(p, p.card, CircleShape)
        .padding(3.dp)) {
        val index = model.filter.ordinal
        val width = maxWidth / Filter.entries.size
        val offset by animateDpAsState(width * index,
            if (moving) spring(dampingRatio = .88f, stiffness = 550f) else snap(), label = "Library filter")
        Box(Modifier.offset { IntOffset(offset.roundToPx(), 0) }.width(width).height(43.dp)
            .surface(p, if (p.sticker) Color(0xffffd731) else Color(0xff44455b), CircleShape))
        Row(Modifier.fillMaxWidth()) {
            Filter.entries.forEach { filter ->
                val active = model.filter == filter
                Box(Modifier.weight(1f).height(43.dp).clip(CircleShape).semantics {
                    role = Role.Tab
                    selected = active
                    contentDescription = filter.label
                }.clickable { model.filter = filter }, contentAlignment = Alignment.Center) {
                    if (width < 68.dp || LocalDensity.current.fontScale > 1.2f) {
                        val icon = when (filter) {
                            Filter.Notes -> Icons.AutoMirrored.Rounded.Notes
                            Filter.Tasks -> Icons.Rounded.Checklist
                            Filter.Drawings -> Icons.Rounded.Gesture
                            Filter.Bin -> Icons.Rounded.DeleteOutline
                        }
                        Icon(icon, null, Modifier.size(21.dp), tint = if (active) p.text else p.dim)
                    } else Text(filter.label, fontSize = if (width < 73.dp) 12.sp else 13.sp,
                        fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                        color = if (active) p.text else p.dim, maxLines = 1)
                }
            }
        }
    }
}

@Composable
private fun StartClass(model: NotebookModel) {
    val p = palette
    Column(Modifier.fillMaxWidth().surface(p)) {
        Box(Modifier.fillMaxWidth().height(108.dp).clip(p.corner)
            .background(if (p.sticker) Color(0xffe9ccff) else p.card)
            .clickable(role = Role.Button) { model.tray = Tray.Class }) {
            if (p.sticker) Image(painterResource(R.drawable.ribbon), null,
                Modifier.fillMaxHeight().fillMaxWidth(.47f).align(Alignment.CenterEnd), contentScale = ContentScale.Fit)
            else {
                Image(painterResource(R.drawable.blue_hour), null, Modifier.matchParentSize(),
                    alignment = Alignment.BottomCenter, contentScale = ContentScale.Crop)
                Box(Modifier.matchParentSize().background(Brush.horizontalGradient(listOf(
                    Color(0xc0101020), Color(0x55101020), Color.Transparent))))
            }
            Column(Modifier.align(Alignment.CenterStart).padding(18.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Quick Class", color = p.text, fontSize = 22.sp, letterSpacing = (-.4).sp, fontWeight = FontWeight.Bold)
                    Spacer(Modifier.width(6.dp))
                    Icon(Icons.Rounded.NorthEast, null, Modifier.size(18.dp), tint = p.text)
                }
                Text("Start with a template", color = p.text, fontSize = 14.sp, lineHeight = 18.sp)
            }
        }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f).clickable(role = Role.Button) { model.screen = Page.Lab }
                .heightIn(min = 51.dp), contentAlignment = Alignment.Center) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.Architecture, null, Modifier.size(20.dp), tint = p.accent)
                    Text("  Beam Lab", color = p.text, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                }
            }
            VerticalDivider(Modifier.height(18.dp), color = p.edge)
            Box(Modifier.weight(1f).clickable(role = Role.Button) { model.newBoard() }
                .heightIn(min = 51.dp), contentAlignment = Alignment.Center) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Rounded.Gesture, null, Modifier.size(20.dp), tint = p.accent)
                    Text("  Sketch", color = p.text, fontSize = 14.sp, fontWeight = FontWeight.Medium)
                }
            }
        }
    }
}

@Composable
private fun NoteCard(model: NotebookModel, n: Note, selected: Boolean, tasks: Boolean, minute: Long, modifier: Modifier) {
    val p = palette
    val index = n.index
    Column(modifier.fillMaxWidth()
        .surface(p, if (selected) p.highlight else p.card)
        .clickable(role = Role.Button) { model.open(n) }
        .padding(start = 16.dp, top = 8.dp, end = 8.dp, bottom = 14.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(n.displayTitle, Modifier.weight(1f), color = p.text, fontSize = 17.sp,
                fontWeight = FontWeight.SemiBold, maxLines = 2, lineHeight = 22.sp, overflow = TextOverflow.Ellipsis)
            if (n.removed) Glyph(Icons.Rounded.Restore, "Restore note", tint = p.accent) {
                model.library.edit(n.id) { it.copy(removed = false) }
                model.filter = Filter.Notes
                model.home()
            } else Glyph(if (n.pinned) Icons.Rounded.Star else Icons.Rounded.StarOutline,
                if (n.pinned) "Unstar note" else "Star note", tint = if (n.pinned) p.accent else p.dim) {
                model.library.edit(n.id) { it.copy(pinned = !it.pinned) }
            }
        }
        if (n.folder.isNotEmpty() && n.folder != model.folder) {
            Row(Modifier.padding(bottom = 6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Rounded.Folder, null, Modifier.size(15.dp), tint = p.dim)
                Hint(n.folder, Modifier.weight(1f), lines = 1)
            }
        }
        if (tasks) index.tasks.take(6).forEach { task -> TaskRow(n, task, model) }
        else if (index.excerpt.isNotEmpty()) Hint(index.excerpt, Modifier.padding(end = 10.dp), lines = 2)
        Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalAlignment = Alignment.CenterVertically) {
            if (n.receipt != null) Icon(Icons.Rounded.Watch, "From watch", Modifier.size(16.dp), tint = p.accent)
            if (index.embeds.isNotEmpty()) Icon(Icons.Rounded.Gesture, "Drawing", Modifier.size(16.dp), tint = p.accent)
            if (index.tasks.isNotEmpty()) Text("${index.done}/${index.tasks.size} tasks", color = p.accent, fontSize = 13.sp)
            val time = remember(n.updated, minute) {
                if (System.currentTimeMillis() - n.updated < 60000L) "Just now"
                else android.text.format.DateUtils.getRelativeTimeSpanString(n.updated, System.currentTimeMillis(), 60000L).toString()
            }
            Text(time, Modifier.weight(1f), color = p.dim, fontSize = 12.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (tasks && index.tasks.size > 6) Hint("Open to see all tasks")
    }
}

@Composable
fun TaskRow(n: Note, task: Task, model: NotebookModel) {
    val p = palette
    Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(role = Role.Checkbox) { model.toggle(n, task) }
        .semantics { stateDescription = if (task.done) "Completed" else "Open" },
        verticalAlignment = Alignment.CenterVertically) {
        Icon(if (task.done) Icons.Rounded.CheckCircle else Icons.Rounded.RadioButtonUnchecked, null,
            Modifier.size(22.dp), tint = p.accent)
        Text(task.label.ifBlank { "Untitled task" }, Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
            color = if (task.done) p.dim else p.text, textDecoration = if (task.done) TextDecoration.LineThrough else null,
            fontSize = 15.sp, lineHeight = 20.sp)
    }
}
