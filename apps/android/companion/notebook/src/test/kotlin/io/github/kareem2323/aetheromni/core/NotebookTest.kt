package io.github.kareem2323.aetheromni.core

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.nio.file.Files
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.*

class NotebookTest {
    @Test fun darkBoardContrastDoesNotChangeExportedInkOrHighlighterAlpha() {
        val color = 0xff243347.toInt()
        val label = Mark("text", listOf(Point(30f, 50f)), color, text = "Support")
        val original = Board(paper = "Dark board", marks = listOf(label))
        val imported = Board.decode(original.encode())
        for (paper in listOf("Dark board", "Blueprint")) {
            val board = imported.copy(paper = paper)
            assertEquals(0xffeff4ff.toInt(), board.displayInk(board.marks.single().argb))
            assertEquals(0x619bcfff, board.displayInk(0x61345df0))
            assertEquals(0x61aa12af, board.displayInk(0x61aa12af))
            assertEquals(color, Board.decode(board.encode()).marks.single().argb)
        }
        assertEquals(color, imported.copy(paper = "Plain").displayInk(color))
    }

    @Test fun untouchedYamlAndCrLfRoundTrip() {
        val raw = "\uFEFF---\r\ntitle: test # untouched\r\n---\r\n# Café  \r\n\r\nأهلاً\r\n"
        val note = Note(raw = raw)
        assertEquals("Café", note.title)
        assertEquals("أهلاً\r\n", note.body)
        assertEquals(raw, note.body(note.body).raw)
        assertEquals(raw.replace("Café  ", "Water"), note.rename("Water").raw)
        assertEquals(raw + "# Heading", note.body(note.body + "# Heading").raw)
        val noH1 = Note(raw = "first line\nsecond line", fallback = "Résumé")
        assertEquals("Résumé", noH1.title)
        assertEquals("first line\nsecond line", noH1.body)
        assertEquals("# Plan\n\nfirst line\nsecond line", noH1.rename("Plan").raw)
    }

    @Test fun tasksAndLinksIgnoreExamplesAndPreserveInlineFormatting() {
        val n = Note(raw = "---\n- [ ] YAML\n---\n# Essay\n\n- [ ] Read [[Jane Eyre|the book]]\r\n" +
            "   * [X] Past [[Note#^x]]\n~~~md\n- [ ] code [[No]]\n~~~\n" +
            "<!--\n- [ ] hidden [[no]]\n-->\n`[[ignore]]` \\[[ignore]] [[真实]]")
        assertEquals(listOf(false, true), n.index.tasks.map { it.done })
        assertEquals(listOf("Jane Eyre", "Note", "真实"), n.index.links)
        val first = n.index.tasks.first()
        assertEquals(n.raw.replaceFirst("[ ] Read", "[x] Read"), n.toggle(first).raw)
        assertFailsWith<IllegalArgumentException> { n.body("another task").toggle(first) }
    }

    @Test fun unicodeAndTopicFilters() {
        val a = blankNote("Café design", "Voltage and current. [[Ohm]]\n- [ ] Read more\nأهلاً")
        val b = blankNote("Ohm", "Current, voltage and resistance")
        val c = blankNote("Private", "voltage current").copy(removed = true)
        assertTrue(a.index.matches("cafe current"))
        assertTrue(a.index.matches("أهلاً"))
        assertFalse(a.index.matches("cafeteria"))
        assertEquals(setOf(b.id), connections(a, listOf(a,b,c)).map { it.note.id }.toSet())
        assertTrue(connections(b, listOf(a,b,c)).first().incoming)
        assertTrue(connections(a, listOf(a,b,c)).first().outgoing)
        assertTrue(connections(a, listOf(a,b,b.copy(id = newId()))).none { it.outgoing })
    }

    @Test fun boardNotParsedInCodeOrForMissingAsset() {
        val b = Board()
        val n = blankNote("Plan", "before\n" + b.link + "\nafter\n\n~~~\n" + b.link + "\n~~~")
        assertTrue(n.embeds.isEmpty())
        val linked = n.withBoard(b)
        assertEquals("after\n\n~~~\n" + b.link + "\n~~~", linked.body.substring(linked.embeds.single().end))
        assertEquals(b.path, linked.embeds.single().path)
    }

