package io.github.kareem2323.aetheromni.core

import java.io.*
import java.nio.file.Files
import java.nio.file.StandardCopyOption.*
import kotlinx.serialization.json.*

internal const val MAX_BOARD = 4 * 1024 * 1024
internal const val MAX_ASSET = 8 * 1024 * 1024
internal const val MAX_PACKAGE = 24 * 1024 * 1024
private val mediaPath = Regex("""_assets/(?:Whiteboards/[a-zA-Z0-9_-]{1,100}\.engboard|[a-zA-Z0-9_ -]{1,140}\.(?:png|webp|jpg|jpeg|drawing))""")

sealed interface Asset {
    fun bytes(): ByteArray
    class Stored(internal val file: File) : Asset {
        override fun bytes() = file.inputStream().use { it.limited(MAX_ASSET) }
    }
    class Imported(private val data: ByteArray) : Asset {
        override fun bytes() = data
    }
    class Drawing(val board: Board) : Asset {
        private val encoded by lazy { board.encode() }
        override fun bytes() = encoded
    }
}

fun Note.drawing(path: String): Board {
    val asset = assets.getValue(path)
    return (asset as? Asset.Drawing)?.board ?: Board.decode(asset.bytes(), path)
}
internal fun InputStream.limited(max: Int): ByteArray {
    val data = ByteArrayOutputStream()
    val chunk = ByteArray(16384)
    while (true) {
        val read = read(chunk)
        if (read < 0) break
        require(data.size() + read <= max) { "This file is too large for a mobile note." }
        data.write(chunk, 0, read)
    }
    return data.toByteArray()
}

internal fun ByteArray.toMarkdown(): String {
    val raw = decodeToString(throwOnInvalidSequence = true)
    require('\u0000' !in raw) { "Choose a UTF-8 text file." }
    return raw
}

data class Shelf(val notes: List<Note>, val unreadable: Int)

/** One private directory per page. No path from an untrusted archive is used
 * directly. A complete, flushed file replaces the old file on the same volume.
 * All operations on an instance run on the notebook's serial I/O queue. */
class Notebook(private val root: File) {
    private val written = mutableMapOf<String, Map<String, Asset>>()

    fun read(): Shelf {
        if (!root.exists()) check(root.mkdirs())
        val dirs = root.listFiles() ?: throw IOException("Cannot read notebook")
        var damaged = 0
        val notes = dirs.filter { it.name.matches(idPattern) && it.isDirectory }.mapNotNull { dir ->
            try {
                val page = dir.resolve("Note.md")
                val raw = page.inputStream().use { it.limited(MAX_TEXT) }.toMarkdown()
                val meta = dir.resolve("state.json").takeIf { it.isFile }?.let {
                    jsonObject(it.inputStream().use { input -> input.limited(16384) })
                }
                fun field(name: String) = meta?.get(name)?.jsonPrimitive
                val assets = dir.resolve("_assets").walkTopDown().maxDepth(3).filter { it.isFile }
                    .map { it.relativeTo(dir).invariantSeparatorsPath to Asset.Stored(it) }
                    .filter { it.first.matches(mediaPath) }.toMap()
                written[dir.name] = assets
                Note(dir.name, raw, field("fallback")?.contentOrNull.orEmpty(),
                    page.lastModified(), field("pinned")?.booleanOrNull == true,
                    field("removed")?.booleanOrNull == true, field("receipt")?.contentOrNull, assets,
                    Folders.clean(field("folder")?.contentOrNull.orEmpty()).orEmpty())
            } catch (_: Exception) {
                // Keep the original directory for recovery.
                damaged++
                null
            }
        }
        return Shelf(notes.sortedByDescending { it.updated }, damaged)
    }

    fun write(note: Note) {
        require(note.id.matches(idPattern))
        require(Folders.clean(note.folder) == note.folder)
        val bytes = note.raw.encodeToByteArray(throwOnInvalidSequence = true)
        require(bytes.size <= MAX_TEXT)
        val dest = root.resolve(note.id)
        val fresh = !dest.exists()
        val dir = if (fresh) root.resolve("." + note.id + ".new") else dest
        if (fresh) check(dir.mkdirs() || dir.isDirectory)
        val old = written[note.id].orEmpty()
        // Write ink first. A saved link can never point to a partially written board.
        for ((name, asset) in note.assets) {
            require(mediaPath.matches(name))
            if (old[name] === asset) continue
            val data = asset.bytes()
            require(data.size <= if (name.endsWith(".engboard")) MAX_BOARD else MAX_ASSET)
            atomic(dir.resolve(name), data)
        }
        val meta = buildJsonObject {
            put("fallback", note.fallback)
            if (note.folder.isNotEmpty()) put("folder", note.folder)
            put("pinned", note.pinned)
            put("removed", note.removed)
            note.receipt?.let { put("receipt", it) }
        }.toString()
        val sidecar = dir.resolve("state.json")
        if (!sidecar.isFile || sidecar.readText() != meta) atomic(sidecar, meta.encodeToByteArray())
        atomic(dir.resolve("Note.md"), bytes)
        if (fresh) Files.move(dir.toPath(), dest.toPath(), ATOMIC_MOVE)
        // Retain stable handles to unchanged ink. A keystroke elsewhere on
        // the page must not restart an image decode or reload a large board.
        written[note.id] = note.assets.mapValues { (name, asset) ->
            if (asset is Asset.Stored && asset === old[name]) asset else Asset.Stored(dest.resolve(name))
        }
    }

    /** Return file-backed attachments after commit so idle pages don't retain large byte arrays. */
    fun persisted(note: Note): Note {
        val saved = written.getValue(note.id)
        return if (saved == note.assets) note else note.copy(assets = saved)
    }

    private fun atomic(file: File, data: ByteArray) {
        val parent = requireNotNull(file.parentFile)
        check(parent.isDirectory || parent.mkdirs())
        val pending = File.createTempFile(".save-", ".tmp", parent)
        try {
            FileOutputStream(pending).use {
                it.write(data)
                it.fd.sync()
            }
            Files.move(pending.toPath(), file.toPath(), ATOMIC_MOVE, REPLACE_EXISTING)
        } finally {
            pending.delete()
        }
    }
}
