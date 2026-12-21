package io.github.kareem2323.aetheromni.core

import java.text.Normalizer
import java.util.Locale

/** Subjects live in local metadata, and travel as actual directories in an export.
 * A folder name is never used to open a file in the private notebook. */
object Folders {
    private val reserved = setOf("_assets", "__macosx", ".aether", ".git", ".obsidian")
    private val device = Regex("""(?i)(con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\..*)?""")
    private val invalid = Regex("""[\\:*?"<>|\p{Cc}\u202A-\u202E\u2066-\u2069]""")

    fun clean(path: String): String? {
        if (path.isEmpty()) return ""
        if (path.length > 190) return null
        val parts = Normalizer.normalize(path, Normalizer.Form.NFC).split('/').map { it.trim() }
        if (parts.size > 8 || parts.any {
            it.length !in 1..80 || it.endsWith('.') || it.startsWith('.') || invalid.containsMatchIn(it) ||
                device.matches(it) || it.lowercase(Locale.ROOT) in reserved || !it.isWellFormed()
        }) return null
        return parts.joinToString("/").takeIf { it.length <= 160 }
    }

    private fun String.isWellFormed() = runCatching { encodeToByteArray(throwOnInvalidSequence = true) }.isSuccess

    fun contains(scope: String?, folder: String): Boolean =
        scope == null || folder == scope || (scope.isNotEmpty() && folder.startsWith("$scope/"))

    /** Count descendants in each header. The empty name is the unfiled bucket. */
    fun counts(notes: List<Note>, deleted: Boolean = false): Map<String, Int> {
        val values = sortedMapOf<String, Int>()
        for (note in notes) {
            if (note.removed != deleted) continue
            var path = note.folder
            while (true) {
                values[path] = (values[path] ?: 0) + 1
                if ('/' !in path) break
                path = path.substringBeforeLast('/')
            }
        }
        return values
    }

    internal fun basename(note: Note): String {
        val label = invalid.replace(note.displayTitle.replace('/', ' '), " ").trim(' ', '.')
            .take(74).dropLastWhile { it.isHighSurrogate() }.trimEnd(' ', '.')
        return when {
            label.isBlank() -> "Note"
            device.matches(label) || label.startsWith("._") -> "Note - $label"
            else -> label
        }
    }
}
