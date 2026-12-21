package io.github.kareem2323.aetheromni

import android.graphics.Paint
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.semantics.*
import io.github.kareem2323.aetheromni.core.*
import kotlin.math.*

private fun Point.pos() = Offset(x, y)
private fun DrawScope.ink(board: Board, mark: Mark) {
    if (mark.points.isEmpty()) return
    val a = mark.points.first().pos()
    val b = mark.points.last().pos()
    val mid = (a + b) / 2f
    val top = Offset(min(a.x,b.x), min(a.y,b.y))
    val extent = Size(abs(b.x-a.x), abs(b.y-a.y))
    val argb = board.displayInk(mark.argb)
    val color = Color(argb)
    val w = mark.width
    val edge = Stroke(width = w, cap = StrokeCap.Round, join = StrokeJoin.Round)
    when (mark.kind) {
        "text" -> {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                textSize = mark.size
                this.color = argb
                isFakeBoldText = true
            }
            mark.text.lines().forEachIndexed { i, line ->
                drawContext.canvas.nativeCanvas.drawText(line, a.x, a.y + mark.size * (.88f + 1.18f * i), paint)
            }
        }
        "rectangle" -> drawRect(color, top, extent, style = edge)
        "ellipse" -> drawOval(color, top, extent, style = edge)
        "triangle" -> drawPath(Path().apply {
            moveTo(mid.x, top.y)
            lineTo(top.x, top.y + extent.height)
            lineTo(top.x + extent.width, top.y + extent.height)
            close()
        }, color, style = edge)
        "arrow", "line" -> {
            drawLine(color,a,b,w,cap = StrokeCap.Round)
            if (mark.kind == "arrow" && a != b) {
                val direction = b - a
                val length = direction.getDistance()
                val vec = direction / length * min(max(18f, w*3), length * .45f)
                val side = Offset(vec.y,-vec.x) * .63f
                for (sign in listOf(-1f,1f)) drawLine(color, b, b - vec + side * sign, w, StrokeCap.Round)
            }
        }
        "stroke" -> {
            if (mark.points.size == 1) drawCircle(color, w/2, a)
            else {
                val path = Path().apply {
                    moveTo(a.x, a.y)
                    for (i in 1 until mark.points.lastIndex) {
                        val current = mark.points[i]
                        val end = (current.pos() + mark.points[i + 1].pos()) / 2f
                        quadraticTo(current.x, current.y, end.x, end.y)
                    }
                    lineTo(b.x, b.y)
                }
                drawPath(path, color, style = edge)
            }
        }
    }
}

private fun DrawScope.paper(board: Board, scale: Float) {
    val dark = board.darkPaper
    val background = when (board.paper) {
        "Dark board" -> Color(0xff1a2032)
        "Blueprint" -> Color(0xff204585)
        else -> Color(0xfffefefe)
    }
    drawRect(background, size = Size(board.width, board.height))
    val line = if (dark) Color(0x34deebff) else Color(0x2893a5c5)
    val grid = board.paper
    if (grid == "Plain" || grid == "Dark board") return
    var spacing = 32f
    while (spacing * scale < 12f) spacing *= 2
    var x = spacing
    while (x < board.width) {
        if (grid == "Dot grid") {
            var y = spacing
            while (y < board.height) {
                drawCircle(Color(0xffd8deec), 1.5f, Offset(x,y))
                y += spacing
            }
        } else if (grid != "Lined") drawLine(line, Offset(x,0f), Offset(x,board.height), 1.5f)
        x += spacing
    }
    if (grid != "Dot grid") {
        var y = spacing
        while (y < board.height) {
            drawLine(line, Offset(0f,y), Offset(board.width,y), 1.5f)
            y += spacing
        }
    }
}

private data class Viewport(val scale: Float, val top: Offset, val board: Board) {
    fun point(position: Offset, pressure: Float): Point {
        val p = (position-top)/scale
        return Point(p.x.coerceIn(0f,board.width),p.y.coerceIn(0f,board.height),
            pressure.takeIf { it.isFinite() }?.coerceIn(.05f,1f) ?: 1f)
    }
    fun contains(position: Offset): Boolean {
        val p = (position-top)/scale
        return p.x in 0f..board.width && p.y in 0f..board.height
    }
}

private fun viewport(size: Size, board: Board, zoom: Float, pan: Offset): Viewport {
    val fit = min(size.width / board.width, size.height / board.height)
    val scale = (fit * zoom).coerceAtLeast(.0001f)
    return Viewport(scale, size.center + pan - Offset(board.width,board.height) * scale * .5f, board)
}

