package io.github.kareem2323.aetheromni.core

import kotlinx.coroutines.runBlocking
import kotlin.test.*

class TopicsTest {
    private val statement = "A longer lever reduces the force needed to lift the same load."

    @Test fun noModelInputFromPrivateRemovedOrIncompleteNotes() {
        for (flag in listOf("private: true", "ai: off", "aether_ai: no", "PRIVATE: YES # local", "'private': 'true'")) {
            val n = Note(raw = "\uFEFF---\r\n$flag\r\n---\r\n# Lever\r\n\r\n$statement")
            assertTrue(n.index.passages.isEmpty(), flag)
            assertTrue(n.index.matches("longer lever"))
        }
        assertTrue(Note(raw = "---\nclass: Engineering\n$statement").index.passages.isEmpty())
        assertTrue(blankNote("Mechanical advantage",statement).copy(removed = true).index.passages.isEmpty())
        val page = blankNote("Examples", "~~~\n$statement\n~~~\n<!-- $statement -->\n[[$statement]]\nhttps://example.com/some-long-words")
        assertTrue(page.index.passages.isEmpty())
    }

    @Test fun exactExcerptsOnlyAndNoDuplicateReferences() {
        val b = blankNote("Load", "First small example. $statement")
        assertTrue(statement in b.index.passages)
        assertTrue(b.index.passages.all { it in b.raw })
        val a = blankNote("Beam", "Make a prediction")
        assertNull(uniqueLink(b, listOf(a,b,b.copy(id = newId(), raw = "# LOAD"))))
        val link = assertNotNull(uniqueLink(b, listOf(a,b)))
        val changed = assertNotNull(a.appendLink(link)).note
        assertEquals("Make a prediction\n\n[[Load]]", changed.body)
        assertNull(changed.appendLink(link))
        assertNull(a.body("~~~\nexample").appendLink(link))
        assertNull(a.body("<!--").appendLink(link))
        assertEquals(listOf("Load"), changed.index.links)
    }

    @Test fun boundedRankingReusesEmbeddingsAndKeepsOriginalSource() = runBlocking {
        var calls = 0
        val source = blankNote("Questions", "Why does a longer bar make it easier to lift?")
        val pages = List(65) { blankNote("Example $it", statement).copy(updated = it.toLong()) }
        val ranker = TopicRanker(object : SentenceModel {
            override fun vector(passage: String): FloatArray {
                calls++
                return FloatArray(384).also { it[0] = 1f }
            }
            override fun close() = Unit
        })
        val result = ranker.find(source, pages + source + pages.first().copy(removed = true))
        assertEquals(48, result.checked)
        assertEquals(65, result.eligible)
        assertEquals(5, result.matches.size)
        assertEquals("Example 64", result.matches.first().note.title)
        assertTrue(result.matches.all { it.here == source.body && it.there == statement })
        assertEquals(2, calls)
        assertTrue(ranker.find(source.copy(removed = true), pages).matches.isEmpty())
        assertEquals(2, calls)
    }
}
