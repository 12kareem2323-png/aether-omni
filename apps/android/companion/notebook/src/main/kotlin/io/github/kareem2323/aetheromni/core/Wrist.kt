package io.github.kareem2323.aetheromni.core

import java.nio.ByteBuffer
import java.util.Base64
import java.util.UUID
import java.util.zip.CRC32

/** A reviewable, offline copy. QR contents are readable by anyone in view.
 * No URLs, file paths, system actions or credentials are accepted. */
data class WristEntry(val id: String, val kind: Kind, val text: String) {
    enum class Kind { NOTE, TASK, DONE }
    init {
        require(id.matches(idPattern))
        require(text.isNotBlank() && text.length <= 500 && text.none { it.isISOControl() && it != '\n' })
    }

    fun asNote(): Note = when (kind) {
        Kind.NOTE -> blankNote("Watch note", text)
        Kind.TASK, Kind.DONE -> blankNote("Watch task",
            (if (kind == Kind.DONE) "- [x] " else "- [ ] ") + text.replace('\n',' '))
    }.copy(receipt = "wrist/$id")

    /**
     * The watch uses a fixed heading to remember the entry type. On a larger
     * screen give the reviewed copy a linkable heading without editing its body.
     * Reserve titles in Deleted too, so restoring a note keeps links unambiguous.
     */
    fun receivedNote(pages: List<Note>): Note {
        val incoming = asNote()
        val label = text.lineSequence().map { it.trim() }.first { it.isNotEmpty() }
            .map { if (it in "[]#|" || it.isWhitespace()) ' ' else it }.joinToString("")
            .split(' ').filter(String::isNotBlank).joinToString(" ")
            .take(64).dropLastWhile(Char::isHighSurrogate).trimEnd().trimEnd('\\').trimEnd()
            .ifBlank { incoming.title }
        val used = pages.mapTo(mutableSetOf()) { normalized(it.title) }
        var title = label
        var ordinal = 1
        while (normalized(title) in used) title = "$label (${++ordinal})"
        return incoming.rename(title)
    }

    fun toggleOnWatch(note: Note): Note {
        require(note.id == id && kind != Kind.NOTE)
        return note.body(note.body.replaceRange(3, 4, if (kind == Kind.DONE) " " else "x"))
    }

    private fun payload(): String {
        val uuid = UUID.fromString(id)
        val data = text.encodeToByteArray(throwOnInvalidSequence = true)
        val bytes = ByteBuffer.allocate(17 + data.size)
            .putLong(uuid.mostSignificantBits).putLong(uuid.leastSignificantBits)
            .put(kind.ordinal.toByte()).put(data).array()
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
    }

    fun frames(): List<String> {
        val value = payload()
        val checksum = crc(value)
        val parts = value.chunked(PART_SIZE)
        return parts.mapIndexed { index, part -> "AETH1:$checksum:${index + 1}:${parts.size}:$part" }
    }

    companion object {
        fun from(note: Note): WristEntry {
            // On the wrist the user's words are literal. A quoted Markdown comment
            // or another checkbox inside a task must survive a round trip.
            val body = note.body
            val kind = when {
                note.title != "Watch task" -> Kind.NOTE
                body.startsWith("- [x] ") -> Kind.DONE
                body.startsWith("- [ ] ") -> Kind.TASK
                else -> Kind.NOTE
            }
            return WristEntry(note.id, kind, if (kind == Kind.NOTE) body else body.drop(6))
        }

        internal fun decode(value: String): WristEntry {
            val data = ByteBuffer.wrap(Base64.getUrlDecoder().decode(value))
            require(data.remaining() >= 18)
            val id = UUID(data.long, data.long).toString().uppercase()
            val kind = Kind.entries.getOrNull(data.get().toInt()) ?: error("Unknown entry")
            val bytes = ByteArray(data.remaining())
            data.get(bytes)
            return WristEntry(id, kind, bytes.decodeToString(throwOnInvalidSequence = true))
        }
    }
}

private const val PART_SIZE = 96
private fun crc(value: String) = CRC32().apply { update(value.toByteArray()) }.value.toString(16)

/** Chunks can arrive in any order. A different entry requires an explicit reset. */
data class Scan(val checksum: String = "", val count: Int = 0, val parts: Map<Int, String> = emptyMap()) {
    val complete get() = count > 0 && parts.size == count

    fun add(text: String): Scan {
        require(text.length <= 128)
        val fields = text.split(':')
        require(fields.size == 5 && fields[0] == "AETH1" && fields[1].matches(Regex("[0-9a-f]{1,8}")))
        val index = fields[2].toInt()
        val total = fields[3].toInt()
        require(total in 1..22 && index in 1..total)
        require((count == 0 || (count == total && checksum == fields[1])))
        require(fields[4].matches(Regex("[A-Za-z0-9_-]{1,$PART_SIZE}")))
        require(index !in parts || parts[index] == fields[4])
        return copy(checksum = fields[1], count = total, parts = parts + (index to fields[4]))
    }

    fun entry(): WristEntry {
        require(complete)
        val value = (1..count).joinToString("") { parts.getValue(it) }
        require(crc(value) == checksum)
        return WristEntry.decode(value)
    }
}
