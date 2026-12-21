package io.github.kareem2323.aetheromni

import android.app.Application
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import androidx.compose.runtime.*
import androidx.compose.ui.text.TextRange
import androidx.core.content.edit
import androidx.lifecycle.*
import io.github.kareem2323.aetheromni.core.*
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.receiveAsFlow

class AetherApp : Application() {
    val library by lazy { Library(noBackupFilesDir.resolve("Notebook")) }
}

enum class Page { Library, Note, Draw, Lab, Scan }
enum class Filter(val label: String) { Notes("Notes"), Tasks("Tasks"), Drawings("Drawings"), Bin("Deleted") }
enum class Tray { None, Class, Links, Tasks, Appearance, Unlink, Folders, Move, Privacy }

data class RemovedLink(val note: Note, val after: String, val part: Int, val caret: Int)
data class Selection(val part: Int = 0, val range: TextRange = TextRange.Zero)

class NotebookModel(app: Application, handle: SavedStateHandle) : AndroidViewModel(app) {
    val library = (app as AetherApp).library
    private val prefs = app.getSharedPreferences("aether", 0)
    private val nav = handle.get<Bundle>("page")
    private val events = Channel<String>(Channel.BUFFERED)
    val notices = events.receiveAsFlow()
    var sticker by mutableStateOf(prefs.getBoolean("sticker",false))
        private set
    var motion by mutableStateOf(prefs.getBoolean("motion",true))
        private set
    var screen by mutableStateOf(Page.valueOf(nav?.getString("screen") ?: Page.Library.name))
    var tray by mutableStateOf(Tray.None)
    var incoming by mutableStateOf<SharedText?>(null)
    var filter by mutableStateOf(Filter.valueOf(nav?.getString("filter") ?: Filter.Notes.name))
    var query by mutableStateOf(nav?.getString("query") ?: "")
    // null selects the entire notebook, "" is the unfiled root.
    var folder by mutableStateOf(nav?.getString("folder"))
        private set
    var currentId by mutableStateOf(nav?.getString("selected") ?: "")
        private set
    var history by mutableStateOf<DrawingHistory?>(null)
    var boardPath by mutableStateOf(nav?.getString("board") ?: "")
        private set
    var selection by mutableStateOf(Selection(nav?.getInt("part") ?: 0, TextRange(nav?.getInt("offset") ?: 0)))
    var titleActive by mutableStateOf(false)
    var focusEvent by mutableIntStateOf(0)
    var requestTitle by mutableStateOf(false)
    var toUnlink by mutableStateOf<Embed?>(null)
    var placingLink by mutableStateOf(false)
    var reading by mutableStateOf(false)
    var lastEdit by mutableStateOf<RemovedLink?>(null)
    var loading by mutableStateOf(false)
        private set
    var beamStep by mutableIntStateOf(nav?.getInt("beam") ?: 10)
    var scan by mutableStateOf(Scan())
    var scanMessage by mutableStateOf("")
    private val backstack = ArrayDeque<Pair<String, Boolean>>()
    private var transferId: String?
        get() = savedState.get<String>("transfer")
        set(value) { savedState["transfer"] = value }
    private val savedState = handle

    init {
        savedState.setSavedStateProvider("page") {
            Bundle().apply {
                putString("screen", screen.name)
                putString("filter", filter.name)
                putString("query", query)
                putString("folder", folder)
                putString("selected", currentId)
                putString("board", boardPath)
                putInt("part", selection.part)
                putInt("offset", selection.range.start)
                putInt("beam", beamStep)
            }
        }
    }

    fun message(text: String) { events.trySend(text) }

    fun theme(stickers: Boolean) {
        prefs.edit { putBoolean("sticker", stickers) }
        sticker = stickers
        CaptureWidget.refresh(getApplication<Application>())
    }

    fun animate(enabled: Boolean) {
        prefs.edit { putBoolean("motion", enabled) }
        motion = enabled
    }

