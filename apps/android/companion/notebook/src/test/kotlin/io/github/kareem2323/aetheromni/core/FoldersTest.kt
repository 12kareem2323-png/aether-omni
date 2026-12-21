package io.github.kareem2323.aetheromni.core

import java.io.ByteArrayOutputStream
import java.nio.file.Files
import java.util.zip.ZipInputStream
import kotlin.test.*

class FoldersTest {
    @Test fun safeSubjects() {
        assertEquals("Unit 28/Forces", Folders.clean(" Unit 28 / Forces "))
        assertEquals("نظري/طاقة", Folders.clean("نظري/طاقة"))
        for (s in listOf("..", "a/../b", "Folder//X", "/course", "empty/", "C:\\evil",
                "_ASSETS", "Course/_assets", "course/.git", "A/b.", "CON", "test\u0000", " \n ", "\uD800",
                "a/".repeat(9) + "b", "a".repeat(81))) assertNull(Folders.clean(s), s)
        assertFails { Packages.export(listOf(blankNote().copy(folder = "../trap")), ByteArrayOutputStream()) }
    }

    @Test fun foldersStayOutOfSourceAndCanBeMovedSearchedAndRestored() {
        val dir = Files.createTempDirectory("aether-folders").toFile()
        try {
            val source = "\uFEFF---\r\n# comment\r\ntitle: 'Lesson'\r\n---\r\n# Beam\r\n\r\n- [ ] Load\r\n"
            val a = Note(raw = source, folder = "Mécanique/Moments")
            val b = blankNote("Practical").copy(folder = "Mécanique")
            val c = blankNote().copy(folder = "Mécanique II")
            val d = blankNote("Spare")
            val notes = listOf(a, b, c, d, b.copy(removed = true))
            assertTrue(a.index.matches("MEcanique load Beam"))
            assertEquals(2, Folders.counts(notes)["Mécanique"])
            assertEquals(1, Folders.counts(notes, true)["Mécanique"])
            assertEquals(listOf(a,b), notes.filter { !it.removed && Folders.contains("Mécanique", it.folder) })
            assertEquals(listOf(d), notes.filter { Folders.contains("", it.folder) })
            val shelf = Notebook(dir)
            shelf.write(a)
            val reopened = Notebook(dir).read().notes.single()
            assertEquals(a.folder,reopened.folder)
            shelf.write(reopened.copy(folder = "Physics"))
            val moved = Notebook(dir).read().notes.single()
            assertEquals(source, moved.raw)
            assertEquals("Physics", moved.folder)
            assertFalse(moved.index.matches("Mecanique"))
        } finally { dir.deleteRecursively() }
    }

    @Test fun foldersAndLinksAndDuplicateTitlesSurviveZip() {
        val title = "Momentum"
        val a = blankNote(title,"Exact quote").copy(folder = "Year 1/Physics")
        val b = blankNote("Question","See [[Momentum]]").copy(folder = "Year 1")
        val c = blankNote("question","Same filename on a Mac").copy(folder = "Year 1")
        val d = blankNote("nul","Windows reserved name")
        val bytes = ByteArrayOutputStream()
        val pages = listOf(a,b,c,d)
        assertTrue(Packages.export(pages,bytes))
        val names = ZipInputStream(bytes.toByteArray().inputStream()).use { input ->
            generateSequence { input.nextEntry?.name }.toList()
        }
        assertEquals(listOf("Year 1/Physics/Momentum.md","Year 1/Question.md","Year 1/question (2).md","Note - nul.md"),names)
        val imports = Packages.read("study.zip",bytes.toByteArray().inputStream())
        assertEquals(pages.map { it.raw to it.folder }, imports.map { it.raw to it.folder })
        assertTrue(connections(imports[1], imports).any { it.outgoing && it.note.title == title })
    }

    @Test fun independentAssetsNeverClobberAnotherCopy() {
        val a = Beam(6).note().copy(folder = "Class")
        val path = a.embeds.single().path
        val b = a.copy(id = newId()).withBoard(a.drawing(path).copy(title = "Copy"))
        val bytes = ByteArrayOutputStream()
        Packages.export(listOf(a,b), bytes)
        val pages = Packages.read("study.zip",bytes.toByteArray().inputStream())
        assertEquals(listOf(a.title, "Copy"), pages.map { it.drawing(path).title })
        assertTrue(pages.all { Folders.contains(a.folder, it.folder) && it.raw == a.raw })
    }

    @Test fun overBudgetExportIsMarkedForDesktopOnly() {
        val stream = ByteArrayOutputStream()
        assertFalse(Packages.export(List(65) { blankNote("Lesson $it") }, stream))
        assertFails { Packages.read("x.zip",stream.toByteArray().inputStream()) }
    }
}
