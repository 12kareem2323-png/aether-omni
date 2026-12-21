package io.github.kareem2323.aetheromni.core

import java.io.Closeable
import java.text.Normalizer
import java.util.Locale
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

private val sentenceBoundary = Regex("""(?<=[.!?])\s+(?=\p{L}|\p{N})""")

// Compare a paragraph as a whole and also its individual sentences. A
// worked example on the same line shouldn't hide a matching definition.
internal fun splitPassages(paragraphs: List<String>): List<String> {
    val result = LinkedHashSet(paragraphs)
    for (line in paragraphs) {
        for (part in sentenceBoundary.split(line)) {
            if (result.size >= 6) break
            part.asPassage()?.let(result::add)
        }
    }
    return result.toList()
}

private val noTopics = Regex(
    """(?im)^[ \t]*["']?(?:private["']?[ \t]*:[ \t]*["']?(?:true|yes|on|1)|(?:ai|aether_ai)["']?[ \t]*:[ \t]*["']?(?:off|false|no|0))["']?[ \t]*(?:#[^\n]*)?\r?$"""
)

/** Only literal prose can become evidence. Keep malformed YAML and opt-outs
 * out of the inference path, including when the current note is the query. */
internal fun Note.allowTopics(): Boolean {
    if (removed) return false
    val text = raw.removePrefix("\uFEFF")
    if (!text.startsWith("---\n") && !text.startsWith("---\r\n")) return true
    val header = text.substring(0, text.length - body.length)
    return header.length > 4 && header.count { it == '\n' } >= 2 && !noTopics.containsMatchIn(header)
}

internal fun String.asPassage(): String? {
    if (length !in 12..16_384 || contains("://") || contains("<!--") || contains("-->") ||
        contains("[[") || contains('\u0060') || contains("](")) return null
    val row = trim()
    if (row.startsWith('#') || row.startsWith('!') || startsWith("    ") || row == "- [ ] Review these notes") return null
    val exact = row.take(380).dropLastWhile(Char::isHighSurrogate)
    return exact.takeIf { it.count(Char::isLetter) >= 12 }
}

/** IDs follow the uncased BERT vocabulary used by both mobile companions. */
class WordPiece(vocabulary: List<String>) {
    private val ids = vocabulary.withIndex().associate { it.value to it.index }
    init {
        require(vocabulary.size == 30522 && ids["[CLS]"] == 101 && ids["[SEP]"] == 102 && ids["[UNK]"] == 100)
    }

    fun tokenize(sentence: String): LongArray {
        val text = Normalizer.normalize(sentence.lowercase(Locale.ROOT), Normalizer.Form.NFD)
        val result = ArrayList<Int>(96)
        val word = StringBuilder()
        result += 101
        fun flush() {
            if (word.isEmpty()) return
            val value = word.toString()
            word.clear()
            if (result.size >= 255) return
            ids[value]?.let { result += it; return }
            if (value.length > 100) { result += 100; return }
            val pieces = ArrayList<Int>()
            var start = 0
            while (start < value.length) {
                var end = value.length
                while (end > start) {
                    val piece = (if (start == 0) "" else "##") + value.substring(start, end)
                    val id = ids[piece]
                    if (id != null) { pieces += id; break }
                    end--
                }
                if (end == start) { result += 100; return }
                start = end
            }
            result.addAll(pieces.take(255 - result.size))
        }
        for (c in text) {
            if (result.size >= 255) break
            when {
                c.isWhitespace() -> flush()
                c.category == CharCategory.NON_SPACING_MARK || c.isISOControl() -> continue
                c.isLetterOrDigit() && c.code !in 0x3400..0x9fff -> word.append(c)
                else -> {
                    flush()
                    if (result.size < 255) result += ids[c.toString()] ?: 100
                }
            }
        }
        flush()
        result += 102
        return LongArray(result.size) { result[it].toLong() }
    }
}

interface SentenceModel : Closeable {
    fun vector(passage: String): FloatArray
}

data class TopicMatch(val note: Note, val here: String, val there: String, val score: Float)
data class TopicResult(val checked: Int, val eligible: Int, val matches: List<TopicMatch>)

/** The model estimates similarity only. No generated text, edits or persistent
 * index. Memory is bounded by a single visit to the connections sheet. */
class TopicRanker(private val model: SentenceModel) {
    private val cache = LinkedHashMap<String, FloatArray>(256, .75f, true)
    private suspend fun encode(passage: String): FloatArray {
        currentCoroutineContext().ensureActive()
        cache[passage]?.let { return it }
        if (cache.size >= 256) cache.remove(cache.keys.first())
        return model.vector(passage).also { vector ->
            require(vector.size == 384 && vector.all(Float::isFinite))
            cache[passage] = vector
        }
    }

    suspend fun find(from: Note, pages: List<Note>, progress: (Int, Int) -> Unit = { _, _ -> }): TopicResult {
        val source = from.index.passages
        if (source.isEmpty()) return TopicResult(0, 0, emptyList())
        val eligible = pages.filter { it.id != from.id && !it.removed && it.index.passages.isNotEmpty() }
        val targets = eligible.sortedByDescending { it.updated }.take(48)
        if (targets.isEmpty()) return TopicResult(0, 0, emptyList())
        progress(0, targets.size)
        val queries = source.map { encode(it) }
        val found = mutableListOf<TopicMatch>()
        for ((i, page) in targets.withIndex()) {
            var best: TopicMatch? = null
            for (line in page.index.passages) {
                val target = encode(line)
                for ((j, query) in queries.withIndex()) {
                    var score = 0f
                    for (k in query.indices) score += query[k] * target[k]
                    if (best == null || score > best.score) {
                        best = TopicMatch(page, source[j], line, score)
                    }
                }
            }
            best?.let(found::add)
            progress(i + 1, targets.size)
        }
        val ordered = found.sortedByDescending { it.score }
        val suggestions = ordered.filterIndexed { i, hit ->
            // Keep close matches. Allow a less literal top result only if
            // it clearly leads a comparison with several other pages.
            hit.score >= .52f || (i == 0 && hit.score >= .35f && ordered.size >= 4 &&
                hit.score - ordered[1].score >= .07f)
        }
        return TopicResult(targets.size, eligible.size, suggestions.take(5))
    }
}
