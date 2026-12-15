import AppKit

@main
enum LinkedBoardCheck {
    @MainActor
    private static func checkStudio(in temp: URL) throws {
        let drawing = temp.appendingPathComponent("Dusk.engboard")
        try VelinLinked.create(at: drawing, title: "Dusk", paper: .dark)
        var board = try BoardFile.read(from: drawing)
        precondition(board.background == .dark)
        board.elements = [DrawingElement(kind: .line, points: [InkPoint(x: 35, y: 18), InkPoint(x: 131, y: 48)])]
        let session = DrawingSession(board: board, storesPreferences: false)
        precondition(session.lineWidth == 4 && session.brushSettings.minWidth == 4)
        // Test sRGB contrast for the actual board palette at full opacity.
        func relativeLight(_ c: NSColor) -> Double {
            let rgb = c.usingColorSpace(.sRGB)!
            func linear(_ x: CGFloat) -> Double {
                x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
                + 0.0722 * linear(rgb.blueComponent)
        }
        for (style, paper) in [(BackgroundKind.dark, InkColor(r: 0.1, g: 0.12, b: 0.15)),
                               (.blueprint, InkColor(r: 0.075, g: 0.20, b: 0.36))] {
            var sheet = board
            sheet.background = style
            for swatch in InkColor.palette {
                let visible = BoardRenderer.visibleColor(swatch, board: sheet)
                precondition((relativeLight(visible) + 0.05) / (relativeLight(paper.ns) + 0.05) >= 5)
            }
            let custom = InkColor(r: 0.64, g: 0.29, b: 0.18, a: 0.76)
            precondition(BoardRenderer.visibleColor(custom, board: sheet) == custom.ns)
            sheet.background = .plain
            for swatch in InkColor.palette { precondition(BoardRenderer.visibleColor(swatch, board: sheet) == swatch.ns) }
        }
        precondition(BoardStencil.allCases.count == 8)
        let viewport = CGSize(width: 640, height: 292)
        let paper = CGRect(x: 0, y: 0, width: board.width, height: board.height)
        precondition(LinkedViewport.fitting(paper, in: .zero) == nil)
        for width in [288.0, 640, 1290] {
            for height in [212.0, 410, 1000] {
                let canvas = CGSize(width: width, height: height)
                let view = LinkedViewport.fitting(paper, in: canvas)!
                precondition(view.zoom * paper.width <= width + 0.01 && view.zoom * paper.height <= height + 0.01)
                let centre = view.centre(in: canvas)
                precondition(abs(centre.x - paper.midX) < 0.001 && abs(centre.y - paper.midY) < 0.001)
                let close = view.zoomed(to: 1.4, in: canvas).centre(in: canvas)
                precondition(abs(close.x - centre.x) < 0.001 && abs(close.y - centre.y) < 0.001)
            }
        }
        for stencil in BoardStencil.allCases {
            stencil.insert(into: session, viewport: viewport)
            let after = session.board.elements
            precondition(after.count > 1 && after[0] == board.elements[0])
            precondition(session.selectedIDs == Set(after.dropFirst().map(\.id)))
            precondition(Set(after.map(\.id)).count == after.count)
            let persisted = try BoardFile.decode(BoardFile.encode(session.board))
            precondition(persisted.elements == after)
            session.undo()
            precondition(session.board.elements == board.elements)
            session.redo()
            precondition(session.board.elements == after)
            session.undo()
        }
        let square = DrawingSession(board: Board(), storesPreferences: false)
        BoardStencil.axes.insert(into: square, viewport: viewport)
        for line in square.board.elements where line.kind == .line {
            let x = (line.points[0].x + line.points[1].x) / 2
            let y = (line.points[0].y + line.points[1].y) / 2
            precondition(abs(x / 30 - (x / 30).rounded()) < 0.0001 && abs(y / 30 - (y / 30).rounded()) < 0.0001)
        }
        var clip = board
        clip.elements.append(.init(kind: .rectangle, points: [InkPoint(x: -100, y: -25), InkPoint(x: 140, y: 180)],
                                   color: .red, width: 7, rotation: 30))
        let bounds = LinkedViewport.drawing(clip)
        precondition(bounds.minX < -100 && bounds.minY < -25)
        let data = try BoardSnapshot.png(clip)
        guard let image = NSBitmapImageRep(data: data) else { fatalError("PNG unreadable") }
        precondition(image.pixelsWide > 2400 && image.pixelsHigh > 1300 && image.pixelsWide <= 3840)
        let before = session.board
        let png = try BoardSnapshot.png(before)
        let surface = NSBitmapImageRep(data: png)!
        precondition(surface.pixelsWide == 2400 && surface.pixelsHigh >= 1300)
        precondition(session.board == before)
        if let path = ProcessInfo.processInfo.environment["AETHER_BOARD_STUDIO_PREVIEW"] {
            var preview = board
            preview.elements = BoardStencil.axes.components(at: .init(x: 600, y: 315), scale: 1.35)
            try BoardSnapshot.png(preview).write(to: URL(fileURLWithPath: path))
        }
        print("Velin viewport, paper, eight editable diagrams, dark paper contrast, undo/redo, out-of-sheet ink and PNG round trips passed.")
    }

    @MainActor static func main() throws {
        let temp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("VelinLinkedCheck-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temp) }
        try checkStudio(in: temp)
        let url = temp.appendingPathComponent("Test.engboard")
        try VelinLinked.create(at: url, title: "Synthetic drawing")
        let seed = try LinkedBoardFile.read(url)
        var extra = try JSONSerialization.jsonObject(with: seed) as! [String: Any]
        extra["customData"] = ["label": "portable"]
        try JSONSerialization.data(withJSONObject: extra).write(to: url)
        let base = try LinkedBoardFile.read(url)
        var a = try BoardFile.decode(base)
        var b = a
        let first = DrawingElement(kind: .stroke, points: [InkPoint(x: 13, y: 21)])
        let second = DrawingElement(kind: .line, points: [InkPoint(x: 55, y: 30), InkPoint(x: 200, y: 44)])
        a.elements.append(first)
        b.elements.append(second)
        let (_, earlier) = try LinkedBoardFile.save(a, base: base, to: url)
        let (combined, bytes) = try LinkedBoardFile.save(b, base: base, to: url)
        precondition(combined.elements.map(\.id) == [first.id, second.id], "Concurrent appends")
        let metadata = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        precondition((metadata["customData"] as? [String: String])?["label"] == "portable")

        var stale = a
        stale.elements.removeAll()
        do {
            _ = try LinkedBoardFile.save(stale, base: earlier, to: url)
            preconditionFailure("Overwrote a concurrent edit")
        } catch LinkedBoardFailure.conflict { }
        let preserved = try LinkedBoardFile.read(url)
        precondition(preserved == bytes)
        let recovered = try BoardFile.decode(LinkedBoardFile.recovery(stale, base: earlier))
        precondition(recovered.elements.isEmpty)

        let alias = temp.appendingPathComponent("Alias.engboard")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: url)
        do {
            _ = try LinkedBoardFile.read(alias)
            preconditionFailure("Followed a board symlink")
        } catch LinkedBoardFailure.unsafe { }

        // Follow the same decode/edit/merge/write path used by both editors after conversion.
        let sceneFile = temp.appendingPathComponent("Scene.excalidraw")
        let sceneJSON = #"{"type":"excalidraw","version":2,"elements":[{"type":"rectangle","x":80,"y":40,"width":100,"height":60}]}"#
        let sceneData = Data(sceneJSON.utf8)
        try sceneData.write(to: sceneFile)
        let imported = try VelinLinked.readExcalidraw(at: sceneFile)
        let convertedFile = temp.appendingPathComponent("Converted.engboard")
        try imported.board.write(to: convertedFile)
        var edited = try BoardFile.decode(imported.board)
        let convertedRect = edited.elements[0]
        edited.elements.append(first)
        _ = try LinkedBoardFile.save(edited, base: imported.board, to: convertedFile)
        let reopened = try BoardFile.read(from: convertedFile)
        precondition(reopened.elements == [convertedRect, first])
        let originalSource = try Data(contentsOf: sceneFile)
        precondition(originalSource == sceneData && reopened.notes == imported.report)

        var future = combined
        future.version = 9
        try JSONEncoder().encode(future).write(to: url)
        do {
            _ = try VelinLinked.validatedBytes(at: url)
            preconditionFailure("Accepted an unsupported version")
        } catch BoardFileError.unsupportedVersion { }
        print("Velin linked-board save, merge, conflict recovery, metadata, symlink, version and imported-scene native edit round-trip checks passed.")
    }
}
