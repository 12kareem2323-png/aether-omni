package io.github.kareem2323.aetheromni.wear

import android.content.ComponentName
import androidx.wear.protolayout.ActionBuilders
import androidx.wear.protolayout.DimensionBuilders.dp
import androidx.wear.protolayout.LayoutElementBuilders.Column
import androidx.wear.protolayout.LayoutElementBuilders.Spacer
import androidx.wear.protolayout.material3.*
import androidx.wear.protolayout.material3.ButtonDefaults.filledButtonColors
import androidx.wear.protolayout.material3.ButtonDefaults.filledTonalButtonColors
import androidx.wear.protolayout.modifiers.clickable
import androidx.wear.protolayout.types.LayoutString
import androidx.wear.tiles.Material3TileService
import androidx.wear.tiles.RequestBuilders.TileRequest
import androidx.wear.tiles.TileBuilders.Tile
import androidx.wear.tiles.tile
import androidx.wear.tiles.timeline
import androidx.wear.tiles.timelineEntry

internal const val CAPTURE_ACTION = "aether.capture"

/** A static launcher. No notebook access, periodic refresh or personal text. */
class CaptureTile : Material3TileService() {
    override suspend fun MaterialScope.tileResponse(requestParams: TileRequest): Tile {
        val target = ComponentName(this@CaptureTile, MainActivity::class.java)
        fun capture(id: String, label: String) = textButton(
            onClick = clickable(action = ActionBuilders.launchAction(target,
                mapOf(CAPTURE_ACTION to ActionBuilders.stringExtra(id))), id = id),
            labelContent = { text(LayoutString(label), maxLines = 1) },
            width = dp(116f), height = dp(48f),
            colors = if (id == "note") filledButtonColors() else filledTonalButtonColors()
        )
        val layout = primaryLayout(
            titleSlot = { text(LayoutString("Aether"), maxLines = 1) },
            mainSlot = {
                Column.Builder()
                    .addContent(capture("note", "New note"))
                    .addContent(Spacer.Builder().setHeight(dp(4f)).build())
                    .addContent(capture("task", "New task"))
                    .build()
            }
        )
        return tile(timeline(timelineEntry(layout)))
    }
}
