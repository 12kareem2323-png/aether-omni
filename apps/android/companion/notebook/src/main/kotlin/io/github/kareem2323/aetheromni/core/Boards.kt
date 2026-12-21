package io.github.kareem2323.aetheromni.core

import kotlinx.serialization.json.*
import kotlin.math.roundToInt

data class Point(val x: Float, val y: Float, val pressure: Float = 1f)
data class Mark(
    val kind: String, val points: List<Point>, val argb: Int, val width: Float = 5f,
    val text: String = "", val size: Float = 32f, val id: String = newId(), val locked: Boolean = false,
    val pen: String = "Technical Fineliner", internal val source: JsonObject? = null
) {
    internal fun json(): JsonObject = source ?: buildJsonObject {
        put("id", id)
        put("kind", kind)
        put("color", buildJsonObject {
            for ((i, name) in listOf("b", "g", "r", "a").withIndex())
                put(name, ((argb ushr (8 * i)) and 255) / 255.0)
        })
        put("width", width)
        put("pen", pen)
        put("points", buildJsonArray {
            for (p in points) add(buildJsonObject {
                put("x", p.x)
                put("y", p.y)
                put("pressure", p.pressure)
                put("tiltX", 0)
                put("tiltY", 0)
            })
        })
        put("fontSize", size)
        put("text", text)
        put("dash", "Solid")
        put("locked", locked)
        put("fill", false)
        put("rotation", 0)
    }
}

private fun JsonObject.str(key: String) = getValue(key).jsonPrimitive.content
private fun JsonObject.num(key: String, min: Float = -200000f, max: Float = 200000f): Float =
    getValue(key).jsonPrimitive.float.also { require(it in min..max) }
private fun color(value: JsonObject): Int = listOf("a", "r", "g", "b").fold(0) { argb, key ->
    (argb shl 8) or (value.num(key, 0f, 1f) * 255).roundToInt()
}
private fun appleNow() = System.currentTimeMillis() / 1000.0 - 978307200.0

/** Version 1 of the same Velin document that the Mac reads. Imported element JSON
 * stays intact, including any brushes or attributes this renderer does not know. */
data class Board(
    val id: String = newId(),
    val title: String = "Whiteboard",
    val width: Float = 1200f,
    val height: Float = 820f,
    val paper: String = "Dot grid",
    val marks: List<Mark> = emptyList(),
    val created: Double = appleNow(),
    val path: String = "_assets/Whiteboards/$id.engboard",
    internal val source: JsonObject? = null
) {
    val darkPaper get() = paper == "Dark board" || paper == "Blueprint"

    // Map only Aether's standard pen colours from Android and imported Mac boards.
    // Keep source RGBA values untouched for undo, export and switching paper.
    fun displayInk(argb: Int): Int {
        if (!darkPaper) return argb
        val rgb = when (argb and 0x00ffffff) {
            0x243347, 0x1c3050 -> 0xeff4ff
            0x2963d9, 0x345df0 -> 0x9bcfff
            0x0f8c7d, 0x07846f -> 0x6de7c9
            0xd43b42, 0xe04830 -> 0xffb5a8
            0x7d4cbf, 0x9e41d2 -> 0xdbbdff
            else -> return argb
        }
        return (argb and 0xff000000.toInt()) or rgb
    }

    val link get() = "[Whiteboard](<$path>)"
    val unsupported get() = marks.count {
        it.kind !in setOf("stroke","line","arrow","rectangle","ellipse","triangle","text")
    }
    fun encode(): ByteArray = buildJsonObject {
        if (source != null) source.forEach { (key, value) -> put(key, value) }
        else {
            put("version", 1)
            put("id", id)
            put("title", title)
            put("created", created)
            put("width", width)
            put("height", height)
            put("gridSpacing", 30)
            put("pointsPerMM", 4)
            put("scaleDenominator", 1)
            put("folder", "General")
            put("notes", "")
            put("whiteboardURL", "")
            put("notionURL", "")
        }
        if (source != null && (width != source.num("width") || height != source.num("height"))) {
            put("width", width)
            put("height", height)
        }
        put("background", paper)
        put("modified", appleNow())
        put("elements", buildJsonArray { marks.forEach { add(it.json()) } })
    }.toString().encodeToByteArray()

    companion object {
        fun decode(bytes: ByteArray, path: String? = null): Board {
            require(bytes.size in 1..MAX_BOARD)
            val data = jsonObject(bytes)
            require(data.str("version") == "1")
            val id = data.str("id").also { require(it.matches(idPattern)) }
            var count = 0
            val list = data.getValue("elements").jsonArray
            require(list.size <= 4000)
            val marks = list.map { element ->
                val e = element.jsonObject
                val points = e.getValue("points").jsonArray
                count += points.size
                require(count <= 60000)
                Mark(
                    e.str("kind"), points.map {
                        val p = it.jsonObject
                        Point(p.num("x"), p.num("y"), p.num("pressure", 0f, 10f))
                    },
                    color(e.getValue("color").jsonObject),
                    e.num("width", 0f, 1000f), e.str("text").take(500),
                    e.num("fontSize", 0f, 1000f), e.str("id"),
                    e.getValue("locked").jsonPrimitive.boolean, e.str("pen"), e
                )
            }
            return Board(
                id, data.str("title"), data.num("width", 1f, 50000f), data.num("height", 1f, 50000f),
                data.str("background"), marks, data.getValue("created").jsonPrimitive.double,
                path ?: "_assets/Whiteboards/$id.engboard", data
            )
        }
    }
}

internal fun jsonObject(input: ByteArray): JsonObject {
    val string = input.decodeToString(throwOnInvalidSequence = true)
    var depth = 0
    var quoted = false
    var escaped = false
    for (c in string) {
        if (escaped) escaped = false
        else if (c == '\\' && quoted) escaped = true
        else if (c == '"') quoted = !quoted
        else if (!quoted && (c == '[' || c == '{')) require(++depth <= 40)
        else if (!quoted && (c == ']' || c == '}')) require(--depth >= 0)
    }
    return Json.parseToJsonElement(string).jsonObject
}
