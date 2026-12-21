package io.github.kareem2323.aetheromni.core

import java.text.Normalizer
import java.util.Locale
import java.util.UUID

const val MAX_TEXT = 512 * 1024
fun newId(): String = UUID.randomUUID().toString().uppercase(Locale.ROOT)
internal val idPattern = Regex("[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")

/** Keep the original source, including the UTF-8 BOM, YAML, CRLF and trailing spaces.
 * Android selections and all our text offsets count UTF-16 code units. */
data class Note(
    val id: String = newId(),
    val raw: String = "# \n\n",
    val fallback: String = "",
    val updated: Long = System.currentTimeMillis(),
    val pinned: Boolean = false,
    val removed: Boolean = false,
    val receipt: String? = null,
    val assets: Map<String, Asset> = emptyMap(),
    val folder: String = ""
) {
    private val parts by lazy { Header.read(raw) }
    internal val newline get() = parts.newline
    val title get() = parts.heading?.trim() ?: fallback
    val displayTitle get() = title.ifBlank { "Untitled" }
    val body by lazy { raw.substring(parts.contentOffset) }
    val index by lazy { Index.read(this) }
    val embeds get() = index.embeds

    fun rename(title: String): Note {
        val clean = title.replace('\r',' ').replace('\n',' ')
        val start = parts.start
        val edited = if (parts.heading != null) raw.replaceRange(start + 2, start + 2 + parts.heading!!.length, clean)
            else raw.substring(0, start) + "# " + clean + parts.newline.repeat(2) + body
        return copy(raw = edited)
    }

    fun body(value: String): Note {
        val prefix = raw.substring(0, parts.contentOffset)
        val gap = if (value.isNotEmpty() && parts.heading != null && !prefix.endsWith('\n')) parts.newline.repeat(2) else ""
        return copy(raw = prefix + gap + value)
    }

    fun toggle(task: Task): Note {
        require(index.tasks.contains(task)) { "This task changed. Try again." }
        return body(body.replaceRange(task.offset, task.offset + 1, if (task.done) " " else "x"))
    }

    fun withBoard(board: Board) = copy(assets = assets + (board.path to Asset.Drawing(board)))
}

fun blankNote(title: String = "", body: String = "") = Note().rename(title).body(body)
fun classNote(title: String) = blankNote(title, "## Key ideas\n\n\n## Questions\n\n\n## Next actions\n\n- [ ] ")

private data class Header(val start: Int, val contentOffset: Int, val heading: String?, val newline: String) {
    companion object {
        private val close = Regex("(?m)^(---|[.]{3})[ \\t]*(?:\\r?\\n|$)")
        fun read(raw: String): Header {
            val newline = if (raw.indexOf('\n').let { it > 0 && raw[it - 1] == '\r' }) "\r\n" else "\n"
            var start = if (raw.startsWith('\uFEFF')) 1 else 0
            if (raw.startsWith("---" + newline, start)) {
                close.find(raw, start + 3 + newline.length)?.let { start = it.range.last + 1 }
            }
            if (!raw.startsWith("# ", start)) return Header(start, start, null, newline)
            val end = raw.indexOf('\n', start).takeIf { it >= 0 } ?: raw.length
            val heading = raw.substring(start + 2, end).removeSuffix("\r")
            var body = (end + 1).coerceAtMost(raw.length)
            if (raw.startsWith("\r\n", body)) body += 2 else if (raw.startsWith("\n", body)) body++
            return Header(start, body, heading, newline)
        }
    }
}

data class Task(val offset: Int, val done: Boolean, val label: String)
data class Embed(val start: Int, val end: Int, val path: String) {
    val isBoard get() = path.endsWith(".engboard")
}

fun normalized(text: String): String =
    Normalizer.normalize(text, Normalizer.Form.NFKD).lowercase(Locale.ROOT).replace(marks, "")
private val marks = Regex("\\p{M}+")
private val words = Regex("[\\p{L}\\p{N}]{3,}")
private val stop = setOf("this","from","that","with","about","have","into","ideas","questions",
    "next","actions","class","and","the","are","you","for","what","which","how","was","why","new","your")
private val taskSyntax = Regex("""^[ \t]*[-*+] +\[([ xX])](?:[ \t]+(.*)|$)""")
internal val linkSyntax = Regex("""(?<!\\)\[\[([^\[\]#|]+)(?:#[^\[\]|]*)?(?:\|[^\[\]]*)?]]""")
private val boardSyntax = Regex("""^ *\[Whiteboard]\(<(_assets/Whiteboards/[a-zA-Z0-9_-]{1,100}\.engboard)>\) *$""")
private val previewSyntax = Regex("""^ *!\[[^]]*]\(<?(_assets/[a-zA-Z0-9_ -]{1,140}\.(?:png|jpg|jpeg|webp))>?\) *$""")
private val inline = Regex("`+[^`]*`+")
private val spaces = Regex("\\s+")
private val previewPrefix = Regex("^\\s*(?:#+|[-+*>](?: \\[[xX ]])?)\\s+")

