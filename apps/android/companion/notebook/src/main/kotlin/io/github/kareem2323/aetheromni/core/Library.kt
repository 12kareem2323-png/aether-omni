package io.github.kareem2323.aetheromni.core

import java.io.File
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.*

data class Catalog(
    val notes: List<Note> = emptyList(),
    val pending: Set<String> = emptySet(),
    val failures: Set<String> = emptySet(),
    val ready: Boolean = false,
    val unreadable: Int = 0
) {
    fun get(id: String?) = notes.firstOrNull { it.id == id }
}

/** One writer for the process, independent of Activity and window lifetimes.
 * An acknowledgement applies only to the exact immutable draft it persisted.
 * Repeated edits to the same page collapse into a single queued write. */
class Library(root: File, scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.IO)) {
    private val notebook = Notebook(root)
    private val queue = Channel<Unit>(Channel.CONFLATED)
    private val lock = Any()
    private val updates = MutableStateFlow(Catalog())
    val state: StateFlow<Catalog> = updates.asStateFlow()

    init {
        scope.launch {
            for (signal in queue) {
                if (!state.value.ready) {
                    val shelf = try {
                        notebook.read()
                    } catch (_: Exception) {
                        updates.value = Catalog(unreadable = -1)
                        continue
                    }
                    updates.value = Catalog(notes = shelf.notes, ready = true, unreadable = shelf.unreadable)
                }
                val batch = state.value.run { notes.filter { it.id in pending && it.id !in failures } }
                for (note in batch) {
                    val saved = try {
                        notebook.write(note)
                        notebook.persisted(note)
                    } catch (_: Exception) {
                        null
                    }
                    synchronized(lock) {
                        val now = updates.value
                        if (now.get(note.id) !== note) return@synchronized
                        updates.value = if (saved != null) now.copy(
                            notes = now.notes.map { if (it.id == note.id) saved else it },
                            pending = now.pending - note.id, failures = now.failures - note.id
                        ) else now.copy(failures = now.failures + note.id)
                    }
                }
                if (batch.isNotEmpty()) delay(100)
            }
        }
        queue.trySend(Unit)
    }

    fun retry() = synchronized(lock) {
        updates.value = updates.value.copy(failures = emptySet())
        queue.trySend(Unit)
        Unit
    }

    fun save(note: Note): Note = synchronized(lock) {
        val now = updates.value
        check(now.ready)
        // Receipt matching includes deleted entries. A repeat transfer must never silently
        // resurrect, duplicate or overwrite a note edited on the receiving device.
        if (note.receipt != null) {
            now.notes.firstOrNull { it.id != note.id && it.receipt == note.receipt }?.let { return it }
        }
        val fresh = note.copy(updated = maxOf(System.currentTimeMillis(), (now.notes.firstOrNull()?.updated ?: 0) + 1))
        updates.value = now.copy(
            notes = listOf(fresh) + now.notes.filterNot { it.id == note.id },
            pending = now.pending + note.id, failures = now.failures - note.id
        )
        queue.trySend(Unit)
        fresh
    }

    fun edit(id: String, transform: (Note) -> Note): Note? = synchronized(lock) {
        val current = state.value.get(id) ?: return null
        val next = transform(current)
        require(current.id == next.id)
        if (next === current) current else save(next)
    }

    suspend fun committed(id: String): Boolean {
        val result = state.first { id !in it.pending || id in it.failures }
        return id !in result.failures && result.get(id) != null
    }
}
