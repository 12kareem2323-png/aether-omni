package io.github.kareem2323.aetheromni

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import io.github.kareem2323.aetheromni.core.*

/** On a horizontal hinge the upper half is the working page. The lower half
 * doubles as a tool pad until the keyboard needs that space. */
@Composable
fun TabletopTools(model: NotebookModel, catalog: Catalog) {
    val p = palette
    val note = catalog.get(model.currentId)
    Column(Modifier.fillMaxSize().background(p.card).verticalScroll(rememberScrollState()).padding(18.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)) {
        when (model.screen) {
            Page.Note -> if (note != null && !note.removed) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    SectionTitle("Insert at cursor", Modifier.weight(1f))
                    Pill("Tasks", Icons.Rounded.Checklist) { model.tray = Tray.Tasks }
                    Spacer(Modifier.width(10.dp))
                    Pill("Links", Icons.Rounded.Hub) { model.placingLink = false; model.tray = Tray.Links }
                }
                for (row in tools.chunked(5)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        for ((action,name,icon) in row) {
                            Column(Modifier.weight(1f).surface(p, p.control).clickable {
                                model.reading = false
                                val cursor = model.selection
                                val part = cursor.part.coerceIn(0, note.parts().lastIndex)
                                val length = note.parts()[part].value(note.body).length
                                insert(action,note,part,cursor.range.min.coerceAtMost(length),cursor.range.max.coerceAtMost(length),model)
                            }.padding(10.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                                Icon(icon, null, tint = p.accent)
                                Text(name, fontSize = 13.sp, color = p.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
            } else Hint("Restore this note to edit it.")
            Page.Lab -> {
                val beam = Beam(model.beamStep)
                SectionTitle("Taking moments about the left support")
                Text("120 N × ${beam.position} = ${beam.moment} N·m", color = p.text, fontSize = 22.sp)
                Hint("Right reaction = ${beam.moment} N·m ÷ 2 m = ${beam.right} N\nLeft reaction = 120 N − ${beam.right} N = ${beam.left} N")
                Pill("Keep in a new note", Icons.Rounded.EditNote, primary = true) { model.new(beam.note()) }
            }
            Page.Draw -> {
                SectionTitle("Drawing tools")
                Hint("Pinch to zoom and move the paper with two fingers. Use Fit drawing to bring the full sketch back.")
                Pill("Continue writing", Icons.Rounded.EditNote) { model.back() }
            }
            Page.Scan -> {
                SectionTitle("Sending a copy")
                Hint("On your watch, open a note or task and tap Show QR. For longer notes, tap for the next code.")
            }
            Page.Library -> {
                SectionTitle("Start something")
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Pill("New note", Icons.Rounded.Add, primary = true) { model.new(blankNote(), true) }
                    Pill("Quick Class", Icons.Rounded.School) { model.tray = Tray.Class }
                    Pill("Beam Lab", Icons.Rounded.Architecture) { model.screen = Page.Lab }
                }
                catalog.notes.filterNot { it.removed }.take(3).forEach { n ->
                    Text(n.displayTitle, Modifier.fillMaxWidth().clickable { model.open(n) }.padding(vertical = 10.dp),
                        color = p.accent, fontWeight = FontWeight.Medium)
                }
            }
        }
    }
}
