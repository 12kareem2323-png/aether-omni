package io.github.kareem2323.aetheromni.core

/** Reading is a projection of an immutable page. No formatted string is ever
 * written back to disk. Task offsets still refer to the original UTF-16 body. */
data class ReadingLine(
    val text: String,
    val kind: Kind = Kind.Text,
    val task: Task? = null,
    val gap: Boolean = false
) {
    enum class Kind { Text, Title, Section, Subhead, Quote, Code, Rule, Source }
}

private val rules = setOf("---", "***", "___")
private val headingLine = Regex("""^(#{1,6})[ \t]+(.+)$""")
private val bulletLine = Regex("""^([-*+])[ \t]+(.*)$""")

fun Note.reading(part: TextPart): List<ReadingLine> {
    val raw = part.value(body)
    // Bound the number of native views on long chapters. Raw text always
    // remains available, including unsupported syntax, blank lines and code.
    if (raw.length > 64 * 1024 || raw.count { it == '\n' } >= 300) {
        return listOf(ReadingLine(raw, ReadingLine.Kind.Source))
    }
    val tasks = index.tasks.asSequence().filter { it.offset in part.start until part.end }.associateBy { it.offset }
    var fence: Char? = null
    var length = 0
    var inComment = false
    var offset = part.start
    var blank = false
    return buildList {
        for (row in raw.split('\n')) {
            val line = row.removeSuffix("\r")
            val start = offset
            offset += row.length + 1
            val visible = line.trimStart()
            val head = visible.firstOrNull()
            if (fence != null) {
                val close = visible.takeWhile { it == fence }.length
                if (close >= length && visible.substring(close).isBlank()) {
                    fence = null
                } else add(ReadingLine(line, ReadingLine.Kind.Code))
                continue
            }
            if (inComment || "<!--" in visible) {
                if ("<!--" in visible) inComment = visible.lastIndexOf("<!--") > visible.lastIndexOf("-->")
                else if ("-->" in visible) inComment = false
                add(ReadingLine(line, ReadingLine.Kind.Source, gap = blank))
                blank = false
                continue
            }
            if (head == null) { blank = true; continue }
            if (head.code == 96 || head == '~') {
                val run = visible.takeWhile { it == head }.length
                if (run >= 3) {
                    fence = head
                    length = run
                    blank = true
                    continue
                }
            }
            val title = headingLine.matchEntire(visible)
            val task = line.indexOf('[').takeIf { it >= 0 }?.let { tasks[start + it + 1] }
            val bullet = bulletLine.matchEntire(visible)
            val space = blank && isNotEmpty()
            val style = when {
                task != null -> ReadingLine(task.label, task = task, gap = space)
                title != null -> ReadingLine(title.groupValues[2], when (title.groupValues[1].length) {
                    1 -> ReadingLine.Kind.Title
                    2 -> ReadingLine.Kind.Section
                    else -> ReadingLine.Kind.Subhead
                }, gap = space)
                visible.trimEnd() in rules -> ReadingLine("", ReadingLine.Kind.Rule, gap = space)
                visible.startsWith("> ") -> ReadingLine(visible.drop(2), ReadingLine.Kind.Quote, gap = space)
                bullet != null -> ReadingLine(line.take(line.length - visible.length) + "• " + bullet.groupValues[2], gap = space)
                else -> ReadingLine(line, gap = space)
            }
            add(style)
            blank = false
        }
    }
}

enum class InkStyle { Plain, Strong, InlineCode, PageLink }
data class ReadSpan(val text: String, val style: InkStyle = InkStyle.Plain, val target: String? = null)

private val strongSyntax = Regex("""(?<!\\)\*\*([^*\n]+)\*\*""")

/** Match a small, safe subset only. No raw HTML, remote images or automatic
 * external navigation. Literal inline code cannot become a notebook link. */
fun ReadingLine.spans(): List<ReadSpan> {
    if (kind == ReadingLine.Kind.Code || kind == ReadingLine.Kind.Source || text.length > 8192) {
        return listOf(ReadSpan(text))
    }
    val runs = mutableListOf<ReadSpan>()
    var start = 0
    var i = 0
    fun appendPlain() { if (start < i) runs.add(ReadSpan(text.substring(start, i))) }
    while (i < text.length && runs.size < 200) {
        if (text[i] == '\\') { i = (i + 2).coerceAtMost(text.length); continue }
        if (text[i].code == 96) {
            var end = i + 1
            while (end < text.length && text[end].code == 96) end++
            val mark = text.substring(i, end)
            val close = text.indexOf(mark, end)
            if (close < 0) break
            appendPlain()
            runs.add(ReadSpan(text.substring(end, close), InkStyle.InlineCode))
            i = close + mark.length
            start = i
            continue
        }
        val link = if (text.startsWith("[[", i)) linkSyntax.matchAt(text, i) else null
        if (link != null && link.groupValues[1].isNotBlank()) {
            val name = link.groupValues[1].trim()
            val alias = link.value.dropLast(2).substringAfter('|', "").trim().ifBlank { name }
            appendPlain()
            runs.add(ReadSpan(alias, InkStyle.PageLink, name))
            i = link.range.last + 1
            start = i
            continue
        }
        val bold = if (text.startsWith("**", i)) strongSyntax.matchAt(text, i) else null
        if (bold != null) {
            appendPlain()
            runs.add(ReadSpan(bold.groupValues[1], InkStyle.Strong))
            i = bold.range.last + 1
            start = i
            continue
        }
        i++
    }
    if (start < text.length) runs.add(ReadSpan(text.substring(start)))
    return runs
}

fun linkCandidates(title: String, pages: List<Note>): List<Note> {
    val key = normalized(title)
    if (key.isBlank()) return emptyList()
    return pages.asSequence().filter { !it.removed && normalized(it.title) == key }.take(2).toList()
}
