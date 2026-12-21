package io.github.kareem2323.aetheromni

import android.app.Application
import android.app.KeyguardManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.*
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import androidx.lifecycle.*
import io.github.kareem2323.aetheromni.core.*
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.first
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter

/** Separate from the library activity. An intent can choose an empty input
 * mode but can never select a note, supply text, request a save or export data. */
class JotActivity : ComponentActivity() {
    private val draft by viewModels<JotDraft>()
    private var locked by mutableStateOf(true)
    private val gate get() = getSystemService(KeyguardManager::class.java)

    private fun checkLock() {
        locked = gate?.isKeyguardLocked == true
        if (!locked && Build.VERSION.SDK_INT >= 27) setShowWhenLocked(false)
    }

    override fun onResume() {
        super.onResume()
        checkLock()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val prefs = getSharedPreferences("aether", 0)
        setContent {
            AetherTheme(prefs.getBoolean("sticker", false), prefs.getBoolean("motion", true)) {
                Box(Modifier.fillMaxSize().background(palette.canvas).safeDrawingPadding(), contentAlignment = Alignment.Center) {
                    if (locked) {
                        Pill("Unlock to write", Icons.Rounded.Lock, primary = true) {
                            gate?.requestDismissKeyguard(this@JotActivity, object : KeyguardManager.KeyguardDismissCallback() {
                                override fun onDismissSucceeded() = checkLock()
                            })
                        }
                    } else {
                        val stylus = Build.VERSION.SDK_INT >= 34 && runCatching {
                            intent.getBooleanExtra(android.content.Intent.EXTRA_USE_STYLUS_MODE, false)
                        }.getOrDefault(false)
                        draft.initialise(intent.action, stylus)
                        JotSheet(draft, ::finish)
                    }
                }
            }
        }
    }
}

class JotDraft(app: Application) : AndroidViewModel(app) {
    private val library = (app as AetherApp).library
    private var started = false
    private val noteId = newId()
    private val time = LocalDateTime.now().format(DateTimeFormatter.ofPattern("d MMM · HH:mm"))
    val ink = DrawingHistory(noteId, Board(title = "Sketch · $time", width = 1000f, height = 1000f))
    var drawing by mutableStateOf(false)
    var task by mutableStateOf(false)
    var text by mutableStateOf("")
    var busy by mutableStateOf(false)
        private set
    var done by mutableStateOf(false)
        private set
    var problem by mutableStateOf("")
    val hasInk get() = ink.current.marks.isNotEmpty()
    val canSave get() = text.isNotBlank() || hasInk

    fun initialise(action: String?, stylus: Boolean) {
        if (started) return
        started = true
        drawing = action == CaptureWidget.DRAW || stylus
        task = action == CaptureWidget.TASK
    }

    fun save() {
        if (!canSave || busy || done) return
        val heading = when {
            task -> "Task"
            hasInk -> "Sketch"
            else -> "Quick note"
        }
        val content = when {
            task -> "- [ ] " + text.ifBlank { "Review sketch" }
            else -> text
        }
        val note = blankNote("$heading · $time", content).copy(id = noteId)
        // A leading drawing remains visible even when the text is an unfinished code fence.
        val result = if (hasInk) note.insertBoard(0, 0, 0, ink.current).note else note
        busy = true
        problem = ""
        viewModelScope.launch {
            try {
                val state = library.state.first { it.ready || it.unreadable < 0 }
                if (!state.ready) {
                    library.retry()
                    problem = "Can’t open the notebook. Please try again."
                } else {
                    library.save(result)
                    done = library.committed(noteId)
                    if (!done) problem = "Couldn’t save. Check free space, then retry."
                }
            } catch (cancel: CancellationException) { throw cancel }
            catch (_: Exception) { problem = "Couldn’t save. Please try again." }
            finally { busy = false }
        }
    }
}

@Composable
private fun JotSheet(draft: JotDraft, close: () -> Unit) {
    val p = palette
    var confirm by remember { mutableStateOf(false) }
    val focus = LocalFocusManager.current
    val writer = remember { FocusRequester() }
    fun leave() {
        if (!draft.busy) {
            if (draft.canSave) confirm = true else close()
        }
    }
    BackHandler { leave() }
    LaunchedEffect(draft.done) { if (draft.done) close() }
    if (confirm) AlertDialog(
        onDismissRequest = { confirm = false },
        title = { Text("Discard this draft?") },
        text = { Text("Your new text and drawing haven’t been saved.") },
        confirmButton = { TextButton(onClick = close) { Text("Discard", color = p.danger) } },
        dismissButton = { TextButton(onClick = { confirm = false }) { Text("Keep writing", color = p.accent) } }
    )
    Column(Modifier.widthIn(max = 720.dp).fillMaxSize().imePadding().padding(horizontal = 12.dp, vertical = 4.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Glyph(Icons.Rounded.Close, "Close capture", enabled = !draft.busy) { leave() }
            SectionTitle(when {
                draft.drawing -> "Sketch"
                draft.task -> "New task"
                else -> "New note"
            }, Modifier.weight(1f))
            Pill(if (draft.busy) "Saving…" else "Save", null, primary = true,
                enabled = draft.canSave && !draft.busy) { draft.save() }
        }
        if (draft.problem.isNotEmpty()) Text(draft.problem, color = p.danger)
        if (draft.drawing) {
            val ink = draft.ink
            BoardSurface(ink.current, Modifier.weight(1f).fillMaxWidth().semantics { contentDescription = "Quick sketch" },
                if (draft.busy) null else Tool()) { mark ->
                val marks = if (mark.kind == "erase") ink.current.marks.filterNot { it.touches(mark) }
                    else ink.current.marks + mark
                if (marks.size <= 2000 && marks.sumOf { it.points.size } <= 32_000) {
                    ink.push(ink.current.copy(marks = marks))
                } else draft.problem = "Sketch full. Save and continue in the notebook."
            }
        } else {
            OutlinedTextField(draft.text, { if (it.length <= 16_384) draft.text = it else draft.problem = "For longer text, start a full note." },
                Modifier.fillMaxWidth().weight(1f).focusRequester(writer)
                    .semantics { contentDescription = "Quick text" },
                enabled = !draft.busy, placeholder = { Text(if (draft.task) "What needs doing?" else "Write here…") },
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, autoCorrectEnabled = true),
                shape = p.corner, colors = OutlinedTextFieldDefaults.colors(focusedBorderColor = p.accent, cursorColor = p.accent))
            LaunchedEffect(Unit) { writer.requestFocus() }
        }
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), verticalAlignment = Alignment.CenterVertically) {
            Glyph(Icons.Rounded.EditNote, "Write", active = !draft.drawing, enabled = !draft.busy) { draft.drawing = false }
            Glyph(Icons.Rounded.Gesture, "Draw", active = draft.drawing, enabled = !draft.busy) {
                focus.clearFocus()
                draft.drawing = true
            }
            Glyph(Icons.Rounded.Checklist, "Make task", active = draft.task, enabled = !draft.busy) { draft.task = !draft.task }
            if (draft.drawing) {
                Glyph(Icons.AutoMirrored.Rounded.Undo, "Undo", enabled = !draft.busy && draft.ink.undoable) { draft.ink.undo() }
                Glyph(Icons.AutoMirrored.Rounded.Redo, "Redo", enabled = !draft.busy && draft.ink.redoable) { draft.ink.redo() }
            } else if (draft.hasInk) Hint("Drawing attached")
        }
    }
}
