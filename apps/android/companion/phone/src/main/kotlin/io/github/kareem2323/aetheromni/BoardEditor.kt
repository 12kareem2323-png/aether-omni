package io.github.kareem2323.aetheromni

import android.graphics.BitmapFactory
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.*
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import io.github.kareem2323.aetheromni.core.*
import kotlinx.coroutines.*
import kotlin.math.*

/** Only the open drawing owns history. Unchanged marks are shared between
 * revisions, and no screen bitmap is retained for undo. */
class DrawingHistory(val owner: String, first: Board) {
    var current by mutableStateOf(first)
    private val past = mutableStateListOf<Board>()
    private val future = mutableStateListOf<Board>()
    val undoable get() = past.isNotEmpty()
    val redoable get() = future.isNotEmpty()

    fun push(next: Board) {
        if (current == next) return
        past.add(current)
        if (past.size > 32) past.removeAt(0)
        future.clear()
        current = next
    }
    fun undo() { if (undoable) { future.add(current); current = past.removeAt(past.lastIndex) } }
    fun redo() { if (redoable) { past.add(current); current = future.removeAt(future.lastIndex) } }
}

internal fun Mark.touches(eraser: Mark): Boolean {
    if (locked || points.isEmpty() || kind !in listOf("stroke","line","arrow","rectangle","ellipse","triangle","text")) return false
    val start = points.first()
    val end = points.last()
    val radius = 18f + width / 2
    val minX = points.minOf { it.x } - radius
    val maxX = points.maxOf { it.x } + radius + if (kind == "text") text.length * size * .6f else 0f
    val minY = points.minOf { it.y } - radius
    val maxY = points.maxOf { it.y } + radius + if (kind == "text") size else 0f
    // Check a bounded sample of the eraser track even for a very long drag.
    for (i in eraser.points.indices step max(1, eraser.points.size / 80)) {
        val p = eraser.points[i]
        if (p.x !in minX..maxX || p.y !in minY..maxY) continue
        if (kind == "text") return true
        if (kind in listOf("rectangle","ellipse","triangle") &&
            min(min(p.x-minX,maxX-p.x),min(p.y-minY,maxY-p.y)) < 2.5f*radius) return true
        if (points.size == 1 && hypot(p.x - start.x, p.y - start.y) <= radius) return true
        if (kind == "stroke" || kind == "line" || kind == "arrow") {
            for (k in 1 until points.size) {
                val a = points[k-1]
                val b = points[k]
                val x = b.x - a.x
                val y = b.y - a.y
                val t = (((p.x-a.x)*x + (p.y-a.y)*y) / max(.001f, x*x + y*y)).coerceIn(0f,1f)
                if (hypot(p.x - a.x - x*t,p.y - a.y - y*t) <= radius) return true
            }
        }
    }
    return false
}

