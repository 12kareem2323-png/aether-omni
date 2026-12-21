package io.github.kareem2323.aetheromni.core

/** The assumptions and coordinate system match LinkedBoardBeam.swift. Integer
 * decimetres avoid rounding the force balance while a slider is moving. */
data class Beam(val step: Int) {
    init { require(step in 2..18) }
    val position = "${step / 10}.${step % 10} m"
    val moment = 12 * step
    val right = 6 * step
    val left = 120 - right
    val title = "Beam at $position"

    fun diagram(): Board {
        val ink = 0xff22324a.toInt()
        val teal = 0xff087668.toInt()
        val marks = mutableListOf<Mark>()
        fun draw(kind: String, x: Int, y: Int, u: Int, v: Int, color: Int = ink, width: Float = 5f) {
            marks += Mark(kind, listOf(Point(x.toFloat(), y.toFloat()), Point(u.toFloat(), v.toFloat())), color, width)
        }
        fun text(label: String, x: Int, y: Int) {
            marks += Mark("text", listOf(Point(x.toFloat(),y.toFloat())), ink, text = label, size = 35f)
        }
        val load = 200 + 40 * step
        draw("rectangle", 160, 220, 1040, 254)
        draw("arrow", load, 90, load, 204, 0xffce4228.toInt(), 8f)
        text("120 N", load - 48, 32)
        text("$position from left", if (load < 600) 700 else 290, 128)
        for ((x, force) in listOf(200 to left, 1000 to right)) {
            draw("triangle", x - 41, 262, x + 41, 320)
            if (x == 1000) for (i in -1..1) draw("ellipse", x + 23 * i - 9, 327, x + 23 * i + 9, 345, ink, 3.5f)
            val base = if (x == 200) 329 else 352
            draw("line", x - 52, base, x + 52, base)
            draw("arrow", x, base + 55 + force * 3 / 4, x, base + 14, teal, 7f)
            text("$force N", x - 44, 508)
        }
        text("2 m span", 522, 405)
        return Board(title = title, height = 580f, paper = "Plain", marks = marks)
    }

    fun note(): Note {
        val board = diagram()
        return blankNote(title, """
            A 120 N point load acts $position from the left support on a simply supported 2 m beam. Ignore the beam’s own weight.

            ${board.link}

            ## Reactions

            Taking moments about the left support

            120 N × $position = $moment N·m

            Right reaction = $moment N·m ÷ 2 m = $right N upwards

            Left reaction = 120 N − $right N = $left N upwards

            ## Check my reasoning

            - [ ] Label both reactions on the diagram
            - [ ] Explain what changes if the load moves towards the left support
        """.trimIndent()).withBoard(board)
    }
}
