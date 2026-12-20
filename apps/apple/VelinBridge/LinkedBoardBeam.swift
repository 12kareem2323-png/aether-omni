import Foundation

extension VelinLinked {
    /// Each mark is a real Velin element so moving an arrow or adding text
    /// works both inside a note and in the standalone drawing window.
    public static func createBeam(at url: URL, title: String, step: Int, dark: Bool) throws {
        guard (2...18).contains(step) else { throw CocoaError(.fileWriteUnknown) }
        try LinkedBoardFile.validateLocation(url)
        var board = Board()
        board.title = title
        board.background = dark ? .dark : .plain
        board.width = 1200
        board.height = 580
        let ink = dark ? InkColor(r: 0.93, g: 0.93, b: 0.96) : .graphite
        let load = dark ? InkColor.amber : .red
        let reaction = dark ? InkColor(r: 0.42, g: 0.91, b: 0.75) : .teal
        func path(_ kind: DrawingElement.Kind, _ x: Double, _ y: Double, _ u: Double, _ v: Double,
                  _ color: InkColor, _ width: Double = 5) {
            let ends = [InkPoint(x: x, y: y), InkPoint(x: u, y: v)]
            board.elements.append(DrawingElement(kind: kind, points: ends, color: color, width: width))
        }
        func text(_ value: String, _ x: Double, _ y: Double) {
            board.elements.append(DrawingElement(kind: .text, points: [InkPoint(x: x, y: y)],
                                                 color: ink, text: value, fontSize: 31))
        }
        let point = 200 + 40 * Double(step)
        let right = step * 6
        path(.rectangle, 160, 220, 1040, 254, ink)
        path(.arrow, point, 90, point, 204, load, 8)
        text("120 N", point - 45, 32)
        text("\(step / 10).\(step % 10) m from left", point < 600 ? 702 : 318, 128)
        for (x, force) in [(200.0, 120 - right), (1000.0, right)] {
            path(.triangle, x - 41, 262, x + 41, 320, ink)
            if x == 1000 {
                for offset in [-23.0, 0, 23] {
                    path(.ellipse, x + offset - 9, 327, x + offset + 9, 345, ink, 3.5)
                }
            }
            let base: Double = x == 200 ? 329 : 352
            path(.line, x - 52, base, x + 52, base, ink)
            path(.arrow, x, base + 55 + Double(force) * 0.75, x, base + 14, reaction, 7)
            text("\(force) N", x - 40, 508)
        }
        text("2 m span", 533, 405)
        try BoardFile.encode(board).write(to: url, options: .withoutOverwriting)
    }
}
