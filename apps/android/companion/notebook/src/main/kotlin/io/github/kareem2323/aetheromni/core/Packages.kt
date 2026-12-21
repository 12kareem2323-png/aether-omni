package io.github.kareem2323.aetheromni.core

import java.io.InputStream
import java.io.OutputStream
import java.util.Locale
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/** Interchange uses literal Markdown with adjacent Velin or PencilKit assets.
 * Never extract arbitrary files, URLs or relative paths into the notebook. */
object Packages {
    fun read(name: String, input: InputStream): List<Note> {
        val stream = input.buffered()
        stream.mark(4)
        val zip = stream.read() == 80 && stream.read() == 75 && stream.read() == 3 && stream.read() == 4
        stream.reset()
        if (!zip) {
            require(!name.endsWith(".zip", true)) { "This ZIP could not be opened." }
            return listOf(page(name, stream.limited(MAX_TEXT)))
        }
        val files = linkedMapOf<String, ByteArray>()
        val seen = mutableSetOf<String>()
        var bytes = MAX_PACKAGE
        ZipInputStream(stream).use { reader ->
            while (true) {
                val entry = reader.nextEntry ?: break
                val path = entry.name.removeSuffix("/")
                require(path.length in 1..380 && '\\' !in path && ':' !in path && path.none { it.isISOControl() })
                require(path.split('/').none { it.isEmpty() || it == "." || it == ".." })
                require(seen.add(path.lowercase(Locale.ROOT)) && seen.size <= 320)
                val limit = when {
                    entry.isDirectory -> 0
                    path.endsWith(".md", true) -> MAX_TEXT
                    path.endsWith(".engboard") -> MAX_BOARD
                    else -> MAX_ASSET
                }
                val data = reader.limited(minOf(limit, bytes))
                bytes -= data.size
                if (!entry.isDirectory && !path.startsWith("__MACOSX/") && !path.substringAfterLast('/').startsWith("._")) {
                    files[path] = data
                }
            }
        }
        val notes = files.filterKeys { it.endsWith(".md", true) && "_assets/" !in it }
        require(notes.size in 1..64) { "Choose a ZIP with 1 to 64 Markdown notes." }
        var used = 0L
        return notes.map { (path, raw) ->
            val folder = path.dropLast(path.substringAfterLast('/').length)
            val assets = files.filterKeys { it.startsWith(folder + "_assets/") }
                .mapKeys { it.key.removePrefix(folder) }.mapValues { Asset.Imported(it.value) }
            val subject = Folders.clean(folder.removeSuffix("/")).orEmpty()
            val n = page(path, raw).copy(assets = assets, folder = subject)
            val chosen = attached(n)
            for ((key, asset) in chosen) {
                used += asset.bytes().size
                require(used <= MAX_PACKAGE)
                if (key.endsWith(".engboard")) Board.decode(asset.bytes(), key)
            }
            n.copy(assets = chosen)
        }
    }

    private fun page(path: String, bytes: ByteArray) =
        Note(raw = bytes.toMarkdown(), fallback = path.substringAfterLast('/').substringBeforeLast('.').take(120)
            .dropLastWhile { it.isHighSurrogate() })

    fun filename(note: Note): String {
        val clean = note.displayTitle.replace(Regex("""[\\/:*?"<>|\p{Cc}]"""), " ").trim(' ', '.')
        val first = clean.take(60).dropLastWhile { it.isHighSurrogate() }
        return "Aether - " + first.ifBlank { "Note" }
    }

    private fun attached(note: Note): Map<String, Asset> {
        val wanted = note.embeds.flatMap {
            if (it.path.endsWith(".png")) listOf(it.path, it.path.dropLast(4) + ".drawing") else listOf(it.path)
        }.toSet()
        return note.assets.filterKeys(wanted::contains)
    }

    /** Always keep the full public Markdown backup. If it exceeds the mobile
     * import budget, tell the user to split it by folder for a mobile restore. */
    fun export(notes: List<Note>, output: OutputStream): Boolean {
        require(notes.isNotEmpty())
        val names = mutableSetOf<String>()
        fun key(path: String) = java.text.Normalizer.normalize(path, java.text.Normalizer.Form.NFC)
            .lowercase(Locale.ROOT)
        val folders = Folders.counts(notes, false).keys + Folders.counts(notes, true).keys
        val directories = folders.map(::key).toMutableSet()
        var total = 0L
        ZipOutputStream(output.buffered()).use { zip ->
            fun add(name: String, data: ByteArray) {
                check(names.add(key(name)))
                total += data.size
                zip.putNextEntry(ZipEntry(name))
                zip.write(data)
                zip.closeEntry()
            }
            for (note in notes) {
                require(Folders.clean(note.folder) == note.folder)
                var prefix = if (note.folder.isEmpty()) "" else note.folder + "/"
                val assets = attached(note)
                // If two copies of a drawing have diverged, use a private subfolder
                // so neither replaces the other or needs a rewritten Markdown link.
                if (assets.keys.any { key(prefix + it) in names }) {
                    var i = 1
                    while (!directories.add(key(prefix + "Drawing $i"))) i++
                    prefix += "Drawing $i/"
                }
                val base = prefix + Folders.basename(note)
                var path = "$base.md"
                var i = 1
                while (key(path) in names || key(path) in directories) path = "$base (${++i}).md"
                add(path, note.raw.encodeToByteArray(throwOnInvalidSequence = true))
                for ((assetPath, asset) in assets) add(prefix + assetPath, asset.bytes())
            }
        }
        return notes.size <= 64 && names.size <= 320 && total <= MAX_PACKAGE
    }
}
