package io.github.kareem2323.aetheromni

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.text.TextRange
import io.github.kareem2323.aetheromni.core.*
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

/** Runs against the isolated .debug package on a disposable phone, foldable or tablet. */
class NotebookUiTest {
    @get:Rule val ui = createAndroidComposeRule<MainActivity>()

    private val library get() = (ui.activity.application as AetherApp).library

    private fun node(matcher: SemanticsMatcher): SemanticsNodeInteraction {
        ui.waitUntil(12_000) { ui.onAllNodes(matcher).fetchSemanticsNodes().isNotEmpty() }
        return ui.onAllNodes(matcher).onFirst()
    }
    private fun control(description: String) = node(hasContentDescription(description))
    private fun label(title: String) = node(hasText(title))
    private fun create(title: String) {
        control("Library menu").performClick()
        node(hasText("New note") and hasAnyAncestor(isPopup())).performClick()
        control("Note title").performClick().performTextInput(title)
        control("Note title").performImeAction()
        control("Note body").assertIsFocused()
    }
    private fun saved(title: String): Note {
        val db = library
        ui.waitUntil(12_000) {
            db.state.value.run { notes.any { it.title == title && it.id !in pending && it.id !in failures } }
        }
        return db.state.value.notes.first { it.title == title }
    }

    @Test fun readModeFollowsAnAliasAndChecksOnlyTheRealTask() {
        val suffix = newId().take(5)
        val detail = "Example $suffix"
        val home = "Study $suffix"
        val source = "## Questions\n- [ ] Find support B\n[[${detail}|See worked example]]\n~~~\n- [ ] Literal\n~~~"
        create(home)
        val db = library
        db.save(blankNote(detail, "The support carries 30 N."))
        control("Note body").performTextInput(source)
        control("Read note").performClick()
        label("Questions").assertIsDisplayed()
        node(isToggleable() and hasText("Find support B")).performClick()
        ui.waitUntil(12_000) { db.state.value.notes.firstOrNull { it.title == home }?.index?.done == 1 }
        assertEquals(source.replaceFirst("- [ ]", "- [x]"), saved(home).body)
        label("See worked example").performScrollTo().performTouchInput { click(Offset(18f, centerY)) }
        label("The support carries 30 N.").assertIsDisplayed()
        control("Return to notes").performClick()
        label("Questions").assertIsDisplayed()
        control("Edit note").performClick()
        control("Note body").assertTextContains("[[${detail}|See worked example]]", substring = true)
    }

    @Test fun moveToClassAndCreateAnotherNoteAfterResizing() {
        val title = "Lecture " + newId().take(6)
        val path = "Unit 28/" + newId().take(6)
        create(title)
        control("Note body").performTextInput("Recorded in class")
        control("Note menu").performClick()
        label("Move to folder").performClick()
        label("New folder").performClick()
        node(hasSetTextAction() and hasAnyAncestor(isDialog())).performTextReplacement(path)
        label("Move").performClick()
        assertEquals(path, saved(title).folder)
        control("Return to notes").performClick()
        control("Library menu").performClick()
        label("Folders").performClick()
        node(hasText(path) and hasAnyAncestor(hasContentDescription("Folder list"))).performScrollTo().performClick()
        control("Library menu").assertExists()
        ui.activityRule.scenario.recreate()
        val next = "Drawing " + newId().take(6)
        create(next)
        assertEquals(path, saved(next).folder)
        assertEquals("Recorded in class", saved(title).body)
        control("Return to notes").performClick()
        control("Choose folder").performScrollTo().performClick()
        label("All folders").performClick()
        control("Search notes").performTextReplacement(title)
        label(title).assertExists()
    }

    @Test fun shareTextNeedsReviewAndKeepsTheOriginalWording() {
        val title = "Shared " + newId().take(6)
        val quote = "An exact quotation.\nhttps://example.org/notes?chapter=2"
        val db = library
        ui.waitUntil(10_000) { db.state.value.ready }
        val before = db.state.value.notes.size
        fun share() = ui.activityRule.scenario.onActivity { activity ->
            activity.startActivity(android.content.Intent(activity, MainActivity::class.java)
                .setAction(android.content.Intent.ACTION_SEND)
                .setType("text/plain")
                .putExtra(android.content.Intent.EXTRA_SUBJECT, title)
                .putExtra(android.content.Intent.EXTRA_TEXT, quote))
        }
        share()
        label("Cancel").performClick()
        ui.waitForIdle()
        assertEquals(before, db.state.value.notes.size)
        share()
        label("Create note").performClick()
        assertEquals(quote, saved(title).body)
        assertEquals(before + 1, db.state.value.notes.size)
    }

    @Test fun darkPaperIsRetainedWithTheOriginalStroke() {
        val title = "Night diagram " + newId().take(6)
        create(title)
        control("Whiteboard").performClick()
        control("Choose paper").performClick()
        label("Dark board").performScrollTo().performClick()
        control("Sketch · $title").performTouchInput {
            swipe(Offset(width * .25f, centerY), Offset(width * .75f, centerY), 200L)
        }
        control("Back to note").performClick()
        val page = saved(title)
        val board = page.drawing(page.embeds.single().path)
        assertEquals("Dark board", board.paper)
        val stroke = board.marks.single()
        assertEquals(0xff1c3050.toInt(), stroke.argb)
        assertEquals(0xffeff4ff.toInt(), board.displayInk(stroke.argb))
    }