    fun open(n: Note, follow: Boolean = false) {
        if (!follow) backstack.clear()
        else if (currentId != n.id && currentId.isNotBlank()) {
            if (backstack.size >= 32) backstack.removeFirst()
            backstack.add(currentId to reading)
        }
        tray = Tray.None
        currentId = n.id
        history = null
        boardPath = ""
        placingLink = false
        requestTitle = false
        titleActive = false
        reading = false
        selection = Selection()
        lastEdit = null
        focusEvent = 0
        screen = Page.Note
    }

    fun followTitle(title: String) {
        val choices = linkCandidates(title, library.state.value.notes)
        when (choices.size) {
            0 -> message("This page isn’t in your notebook.")
            1 -> if (choices.first().id != currentId) {
                open(choices.first(), follow = true)
                reading = true
            } else message("You’re already on this page.")
            else -> message("Several notes share this title. Rename one to follow this link.")
        }
    }

    fun chooseFolder(path: String?, move: Boolean = false) {
        if (path != null && Folders.clean(path) != path) return
        if (move) {
            if (path == null) return
            library.edit(currentId) { if (it.removed || it.folder == path) it else it.copy(folder = path) }
            if (folder != null && !Folders.contains(folder, path)) folder = path
            message(if (path.isEmpty()) "Moved to Unfiled" else "Moved to $path")
        } else {
            folder = path
            query = ""
            if (screen != Page.Library) home()
        }
        tray = Tray.None
    }

    fun new(n: Note, focus: Boolean = false, caret: Int = 0) {
        filter = Filter.Notes
        query = ""
        open(library.save(n.copy(folder = folder.orEmpty())))
        if (focus) {
            requestTitle = n.title.isEmpty()
            place(Selection(0, TextRange(caret)))
        }
    }

    fun blankBoard(title: String = "Whiteboard"): Board {
        val window = getApplication<Application>().resources.configuration
        val narrow = window.screenWidthDp < 600 && window.screenWidthDp < window.screenHeightDp
        return if (narrow) Board(title = title, width = 980f, height = 1260f) else Board(title = title)
    }

    fun newBoard() {
        val board = blankBoard()
        val result = blankNote("Sketch").insertBoard(0, 0, 0, board)
        new(result.note)
        selection = Selection(result.part, TextRange(0))
        draw(board.path)
    }

    fun place(cursor: Selection) {
        selection = cursor
        focusEvent++
    }

    fun accept(change: EditorChange, focus: Boolean = true) {
        if (change.note.id != currentId || !fits(change.note)) return
        lastEdit = null
        library.save(change.note)
        requestTitle = false
        selection = Selection(change.part, TextRange(change.caret))
        if (focus) focusEvent++
    }

    fun undoUnlink() {
        val edit = lastEdit ?: return
        lastEdit = null
        val current = library.state.value.get(currentId) ?: return
        if (current.id != edit.note.id || current.raw != edit.after || current.removed) return
        // Restore just the Markdown. Keep any more recent stars and ink.
        accept(EditorChange(current.copy(raw = edit.note.raw), edit.part, edit.caret))
    }

    fun fits(n: Note): Boolean {
        if (n.raw.length < MAX_TEXT / 4 || n.raw.toByteArray().size <= MAX_TEXT) return true
        message("This page is full. Start another note to keep writing.")
        return false
    }

    fun draw(path: String) {
        boardPath = path
        screen = Page.Draw
    }

    fun home() {
        tray = Tray.None
        currentId = ""
        lastEdit = null
        history = null
        boardPath = ""
        screen = Page.Library
        backstack.clear()
    }

    fun back() {
        when {
            tray != Tray.None -> tray = Tray.None
            screen == Page.Draw -> {
                history = null
                boardPath = ""
                screen = Page.Note
            }
            screen == Page.Scan || screen == Page.Lab ->
                screen = if (currentId.isBlank()) Page.Library else Page.Note
            screen == Page.Note -> {
                while (backstack.isNotEmpty()) {
                    val (source, wasReading) = backstack.removeLast()
                    val n = library.state.value.get(source)
                    if (n != null && !n.removed) {
                        currentId = ""
                        open(n, follow = true)
                        reading = wasReading
                        return
                    }
                }
                home()
            }
        }
    }

