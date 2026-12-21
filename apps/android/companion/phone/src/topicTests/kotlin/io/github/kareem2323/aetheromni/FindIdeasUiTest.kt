package io.github.kareem2323.aetheromni

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import io.github.kareem2323.aetheromni.core.*
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class FindIdeasUiTest {
    @get:Rule val ui = createAndroidComposeRule<MainActivity>()

    @Test fun reviewBeforeInsertingLinkWithRealModel() {
        val db = (ui.activity.application as AetherApp).library
        ui.waitUntil(10_000) { db.state.value.ready }
        val case = newId().take(6)
        val target = db.save(blankNote("Momentum $case", "Momentum is the product of mass and velocity."))
        val current = db.save(blankNote("Question $case", "How do you calculate momentum from velocity and mass?"))
        ui.waitUntil(10_000) { db.state.value.pending.isEmpty() }
        ui.onNodeWithContentDescription("Search notes").performTextReplacement(case)
        ui.waitUntil(8_000) { ui.onAllNodesWithText(current.title).fetchSemanticsNodes().isNotEmpty() }
        ui.onNodeWithText(current.title).performClick()
        ui.onNodeWithContentDescription("Connections").performClick()
        ui.onNodeWithText("Find related ideas").performClick()
        ui.waitUntil(30_000) { ui.onAllNodesWithText("Add link").fetchSemanticsNodes().isNotEmpty() }
        ui.onAllNodesWithText(current.body).onFirst().assertExists()
        ui.onAllNodesWithText(target.body).onFirst().assertExists()
        assertEquals(current.raw, db.state.value.get(current.id)!!.raw)
        ui.onAllNodesWithText("Add link").onFirst().performScrollTo().performClick()
        ui.waitUntil(10_000) { target.title in db.state.value.get(current.id)!!.index.links }
        assertEquals(target.raw, db.state.value.get(target.id)!!.raw)
    }
}