data class Index(
    val tasks: List<Task>, val links: List<String>, val embeds: List<Embed>,
    val excerpt: String, private val search: String, val topics: Set<String>, val passages: List<String>
) {
    val done = tasks.count { it.done }
    fun matches(query: String) = matches(searchTerms(query))
    fun matches(terms: List<String>) = terms.all { it in search }


    companion object {
        fun searchTerms(query: String) = normalized(query).trim().split(spaces).filter { it.isNotEmpty() }.distinct()

        fun read(note: Note): Index {
            val text = note.body
            val tasks = mutableListOf<Task>()
            val links = linkedSetOf<String>()
            val embedded = mutableListOf<Embed>()
            val excerpt = StringBuilder()
            val passages = mutableListOf<String>()
            var start = 0
            var fence: Char? = null
            var ticks = 0
            var comment = false
            while (start < text.length) {
                val limit = text.indexOf('\n', start).takeIf { it >= 0 } ?: text.length
                val end = (limit + 1).coerceAtMost(text.length)
                val offset = start
                val line = text.substring(start, limit).removeSuffix("\r")
                start = end
                val trim = line.trimStart()
                if (trim.isEmpty()) continue
                if (comment) {
                    if ("-->" in line) comment = false
                    continue
                }
                val head = trim.first()
                if (head.code == 96 || head == '~') {
                    val run = trim.takeWhile { it == head }.length
                    if (run >= 3 && fence == null) {
                        fence = head
                        ticks = run
                        continue
                    }
                    if (head == fence && run >= ticks && trim.substring(run).isBlank()) {
                        fence = null
                        continue
                    }
                }
                if (fence != null) continue
                if ("<!--" in line) comment = line.lastIndexOf("<!--") > line.lastIndexOf("-->")
                val visible = line.substringBefore("<!--")
                if (visible.isBlank()) continue
                val path = (boardSyntax.matchEntire(line) ?: previewSyntax.matchEntire(line))?.groupValues?.get(1)
                if (path != null && path in note.assets) {
                    embedded.add(Embed(offset, end, path))
                    continue
                }
                taskSyntax.matchEntire(visible)?.let {
                    tasks += Task(offset + it.groups[1]!!.range.first, it.groupValues[1] != " ", it.groupValues[2].trim())
                }
                if ("[[" in visible) {
                    linkSyntax.findAll(visible.replace(inline, " ")).forEach {
                        val name = it.groupValues[1].trim()
                        if (name.isNotEmpty()) links.add(name)
                    }
                }
                if (passages.size < 3 && visible == line && !line.startsWith("    ")) {
                    line.asPassage()?.let(passages::add)
                }
                if (excerpt.length < 200) excerpt.append(visible.take(240).replace(previewPrefix, "")).append(' ')
            }
            val title = normalized(note.title)
            val search = title + "\n" + normalized(text)
            val topics = words.findAll(search.take(4000)).map { it.value }
                .filter { it !in stop && it.length <= 50 }.take(200).toSet()
            if (!note.allowTopics()) passages.clear()
            return Index(tasks, links.toList(), embedded, excerpt.toString().trim().take(200), search + "\n" + normalized(note.folder), topics, splitPassages(passages))
        }
    }
}

data class Connection(val note: Note, val incoming: Boolean, val outgoing: Boolean, val common: List<String>)

/** A transparent keyword comparison. Duplicated titles never create made-up links. */
fun connections(note: Note, all: List<Note>): List<Connection> {
    val pages = all.filter { !it.removed }
    val counts = pages.groupingBy { normalized(it.title) }.eachCount()
    fun targets(page: Note) = page.index.links.map(::normalized).filter { counts[it] == 1 }.toSet()
    val outbound = targets(note)
    val own = normalized(note.title)
    return pages.asSequence().filter { it.id != note.id }.mapNotNull { candidate ->
        val incoming = own in targets(candidate)
        val outgoing = normalized(candidate.title) in outbound
        val common = note.index.topics.intersect(candidate.index.topics).sortedByDescending { it.length }
        if (outgoing || incoming || common.size >= 2) Connection(candidate, incoming, outgoing, common) else null
    }.sortedWith(compareByDescending<Connection> { it.outgoing || it.incoming }.thenByDescending { it.common.size }).toList()
}
