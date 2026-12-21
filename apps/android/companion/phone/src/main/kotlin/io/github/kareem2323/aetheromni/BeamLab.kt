package io.github.kareem2323.aetheromni

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.*
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.*
import io.github.kareem2323.aetheromni.core.*
import kotlin.math.roundToInt

@Composable
fun BeamLab(model: NotebookModel, welcome: Boolean = false) {
    val p = palette
    val motion = moving
    val beam = remember(model.beamStep) { Beam(model.beamStep) }
    val board = remember(beam) { beam.diagram() }
    var expand by rememberSaveable { mutableStateOf(false) }
    var playing by remember { mutableStateOf(false) }
    LaunchedEffect(playing, motion) {
        if (!playing || !motion) {
            playing = false
            return@LaunchedEffect
        }
        // Use frame time for the short demonstration, with no ongoing timer.
        val start = withFrameMillis { it }
        var t = 0f
        while (t < 1f) {
            t = ((withFrameMillis { it } - start) / 3600f).coerceIn(0f,1f)
            val fraction = FastOutSlowInEasing.transform(if (t < .5f) t*2 else 2 - t*2)
            model.beamStep = 2 + (16 * fraction).roundToInt()
        }
        playing = false
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 12.dp),
        horizontalAlignment = Alignment.CenterHorizontally) {
        Column(Modifier.widthIn(max = 690.dp).fillMaxWidth()) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (!welcome) Glyph(Icons.AutoMirrored.Rounded.ArrowBack, "Close Beam Lab") { model.back() }
                else Icon(Icons.Rounded.Architecture, null, Modifier.size(23.dp), tint = p.accent)
                Text(if (welcome) "   Beam Lab" else "Beam Lab", fontSize = 16.sp, color = p.accent, fontWeight = FontWeight.SemiBold)
            }
            Spacer(Modifier.height(12.dp))
            Text("Which support carries more?", color = p.text, fontSize = 29.sp, lineHeight = 34.sp,
                fontWeight = FontWeight.SemiBold, letterSpacing = (-.5).sp)
            Spacer(Modifier.height(10.dp))
            Hint("Move the 120 N load along a simply supported 2 m beam. Ignore the beam’s own weight.")
            Spacer(Modifier.height(20.dp))
            Column(Modifier.fillMaxWidth().surface(p)) {
                BoardSurface(board, Modifier.fillMaxWidth().aspectRatio(1200f/580f)
                    .semantics { contentDescription = "Point load ${beam.position} from left. Left ${beam.left} newtons. Right ${beam.right} newtons." })
                Column(Modifier.padding(horizontal = 16.dp, vertical = 14.dp)) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                        Force("Left", beam.left)
                        Force("Right", beam.right)
                    }
                    Spacer(Modifier.height(8.dp))
                    val fraction by animateFloatAsState(beam.left / 120f, if (motion) tween(95) else snap(), label = "Load split")
                    Box(Modifier.fillMaxWidth().height(6.dp).background(p.edge, CircleShape)) {
                        Box(Modifier.fillMaxWidth(fraction).fillMaxHeight()
                            .background(if (p.sticker) Color(0xff5c4ade) else p.accent, CircleShape))
                    }
                    Slider(model.beamStep.toFloat(), {
                        playing = false
                        model.beamStep = it.roundToInt().coerceIn(2,18)
                    }, Modifier.fillMaxWidth().semantics {
                        contentDescription = "Load position"
                        stateDescription = beam.position
                    }, valueRange = 2f..18f, steps = 15, colors = SliderDefaults.colors(
                        thumbColor = p.accent, activeTrackColor = p.accent, inactiveTrackColor = p.dim.copy(alpha = .4f)))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(beam.position, Modifier.weight(1f), color = p.text, fontSize = 20.sp, fontWeight = FontWeight.Medium)
                        TextButton(onClick = { playing = false; model.beamStep = 10 }) { Text("Centre", color = p.accent) }
                        if (motion) TextButton(onClick = { playing = !playing }) {
                            Icon(if (playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, null, Modifier.size(18.dp), tint = p.accent)
                            Text(if (playing) "Pause" else "Play", color = p.accent)
                        }
                    }
                }
            }
            Row(Modifier.fillMaxWidth().clickable { expand = !expand }.padding(vertical = 16.dp),
                verticalAlignment = Alignment.CenterVertically) {
                SectionTitle("See the calculation", Modifier.weight(1f))
                Icon(if (expand) Icons.Rounded.ExpandLess else Icons.Rounded.ExpandMore, null, tint = p.text)
            }
            AnimatedVisibility(expand, enter = if (motion) expandVertically() + fadeIn() else EnterTransition.None,
                exit = if (motion) shrinkVertically() + fadeOut() else ExitTransition.None) {
                Hint("Moment about the left support\n120 N × ${beam.position} = ${beam.moment} N·m\n\n" +
                    "Right reaction = ${beam.moment} N·m ÷ 2 m = ${beam.right} N\n" +
                    "Left reaction = 120 N − ${beam.right} N = ${beam.left} N", Modifier.padding(bottom = 18.dp))
            }
            Pill("Keep in a new note", Icons.Rounded.EditNote, Modifier.fillMaxWidth(), primary = true) {
                playing = false
                model.new(beam.note())
            }
            Spacer(Modifier.height(16.dp))
        }
    }
}

@Composable
private fun Force(label: String, value: Int) {
    val p = palette
    Column {
        Hint(label)
        Text("$value N", fontWeight = FontWeight.SemiBold, fontSize = 22.sp, color = p.text)
    }
}
