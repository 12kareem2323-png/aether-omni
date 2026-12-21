package io.github.kareem2323.aetheromni.wear

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import io.github.kareem2323.aetheromni.core.*
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class WristUiTest {
    @get:Rule val ui = createAndroidComposeRule<MainActivity>()

    @Test fun canReadPolicyAndGoBackToSettingsWithoutAPhone() {
        ui.waitUntil(12_000) { ui.onAllNodesWithText("Take a note").fetchSemanticsNodes().isNotEmpty() }
        fun find(title: String): SemanticsNodeInteraction {
            repeat(18) {
                val matches = ui.onAllNodesWithText(title)
                if (matches.fetchSemanticsNodes().isNotEmpty() && matches.onFirst().isDisplayed()) {
                    return matches.onFirst()
                }
                ui.onRoot().performTouchInput { swipeUp(startY = height * .70f, endY = height * .32f, durationMillis = 360) }
            }
            return ui.onNodeWithText(title).assertIsDisplayed()
        }
        find("Settings").performClick()
        find("Privacy policy").performClick()
        find("Aether Omni for Wear OS").assertIsDisplayed()
        find("Privacy contact").assertIsDisplayed()
        find("Done").performClick()
        find("Settings").assertIsDisplayed()
        ui.onNodeWithText("Motion ", substring = true).assertExists()
    }

    @Test fun offlineTaskCompletionAndQrSurviveRecreation() {
        val db = (ui.activity.application as WatchApp).library
        ui.waitUntil(15_000) { db.state.value.ready }
        val task = WristEntry(newId(), WristEntry.Kind.TASK, "Beam " + newId().take(4))
        db.save(task.asNote().copy(id = task.id, receipt = null))
        ui.waitUntil(10_000) { ui.onAllNodesWithText(task.text).fetchSemanticsNodes().isNotEmpty() }
        ui.onNodeWithText(task.text).performClick()
        ui.onNodeWithText("Complete").performClick()
        ui.onNodeWithText("Completed").assertExists()
        ui.waitUntil(12_000) { task.id !in db.state.value.pending }
        assertFalse(task.id in db.state.value.failures)
        ui.activityRule.scenario.recreate()
        ui.onNodeWithText("Reopen").assertExists()
        ui.onNodeWithText("Show QR").performClick()
        ui.waitUntil(12_000) { ui.onAllNodesWithContentDescription("QR for this entry").fetchSemanticsNodes().isNotEmpty() }
        ui.onNodeWithContentDescription("QR for this entry").assertIsDisplayed().performClick()
        ui.onNodeWithText("Reopen").performClick()
        ui.onNodeWithText("Complete").assertExists()
        assertEquals(task, WristEntry.from(db.state.value.get(task.id)!!))
    }
}
