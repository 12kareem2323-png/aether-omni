package io.github.kareem2323.aetheromni.core

import kotlin.test.*

class ReadingTest {
    @Test fun projectsMarkdownWithoutChangingUtf16OrFrontmatter() {
        val original = "\uFEFF---\r\nunit: 28 # Keep this\r\n---\r\n# Class\r\n\r\n## Loads 🧲\r\n\r\n" +
            "Compare **moments** with [[Résumé#Ways|this example]].\r\n- [ ] Find the reaction.\r\n"
        val page = Note(raw = original)
        val rows = page.reading(page.parts().single())
        assertEquals(listOf("Loads 🧲","Compare **moments** with [[Résumé#Ways|this example]].","Find the reaction."),
            rows.map { it.text })
        assertEquals(ReadingLine.Kind.Section, rows.first().kind)
        assertEquals(listOf("Compare ", "moments", " with ", "this example", "."), rows[1].spans().map { it.text })
        assertEquals("Résumé", rows[1].spans()[3].target)
        val checked = page.toggle(rows.last().task!!)
        assertEquals(original.replace("[ ]", "[x]"), checked.raw)
        assertEquals(original, page.raw)
    }

    @Test fun neverLinksInsideCodeOrComments() {
        val tick = 96.toChar().toString()
        val note = blankNote("Examples", "~~~md\n- [ ] [[Link]]\n~~~\n" +
            "${tick}[[Example]]${tick} [[Real]]\n<!--\n[[Private]]\n-->\n\\[[Escaped]]\n")
        val rows = note.reading(note.parts().single())
        assertEquals(ReadingLine.Kind.Code, rows.first().kind)
        assertTrue(rows.none { it.task != null })
        assertEquals(listOf("Real"), rows.flatMap { it.spans() }.mapNotNull { it.target })
    }

    @Test fun respectsDrawingOffsetsAndLongSource() {
        val path = "_assets/Whiteboards/test.engboard"
        val n = blankNote("Test", "Before\n[Whiteboard](<$path>)\n- [x] After")
            .copy(assets = mapOf(path to Asset.Imported(byteArrayOf())))
        val last = n.reading(n.parts().last()).last()
        assertTrue(last.task!!.done)
        assertTrue(n.toggle(last.task).body.endsWith("- [ ] After"))
        val longPage = blankNote("Large", "Test\n".repeat(310))
        val fallback = longPage.reading(longPage.parts().single()).single()
        assertEquals(ReadingLine.Kind.Source, fallback.kind)
        assertEquals(longPage.body, fallback.text)
    }

    @Test fun linkNavigationNeedsOneLiveTarget() {
        val pages = listOf(blankNote("Résumé"), blankNote("Resume"))
        assertEquals(2, linkCandidates("resume", pages).size)
        assertEquals(pages[0], linkCandidates("resume", listOf(pages[0], pages[1].copy(removed = true))).single())
        assertTrue(linkCandidates("absent", pages).isEmpty())
    }
}
