package io.github.kareem2323.aetheromni.core

import kotlin.test.*

class EditingTest {
    @Test fun typingRightAboveAnAttachmentKeepsTheLinkOnItsOwnLine() {
        val first = blankNote().insertBoard(0,0,0,Board()).note
        val edited = first.editPart(first.parts()[0],"First")
        assertEquals(1, edited.embeds.size)
        assertEquals("First", edited.parts()[0].value(edited.body))
        val other = edited.replace(0, 5, 5, " line").note
        assertEquals("First line\n" + first.body, other.body)
        val cleared = other.editPart(other.parts()[0],"")
        assertEquals(first.raw, cleared.raw)
        val twice = cleared.insertBoard(0,0,0,Board()).note
        val between = twice.replace(1,0,0,"Between").note
        assertEquals(2, between.embeds.size)
        assertEquals("Between", between.parts()[1].value(between.body))
    }

    @Test fun separateBoardLinesSurviveEditingInWindowsDocuments() {
        val n = Note(raw = "# Load\r\n\r\nForce")
        val b = Board()
        val page = n.insertBoard(0, 5, 5, b).note
        val result = page.replace(0, 0, 5, "Torque").note
        assertEquals("# Load\r\n\r\nTorque\r\n" + b.link + "\r\n", result.raw)
    }

    @Test fun writeDrawThenWriteUnderneath() {
        val initial = blankNote("Physics","force\n/whiteboard\nnext")
        val ink = Board()
        val change = initial.insertBoard(0,6,18,ink)
        assertEquals(1, change.part)
        assertEquals(0, change.caret)
        val next = change.note.replace(1,0,0,"This comes ")
        assertEquals("force\n" + ink.link + "\nThis comes next", next.note.body)
        val second = next.note.insertBoard(1,10,11,Board())
        assertEquals(2, second.part)
        assertEquals(3, second.note.parts().size)
        assertEquals("next", second.note.parts().last().value(second.note.body))
        val firstRemoved = second.note.unlink(second.note.embeds.first())
        assertEquals(1, firstRemoved.note.embeds.size)
    }

    @Test fun everyCaretIncludingTrailingEmptyLinesIsSafe() {
        val examples = listOf("", "\n", "line\n", "first\r\n\r\n", "/\n", "\n/whiteboard\n", "🛠\n\n")
        examples.forEach { s ->
            for (position in -1..s.length + 1) slash(s, position)
            if (s.endsWith('\n')) assertNull(slash(s, s.length))
        }
    }

    @Test fun slashCommandsStayOutOfProseAndExamples() {
        assertEquals(Insert.Board, slash("/wh",3)!!.options.single())
        assertNull(slash("abc/wh",6))
        assertNull(slash("~~~\n/wh",7))
        assertNull(slash("/folder/path",12))
        assertNotNull(slash("🌄\n/ta",6))
    }
}