    fun delete(id: String) {
        library.edit(id) { it.copy(removed = true) }
        if (id == currentId) home()
        message("Moved to Deleted")
    }

    fun toggle(n: Note, task: Task) {
        library.edit(n.id) {
            if (it.raw == n.raw && !it.removed) it.toggle(task) else it
        }
    }

    fun scan() {
        scan = Scan()
        scanMessage = ""
        screen = Page.Scan
    }
    fun onCode(raw: String) {
        if (screen != Page.Scan || scan.complete) return
        try {
            val next = scan.add(raw)
            if (next.complete) next.entry()
            scan = next
            scanMessage = ""
        } catch (_: Exception) {
            scanMessage = if (scan.count > 0) "Use the same watch note or start again." else "Choose a code from Aether on your watch."
        }
    }

    fun acceptEntry(entry: WristEntry) {
        val incoming = entry.receivedNote(library.state.value.notes).copy(folder = folder.orEmpty())
        val existing = library.save(incoming)
        if (!Folders.contains(folder, existing.folder)) folder = null
        query = ""
        filter = Filter.Notes
        if (existing.removed) {
            home()
            filter = Filter.Bin
            query = ""
            message("Already received. Restore it from Deleted.")
        } else {
            open(existing)
            if (existing.id != incoming.id) message("This entry is already in your notes.")
        }
    }

    private fun work(error: String, job: suspend () -> Unit) {
        if (loading) return
        loading = true
        viewModelScope.launch {
            try { job() }
            catch (cancel: CancellationException) { throw cancel }
            catch (_: Exception) { message(error) }
            finally { loading = false }
        }
    }

    fun readFile(uri: Uri) = work("Couldn’t open this file. Choose a UTF-8 Markdown note or an Aether ZIP.") {
        val pages = withContext(Dispatchers.IO) {
            val resolver = getApplication<Application>().contentResolver
            val name = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            } ?: "Note.md"
            checkNotNull(resolver.openInputStream(uri)).use { Packages.read(name, it) }
        }
        val activeFolder = folder
        val added = pages.map { page ->
            library.save(if (page.folder.isEmpty() && activeFolder != null) page.copy(folder = activeFolder) else page)
        }
        if (added.any { !Folders.contains(folder, it.folder) }) folder = null
        filter = Filter.Notes
        query = ""
        open(added.first())
        val count = added.count { library.committed(it.id) }
        if (count != added.size) message("Some imports couldn’t be saved. Keep Aether open and tap Retry.")
        else if (count > 1) message("Imported $count notes")
    }

    fun exporting(id: String) { transferId = id }

    fun export(uri: Uri, zip: Boolean) = work("Couldn’t finish exporting. Check your storage and try again.") {
        val id = checkNotNull(transferId)
        val db = library.state.value
        val notes = when {
            id == "*" -> db.notes.filterNot { it.removed }
            id.startsWith("folder:") -> db.notes.filter { !it.removed && Folders.contains(id.removePrefix("folder:"), it.folder) }
            else -> listOf(checkNotNull(db.get(id)))
        }
        val fitsMobile = withContext(Dispatchers.IO) {
            val resolver = getApplication<Application>().contentResolver
            checkNotNull(resolver.openOutputStream(uri, "wt")).use { output ->
                if (zip) Packages.export(notes, output) else {
                    output.write(notes.single().raw.encodeToByteArray())
                    true
                }
            }
        }
        transferId = null
        message(when {
            !fitsMobile -> "Saved ZIP. Export smaller folders to bring these back into Android."
            zip -> "Exported a ZIP"
            else -> "Exported Markdown"
        })
    }
}
