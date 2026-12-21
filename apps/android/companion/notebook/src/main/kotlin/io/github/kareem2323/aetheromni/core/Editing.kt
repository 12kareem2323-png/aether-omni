package io.github.kareem2323.aetheromni.core

/** A text part exists both before and after every embedded attachment, even an
 * empty one. Offsets come from the latest snapshot, never from a stale view. */
data class TextPart(val start: Int, val end: Int, val embed: Embed?) {
    fun value(body: String) = body.substring(start, end)
}

fun Note.parts(): List<TextPart> = buildList {
    var start = 0
    for (embed in embeds) {
        // The line break separating text from a link belongs to the attachment.
        // Typing in the empty field above it must never turn the link into prose.
        var end = embed.start
        if (end > start && body[end - 1] == '\n') {
            end--
            if (end > start && body[end - 1] == '\r') end--
        }
        add(TextPart(start, end, embed))
        start = embed.end
    }
    add(TextPart(start, body.length, null))
}

data class EditorChange(val note: Note, val part: Int, val caret: Int)

fun Note.replace(part: Int, from: Int, to: Int, text: String, caretOffset: Int = text.length): EditorChange {
    val region = parts()[part]
    require(from in 0..to && to <= region.end - region.start && caretOffset in 0..text.length)
    val value = region.value(body).replaceRange(from, to, text)
    return editPart(region, value).at(region.start + from + caretOffset)
}

fun Note.editPart(region: TextPart, value: String): Note {
    val end = region.embed?.start ?: region.end
    val separator = when {
        region.embed == null || value.isEmpty() -> ""
        end > region.end -> body.substring(region.end, end)
        else -> newline
    }
    return body(body.replaceRange(region.start, end, value + separator))
}

private fun Note.at(offset: Int): EditorChange {
    val regions = parts()
    val part = regions.indexOfLast { it.start <= offset }.coerceAtLeast(0)
    val r = regions[part]
    return EditorChange(this, part, offset.coerceIn(r.start, r.end) - r.start)
}

fun Note.insertBoard(part: Int, from: Int, to: Int, board: Board): EditorChange {
    val before = parts()[part].start + from
    val gap = if (before > 0 && body[before - 1] != '\n') newline else ""
    val header = gap + board.link + newline
    val region = parts()[part]
    require(from in 0..to && to <= region.end - region.start)
    val result = body.replaceRange(before, region.start + to, header)
    return withBoard(board).body(result).at(before + header.length)
}

fun Note.unlink(embed: Embed): EditorChange {
    require(embed in embeds)
    return body(body.removeRange(embed.start, embed.end)).at(embed.start)
}

fun Note.hasLinkTitle() = title.isNotBlank() && title.length <= 240 &&
    title.none { it in "[]#|" || it.isISOControl() }

fun uniqueLink(note: Note, pages: List<Note>): String? {
    if (!note.hasLinkTitle() || note.removed) return null
    val name = normalized(note.title)
    return if (pages.count { !it.removed && normalized(it.title) == name } == 1) "[[${note.title}]]" else null
}

fun Note.appendLink(link: String): EditorChange? {
    val target = link.removePrefix("[[").removeSuffix("]]")
    if (removed || target.isBlank() || index.links.any { normalized(it) == normalized(target) }) return null
    val parts = parts()
    val end = parts.last().value(body).length
    val separator = if (body.isEmpty() || body.endsWith('\n')) "" else newline.repeat(2)
    val result = replace(parts.lastIndex, end, end, separator + link)
    return result.takeIf { target in it.note.index.links }
}

enum class Insert(val command: String) {
    Board("whiteboard"), Task("task"), Heading("heading"), Bullet("list"), Today("date"),
    Link("link"), Bold("bold"), Quote("quote"), Divider("divider"), Code("code")
}

data class Slash(val start: Int, val options: List<Insert>)

/** Only activate slash commands at line start in prose. A path in a sentence
 * or an example inside a code fence stays literal. */
fun slash(line: String, caret: Int): Slash? {
    if (caret !in 1..line.length) return null
    val start = line.lastIndexOf('\n', caret-1) + 1
    if (start >= caret || line[start] != '/' || caret - start > 12) return null
    val word = line.substring(start + 1, caret)
    val choices = Insert.entries.filter { it.command.startsWith(word, ignoreCase = true) }
    if (choices.isEmpty()) return null
    val fences = line.substring(0, start).lineSequence().count {
        val s = it.trimStart()
        s.startsWith("~~~") || s.startsWith("\u0060\u0060\u0060")
    }
    return if (fences % 2 != 0) null else Slash(start, choices)
}