@Composable
fun BoardEditor(model: NotebookModel, n: Note) {
    val p = palette
    val path = model.boardPath
    val data = n.assets[path]
    var failed by remember(n.id,path) { mutableStateOf(false) }
    LaunchedEffect(n.id, path) {
        if (model.history?.let { it.owner == n.id && it.current.path == path } != true) {
            model.history = null
            try {
                val board = withContext(Dispatchers.Default) { n.drawing(path) }
                model.history = DrawingHistory(n.id, board)
            } catch (cancel: CancellationException) { throw cancel }
            catch (_: Exception) { failed = true }
        }
    }
    val history = model.history?.takeIf { it.owner == n.id && it.current.path == path }
    val board = history?.current
    var tool by remember(n.id, path) { mutableStateOf(Tool()) }
    var fit by remember { mutableIntStateOf(0) }
    var paper by remember { mutableStateOf(false) }
    val palette = remember { listOf(0xff1c3050, 0xff345df0, 0xff07846f, 0xffe04830, 0xff9e41d2, 0xfff5b721, 0xffffffff).map { it.toInt() } }
    fun persist() {
        if (history == null) return
        model.library.edit(n.id) { it.withBoard(history.current) }
    }
    Column(Modifier.fillMaxSize().background(p.canvas)) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 6.dp), verticalAlignment = Alignment.CenterVertically) {
            Glyph(Icons.AutoMirrored.Rounded.ArrowBack, "Back to note") { model.back() }
            Text("Sketch", Modifier.weight(1f), color = p.text, fontSize = 18.sp, maxLines = 1,
                fontWeight = FontWeight.SemiBold, overflow = TextOverflow.Ellipsis)
            Glyph(Icons.AutoMirrored.Rounded.Undo, "Undo stroke", enabled = history?.undoable == true) {
                history?.undo()
                persist()
            }
            Glyph(Icons.AutoMirrored.Rounded.Redo, "Redo stroke", enabled = history?.redoable == true) {
                history?.redo()
                persist()
            }
            Glyph(Icons.Rounded.FitScreen, "Fit drawing") { fit++ }
            Box {
                Glyph(Icons.Rounded.GridOn, "Choose paper") { paper = true }
                DropdownMenu(paper, { paper = false }) {
                    DropdownMenuItem(text = { Text(if (tool.penOnly) "Allow finger drawing" else "Draw with pen only") },
                        leadingIcon = { Icon(if (tool.penOnly) Icons.Rounded.TouchApp else Icons.Rounded.Draw, null) },
                        onClick = {
                            paper = false
                            tool = tool.copy(penOnly = !tool.penOnly)
                        })
                    if (history != null && board != null && board.marks.isEmpty()) {
                        val tall = board.height > board.width
                        DropdownMenuItem(text = { Text(if (tall) "Landscape paper" else "Portrait paper") }, onClick = {
                            paper = false
                            history.push(if (tall) board.copy(width = 1200f, height = 820f)
                                else board.copy(width = 980f, height = 1260f))
                            fit++
                            persist()
                        })
                    }
                    HorizontalDivider()
                    for (type in listOf("Plain","Dot grid","Square grid","Lined","Dark board","Blueprint")) {
                        DropdownMenuItem(text = { Text(type) }, onClick = {
                            paper = false
                            if (history != null && board != null) {
                                history.push(board.copy(paper = type))
                                persist()
                            }
                        })
                    }
                }
            }
        }
        if (failed || data == null) {
            Hint("Couldn’t open this board. Its file is unchanged.", Modifier.padding(20.dp))
        } else if (board != null) {
            if (tool.penOnly) Row(Modifier.fillMaxWidth().padding(start = 14.dp, end = 8.dp),
                verticalAlignment = Alignment.CenterVertically) {
                Hint("Pen only · two fingers to zoom", Modifier.weight(1f))
                TextButton(onClick = { tool = tool.copy(penOnly = false) }) { Text("Allow touch", color = p.accent) }
            }
            if (board.unsupported > 0) Hint("Some Mac elements are hidden. The file keeps them.", Modifier.padding(12.dp))
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 10.dp),
                contentAlignment = Alignment.Center) {
                if (maxHeight > 0.dp) BoardSurface(board, Modifier.fillMaxSize(), tool, fit) { mark ->
                    val next = if (mark.kind == "erase") history.current.marks.filterNot { it.touches(mark) }
                        else history.current.marks + mark
                    if (mark.kind != "erase" && (next.size > 4000 || next.sumOf { it.points.size } > 48000)) {
                        model.message("This drawing is full. Add another whiteboard to continue.")
                    } else {
                        history.push(history.current.copy(marks = next))
                        persist()
                    }
                }
            }
            Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = 8.dp),
                horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                for (color in palette) {
                    Box(Modifier.size(40.dp).padding(5.dp)
                        .border(if (color == tool.color) 2.dp else 1.dp, if (color == tool.color) p.accent else p.dim, CircleShape)
                        .padding(3.dp).background(Color(board.displayInk(color)), CircleShape).semantics {
                            contentDescription = listOf("Ink", "Blue", "Teal", "Red", "Purple", "Yellow", "White")[palette.indexOf(color)]
                            selected = color == tool.color
                        }.clickable(role = Role.Button) { tool = tool.copy(color = color, kind = if (tool.kind == "erase") "stroke" else tool.kind) })
                }
                Box(Modifier.widthIn(min = 96.dp)) {
                    TextButton(onClick = { tool = tool.copy(width = when (tool.width) { 5f -> 9f; 9f -> 15f; else -> 5f }) }) {
                        Text(when (tool.width) { 5f -> "Fine"; 9f -> "Medium"; else -> "Bold" },
                            color = p.accent, maxLines = 1)
                    }
                }
            }
            Row(Modifier.fillMaxWidth().background(p.card).horizontalScroll(rememberScrollState()),
                horizontalArrangement = Arrangement.Center) {
                @Composable fun choose(icon: ImageVector, label: String, kind: String, highlighter: Boolean = false) {
                    Glyph(icon, label, active = tool.kind == kind && tool.highlighter == highlighter) {
                        tool = tool.copy(kind = kind, highlighter = highlighter)
                    }
                }
                choose(Icons.Rounded.Edit, "Pen", "stroke")
                choose(Icons.Rounded.BorderColor, "Highlighter", "stroke", true)
                choose(Icons.Rounded.AutoFixNormal, "Erase strokes", "erase")
                choose(Icons.Rounded.NorthEast, "Arrow", "arrow")
                choose(Icons.AutoMirrored.Rounded.ShowChart, "Straight line", "line")
                choose(Icons.Rounded.CropSquare, "Rectangle", "rectangle")
                choose(Icons.Rounded.Circle, "Ellipse", "ellipse")
                choose(Icons.Rounded.ChangeHistory, "Triangle", "triangle")
            }
        }
    }
}

