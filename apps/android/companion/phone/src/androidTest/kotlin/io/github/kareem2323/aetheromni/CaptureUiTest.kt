package io.github.kareem2323.aetheromni

import android.widget.FrameLayout
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import io.github.kareem2323.aetheromni.core.*
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class CaptureUiTest {
    @get:Rule val ui = createAndroidComposeRule<JotActivity>()

    @Test fun quickSketchAndTaskSurviveResizeAndStoreOnce() {
        val db = (ui.activity.application as AetherApp).library
        ui.waitUntil(15_000) { db.state.value.ready }
        val count = db.state.value.notes.size
        val text = "Resolve forces " + newId().take(7)
        ui.onNodeWithText("Save").assertIsNotEnabled()
        ui.onNodeWithContentDescription("Quick text").performTextInput(text)
        ui.onNodeWithContentDescription("Make task").performClick()
        ui.onNodeWithContentDescription("Draw").performClick()
        ui.onNodeWithContentDescription("Quick sketch").performTouchInput { click(center) }
        ui.activityRule.scenario.recreate()
        ui.onNodeWithContentDescription("Undo").assertIsEnabled().performClick()
        ui.onNodeWithContentDescription("Redo").performClick()
        ui.onNodeWithContentDescription("Write").performClick()
        ui.onNodeWithText(text).assertExists()
        ui.onNodeWithContentDescription("Close capture").performClick()
        ui.onNodeWithText("Keep writing").performClick()
        ui.onNodeWithText("Save").performClick()
        ui.waitUntil(12_000) { db.state.value.run { notes.size > count && pending.isEmpty() } }
        val note = db.state.value.notes.single { text in it.body }
        assertEquals(count + 1, db.state.value.notes.size)
        assertEquals(text, note.index.tasks.single().label)
        assertEquals(1, note.drawing(note.embeds.single().path).marks.size)
    }

    @Test fun widgetInflatesAndUsesExplicitActions() {
        ui.activityRule.scenario.onActivity { ctx ->
            for (light in listOf(false,true)) {
                val widget = CaptureWidget.layout(ctx, light)
                val view = widget.apply(ctx, FrameLayout(ctx))
                for (id in listOf(R.id.widget_note, R.id.widget_task, R.id.widget_sketch, R.id.widget_open)) {
                    assertTrue(view.findViewById<android.view.View>(id).hasOnClickListeners())
                }
            }
        }
    }
}