private inline fun DrawScope.onPaper(view: Viewport, content: DrawScope.() -> Unit) {
    withTransform({
        translate(view.top.x, view.top.y)
        scale(view.scale, view.scale, Offset.Zero)
        clipRect(0f, 0f, view.board.width, view.board.height)
    }) { content() }
}

@Composable
fun BoardSurface(board: Board, modifier: Modifier = Modifier, input: Tool? = null, fit: Int = 0,
                 commit: (Mark) -> Unit = {}) {
    var zoom by remember(fit) { mutableFloatStateOf(1f) }
    var pan by remember(fit) { mutableStateOf(Offset.Zero) }
    // The live preview borrows the mutable point buffer. Invalidate its draw
    // phase for each sample without copying a growing array on the UI thread.
    var draft by remember { mutableStateOf<Mark?>(null, neverEqualPolicy()) }
    val latest by rememberUpdatedState(board)
    val publish by rememberUpdatedState(commit)
    val gestures = if (input == null) Modifier else Modifier.pointerInput(input, fit) {
        awaitEachGesture {
            val down = awaitFirstDown()
            val pen = down.type == PointerType.Stylus || down.type == PointerType.Eraser
            val brush = if (down.type == PointerType.Eraser) input.copy(kind = "erase", highlighter = false) else input
            val frame = viewport(Size(size.width.toFloat(), size.height.toFloat()), latest, zoom, pan)
            val points = ArrayList<Point>()
            if (frame.contains(down.position) && (pen || !brush.penOnly || down.type == PointerType.Mouse))
                points += frame.point(down.position, down.pressure)
            down.consume()
            var navigation = false
            var cancelled = false
            val id = newId()
            try {
                do {
                    val event = awaitPointerEvent()
                    val pointer = event.changes.firstOrNull { it.id == down.id }
                    if (pointer?.isConsumed == true) cancelled = true
                    if (!pen && event.changes.size >= 2) {
                        navigation = true
                        draft = null
                        val before = zoom
                        val target = (before * event.calculateZoom()).coerceIn(1f, 6f)
                        val middle = Offset(size.width/2f, size.height/2f)
                        val pivot = event.calculateCentroid(useCurrent = false)
                        if (pivot.isSpecified && target.isFinite()) {
                            val next = (pan + middle - pivot) * (target / before) + pivot - middle + event.calculatePan()
                            val view = viewport(Size(size.width.toFloat(), size.height.toFloat()),latest,target,Offset.Zero)
                            val limitX = max(0f, (view.scale*latest.width - size.width)/2)
                            val limitY = max(0f, (view.scale*latest.height - size.height)/2)
                            pan = Offset(next.x.coerceIn(-limitX,limitX), next.y.coerceIn(-limitY,limitY))
                            zoom = target
                        }
                    } else if (pointer != null && !navigation && points.isNotEmpty() && !cancelled) {
                        val change = pointer
                        val p = frame.point(change.position, change.pressure)
                        if (brush.kind == "stroke" || brush.kind == "erase") {
                            if (points.size < 4096 && (p.pos() - points.last().pos()).getDistance() * frame.scale > .85f) points += p
                        } else {
                            if (points.size == 2) points.removeAt(1)
                            points += p
                        }
                        draft = brush.mark(points, id)
                    }
                    event.changes.forEach { it.consume() }
                } while (event.changes.any { it.pressed })
                if (!cancelled && !navigation && points.isNotEmpty()) publish(brush.mark(points.toList(), id))
            } finally { draft = null }
        }
    }
    Box(modifier.clipToBounds().then(gestures).semantics { contentDescription = board.title }) {
        // Static marks stay on their own render layer while a pointer is down.
        Canvas(Modifier.matchParentSize().graphicsLayer()) {
            val view = viewport(size, board, zoom, pan)
            onPaper(view) {
                paper(board, view.scale)
                board.marks.forEach { ink(board, it) }
            }
        }
        if (input != null) Canvas(Modifier.matchParentSize()) {
            val active = draft
            if (active != null) onPaper(viewport(size, board, zoom, pan)) {
                if (active.kind == "erase") drawCircle(Color(0x997b87aa), 20f, active.points.last().pos())
                else ink(board, active)
            }
        }
    }
}

data class Tool(val kind: String = "stroke", val color: Int = 0xff1c3050.toInt(), val width: Float = 5f,
                val highlighter: Boolean = false, val penOnly: Boolean = false) {
    fun mark(points: List<Point>, id: String) = Mark(kind, points,
        if (highlighter) (color and 0xffffff) or 0x61_000000 else color,
        if (highlighter) width * 4f else width, id = id, pen = if (highlighter) "Highlighter" else "Technical Fineliner")
}