    @Test fun penOnlyModeKeepsFingerTouchesOffPaper() {
        val title = "Drawing " + newId().take(6)
        create(title)
        control("Whiteboard").performClick()
        val sheet = control("Sketch · $title")
        control("Choose paper").performClick()
        label("Draw with pen only").performClick()
        sheet.performTouchInput { click(center) }
        control("Undo stroke").assertIsNotEnabled()
        label("Allow touch").performClick()
        sheet.performTouchInput { click(center) }
        control("Undo stroke").assertIsEnabled()
        control("Back to note").performClick()
        val page = saved(title)
        assertEquals(1, page.drawing(page.embeds.single().path).marks.size)
    }

    @Test fun writeDrawContinueAndRecreate() {
        val title = "Forces " + newId().take(6)
        create(title)
        control("Note body").performTextInput("Check the load\n/whiteboard")
        control("Note body").performTextInput("\n")
        control("Sketch · $title").performTouchInput {
            swipe(Offset(width * .25f, centerY), Offset(width * .75f, centerY), 350L)
        }
        control("Undo stroke").assertIsEnabled().performClick()
        control("Redo stroke").assertIsEnabled().performClick()
        control("Back to note").performClick()
        control("Text below drawing 1").performScrollTo().performClick().performTextInput("- [ ] Check both reactions")
        control("Page tasks").performClick()
        label("Check both reactions").performClick()
        control("Close").performClick()
        val page = saved(title)
        assertTrue(page.index.tasks.single().done)
        assertEquals(1, page.drawing(page.embeds.single().path).marks.size)
        assertEquals("Check the load", page.parts().first().value(page.body))
        ui.activityRule.scenario.recreate()
        label("1 of 1 tasks").assertExists()
        control("Return to notes").performClick()
        control("Search notes").performTextInput(title.substringAfter(' '))
        label(title).performClick()
        control("Text below drawing 1").assertTextContains("Check both reactions", substring = true)
    }

    @Test fun insertingABoardPreservesTheSelectionAndUndoRestoresOnlyTheLink() {
        val title = "Selection " + newId().take(6)
        create(title)
        val words = "Remember this"
        control("Note body").performTextInput(words)
        control("Note body").performTextInputSelection(TextRange(0, words.length))
        control("Whiteboard").performScrollTo().performClick()
        control("Back to note").performClick()
        control("Note body").assertTextContains(words)
        control("Remove from note").performScrollTo().performClick()
        label("Remove").performClick()
        label("Undo").performClick()
        assertEquals(1, saved(title).embeds.size)
        control("Note body").assertTextContains(words)
    }

    @Test fun privacyPolicyOpensAndClosesOfflineWithoutChangingTheNotebook() {
        ui.waitUntil(12_000) { library.state.value.ready }
        val previous = library.state.value.notes.map { it.id }
        control("Library menu").performClick()
        label("Privacy policy").performScrollTo().performClick()
        label("Your notebook").assertIsDisplayed()
        label("Deleting your data").performScrollTo().assertIsDisplayed()
        label("Open policy in browser").performScrollTo().assertIsDisplayed()
        control("Close").performClick()
        control("Library menu").assertIsDisplayed()
        assertEquals(previous, library.state.value.notes.map { it.id })
    }

    @Test fun themeAndReducedMotionKeepManualBeamControls() {
        control("Library menu").performClick()
        label("Appearance").performClick()
        label("Sticker Book").performClick()
        val switch = node(hasContentDescription("Motion") and isToggleable())
        if (switch.fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.ToggleableState] ==
            androidx.compose.ui.state.ToggleableState.On) switch.performClick()
        switch.assertIsOff()
        control("Close").performClick()
        ui.activityRule.scenario.recreate()
        control("Library menu").performClick()
        node(hasText("Beam Lab") and hasAnyAncestor(isPopup())).performClick()
        label("Centre").performScrollTo().performClick()
        ui.onAllNodesWithText("Play").assertCountEquals(0)
        label("Keep in a new note").performScrollTo().performClick()
        label("0 of 2 tasks").assertExists()
        val page = saved(Beam(10).title)
        assertTrue("60 N upwards" in page.raw)
        assertTrue(page.drawing(page.embeds.single().path).marks.isNotEmpty())
        control("Note menu").performClick()
        label("Appearance").performClick()
        label("Blue Hour").performClick()
        node(hasContentDescription("Motion") and isToggleable()).assertIsOff().performClick()
        control("Close").performClick()
    }

    @Test fun restoreAndOfflineSearchAfterRecreatingTheActivity() {
        val title = "Énergie " + newId().take(6)
        create(title)
        control("Note body").performTextInput("électrique • الحركة")
        control("Note menu").performClick()
        label("Move to Deleted").performClick()
        control("Deleted").performClick()
        label(title).performClick()
        label("Restore note").performClick()
        assertFalse(saved(title).removed)
        control("Return to notes").performClick()
        control("Search notes").performTextReplacement("energie " + title.substringAfter(' ') + " الحركة")
        label(title).assertExists()
        ui.activityRule.scenario.recreate()
        label(title).assertExists()
    }
}