@Composable
fun Embedded(n: Note, embed: Embed, model: NotebookModel, readOnly: Boolean) {
    val asset = n.assets[embed.path] ?: return
    val p = palette
    var board by remember(embed.path) { mutableStateOf<Board?>(null) }
    var preview by remember(embed.path) { mutableStateOf<ImageBitmap?>(null) }
    var failed by remember(asset) { mutableStateOf(false) }
    LaunchedEffect(asset) {
        try {
            if (embed.isBoard) board = withContext(Dispatchers.IO) { n.drawing(embed.path) }
            else preview = withContext(Dispatchers.IO) {
                val bytes = asset.bytes()
                val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeByteArray(bytes,0,bytes.size,opts)
                check(opts.outWidth in 1..32000 && opts.outHeight in 1..32000)
                opts.inJustDecodeBounds = false
                opts.inSampleSize = 1
                while (max(opts.outWidth,opts.outHeight) / opts.inSampleSize > 1800) opts.inSampleSize *= 2
                checkNotNull(BitmapFactory.decodeByteArray(bytes, 0, bytes.size, opts)).asImageBitmap()
            }
        } catch (cancel: CancellationException) { throw cancel }
        catch (_: Exception) { failed = true }
    }
    Column(Modifier.fillMaxWidth().surface(p)) {
        val drawing = board
        val img = preview
        when {
            failed -> Hint("Preview unavailable. The original is kept.", Modifier.padding(16.dp))
            drawing != null -> {
                val access = if (readOnly) Modifier else Modifier.clickable(
                    role = Role.Button, onClickLabel = "Edit drawing") { model.draw(embed.path) }
                BoardSurface(drawing, Modifier.fillMaxWidth().aspectRatio((drawing.width/drawing.height).coerceIn(.7f,4f)).then(access))
            }
            img != null -> Image(img, "Imported sketch", Modifier.fillMaxWidth().aspectRatio(img.width.toFloat() / img.height))
            else -> Box(Modifier.fillMaxWidth().height(112.dp), contentAlignment = Alignment.Center) { Hint("Opening drawing…") }
        }
        if (!readOnly) Row(Modifier.fillMaxWidth().padding(start = 14.dp), verticalAlignment = Alignment.CenterVertically) {
            if (drawing != null) {
                TextButton(onClick = { model.draw(embed.path) }) {
                    Icon(Icons.Rounded.Gesture, null, Modifier.size(18.dp), tint = p.accent)
                    Text("  Edit drawing", color = p.accent)
                }
            } else Hint(if (failed) "Attachment" else "Image preview")
            Spacer(Modifier.weight(1f))
            Glyph(Icons.Rounded.LinkOff, "Remove from note") {
                model.toUnlink = embed
                model.tray = Tray.Unlink
            }
        }
    }
}