    @Test fun everyLoadBalances() {
        for (step in 2..18) {
            val lab = Beam(step)
            assertEquals(120, lab.left + lab.right)
            assertEquals(12 * step, lab.right * 2)
            val note = lab.note()
            val board = Board.decode(note.assets.getValue(note.embeds.single().path).bytes())
            assertEquals(16, board.marks.size)
            assertTrue(board.marks.any { it.text == lab.left.toString() + " N" })
            assertEquals(2, note.index.tasks.size)
            assertTrue(note.body.contains(lab.moment.toString() + " N·m"))
        }
        assertFails { Beam(19) }
    }

    @Test fun storageSurvivesReopenAndExportsExactlyReferencedAssets() = withTempDir { dir ->
        val store = Notebook(dir)
        val note = Beam(5).note().copy(pinned = true)
        val n = note.withBoard(Board())
        store.write(n)
        val reloaded = store.read().notes.single()
        assertTrue(reloaded.pinned)
        assertEquals(note.raw, reloaded.raw)
        assertTrue(reloaded.assets.values.all { it is Asset.Stored })
        val buffer = ByteArrayOutputStream()
        Packages.export(listOf(reloaded), buffer)
        val imported = Packages.read("export.zip", buffer.toByteArray().inputStream()).single()
        assertNotEquals(note.id, imported.id)
        assertEquals(note.raw, imported.raw)
        assertEquals(note.assets.keys, imported.assets.keys)
        assertContentEquals(note.assets.values.single().bytes(), imported.assets.values.single().bytes())
        store.write(reloaded.copy(removed = true))
        assertTrue(store.read().notes.single().removed)
        store.write(reloaded)
        assertFalse(store.read().notes.single().removed)
    }

    @Test fun reimportPencilKitKeepingItsOpaqueOriginal() {
        val key = "sketch-" + newId()
        val name = "_assets/$key.png"
        val original = "_assets/$key.drawing"
        val raw = "# Apple\n\n![Sketch]($name)"
        val stream = archive("Note/Example.md" to raw, "Note/$name" to "image", "Note/$original" to "opaque")
        val n = Packages.read("Apple.zip", stream).single()
        assertEquals(name, n.embeds.single().path)
        assertEquals("opaque", n.assets.getValue(original).bytes().decodeToString())
        val buf = ByteArrayOutputStream()
        Packages.export(listOf(n), buf)
        val result = Packages.read("Copy.zip", buf.toByteArray().inputStream()).single()
        assertEquals(raw, result.raw)
        assertEquals("opaque", result.assets.getValue(original).bytes().decodeToString())
    }

    @Test fun refuseTraversalMalformedInputAndExpansion() {
        listOf("../one.md", "/two.md", "a//b.md", "c:\\bad.md", "a/../b.md").forEach {
            assertFails { Packages.read("x.zip", archive(it to "No")) }
        }
        assertFails { Packages.read("wrong.md", byteArrayOf(0xc0.toByte(), 0x80.toByte()).inputStream()) }
        assertFails { Packages.read("large.zip", archive("large.md" to "x".repeat(MAX_TEXT+1))) }
        assertFails { Packages.read("a.zip", archive("sub/name.md" to "A", "sub/Name.md" to "B")) }
        assertFails { Board.decode("""{"width":1e300,"elements":[]}""".toByteArray()) }
    }

    private fun archive(vararg entries: Pair<String,String>): ByteArrayInputStream {
        val stream = ByteArrayOutputStream()
        ZipOutputStream(stream).use { zip ->
            for ((name, text) in entries) {
                zip.putNextEntry(ZipEntry(name))
                zip.write(text.toByteArray())
                zip.closeEntry()
            }
        }
        return stream.toByteArray().inputStream()
    }

    private fun withTempDir(block: (java.io.File) -> Unit) {
        val dir = Files.createTempDirectory("aether-test").toFile()
        try { block(dir) } finally { dir.deleteRecursively() }
    }
}
