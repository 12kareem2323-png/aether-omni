import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// World origin and scale move together. Fitting only the paper used to leave
/// the drawing off centre, especially when an embedded board changed size.
struct LinkedViewport: Equatable {
    let zoom: CGFloat
    let origin: CGPoint

    static func fitting(_ region: CGRect, in size: CGSize) -> Self? {
        guard region.width.isFinite, region.height.isFinite, region.midX.isFinite, region.midY.isFinite,
              region.width > 0, region.height > 0, size.width.isFinite, size.height.isFinite,
              size.width > 2, size.height > 2 else { return nil }
        let scale = min(16, max(0.005, min(size.width / region.width, size.height / region.height)))
        return Self(zoom: scale, origin: CGPoint(x: region.midX - size.width / (2 * scale),
                                               y: region.midY - size.height / (2 * scale)))
    }

    func zoomed(to scale: CGFloat, in size: CGSize) -> Self {
        guard scale.isFinite, zoom > 0 else { return self }
        let value = min(16, max(0.005, scale))
        let delta = 0.5 / zoom - 0.5 / value
        return Self(zoom: value, origin: CGPoint(x: origin.x + size.width * delta, y: origin.y + size.height * delta))
    }

    func centre(in size: CGSize) -> CGPoint {
        CGPoint(x: origin.x + size.width / (2 * zoom), y: origin.y + size.height / (2 * zoom))
    }

    static func drawing(_ board: Board) -> CGRect {
        var bounds = CGRect.null
        for element in board.elements where !element.points.isEmpty {
            let r = element.bounds
            let angle = element.rotation.truncatingRemainder(dividingBy: 360) * .pi / 180
            let w = abs(cos(angle)) * r.width + abs(sin(angle)) * r.height
            let h = abs(sin(angle)) * r.width + abs(cos(angle)) * r.height
            let padding = max(18, element.width * 5, element.kind == .dimension ? 55 : 0)
            bounds = bounds.union(CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
                .insetBy(dx: -padding, dy: -padding))
        }
        if bounds.isNull { return CGRect(x: 0, y: 0, width: board.width, height: board.height) }
        return bounds.insetBy(dx: -max(8, bounds.width * 0.04), dy: -max(8, bounds.height * 0.04))
    }
}

/// All templates consist of regular, individually editable Velin objects.
/// Additive insertion and one history checkpoint keep students' own ink intact.
enum BoardStencil: String, CaseIterable, Identifiable {
    case map = "Mind map", axes = "Graph axes", sequence = "Process flow", compare = "Compare two ideas"
    var id: Self { self }
    var symbol: String {
        switch self {
        case .map: return "point.3.connected.trianglepath.dotted"
        case .axes: return "chart.xyaxis.line"
        case .sequence: return "arrow.right.square"
        case .compare: return "rectangle.split.2x1"
        }
    }

    func components(at centre: CGPoint, scale: Double) -> [DrawingElement] {
        let factor = max(0.15, min(2, scale))
        var result = [DrawingElement]()
        func point(_ x: Double, _ y: Double) -> InkPoint {
            InkPoint(x: centre.x + x * factor, y: centre.y + y * factor)
        }
        func path(_ kind: DrawingElement.Kind, _ a: Double, _ b: Double, _ c: Double, _ d: Double,
                  _ colour: InkColor = .graphite, _ width: Double = 4) {
            result.append(DrawingElement(kind: kind, points: [point(a,b), point(c,d)], color: colour, width: width * factor))
        }
        func label(_ text: String, _ x: Double, _ y: Double) {
            result.append(DrawingElement(kind: .text, points: [point(x,y)], color: .graphite,
                                         text: text, fontSize: max(10, 25 * factor)))
        }
        switch self {
        case .map:
            path(.ellipse, -127, -61, 127, 61, .teal, 5)
            for x in [-1.0, 1] {
                for y in [-1.0, 1] {
                    let cx = x * 287, cy = y * 132
                    path(.line, x*95, y*42, x*185, y*101, y < 0 ? .blue : .violet)
                    path(.rectangle, cx-102, cy-48, cx+102, cy+48, y < 0 ? .blue : .violet)
                }
            }
        case .axes:
            path(.arrow, -342, 150, 350, 150)
            path(.arrow, -310, 182, -310, -181)
            for x in 1...10 {
                let dx = Double(x * 60) - 310
                path(.line, dx, 143, dx, 157, .teal, 3)
            }
            for y in 1...5 {
                let dy = 150 - Double(y * 60)
                path(.line, -317, dy, -303, dy, .teal, 3)
            }
            label("0", -340, 154)
            label("x", 368, 133)
            label("y", -292, -182)
        case .sequence:
            for i in [-1.0, 0, 1] {
                let c = i * 286
                path(.rectangle, c-102, -74, c+102, 74, i < 0 ? .blue : (i > 0 ? .violet : .teal))
                if i < 1 { path(.arrow, c+112, 0, c+175, 0) }
            }
        case .compare:
            path(.ellipse, -370, -185, 60, 185, .blue, 5)
            path(.ellipse, -60, -185, 370, 185, .teal, 5)
        }
        return result
    }

    @MainActor func insert(into session: DrawingSession, viewport: CGSize) {
        guard viewport.width > 0, viewport.height > 0, !session.isInputActive else { return }
        let camera = LinkedViewport(zoom: session.zoom, origin: session.cameraOffset)
        let scale = min(viewport.width / 920, viewport.height / 500) / session.zoom
        var centre = camera.centre(in: viewport)
        var finalScale = scale
        // Align axis ticks and the origin to the existing sheet, independent
        // of the screen scale. A free sketch on blank paper needs no snapping.
        if self == .axes && [.grid, .graph, .dots, .blueprint, .engineering].contains(session.board.background) {
            let grid = min(200, max(8, session.board.gridSpacing))
            let step = (60 * min(2, scale) / grid).rounded(.down) * grid
            if step >= 9 {
                finalScale = step / 60
                func snap(_ value: Double) -> Double { (value / grid).rounded() * grid }
                centre.x = snap(centre.x - 310 * finalScale) + 310 * finalScale
                centre.y = snap(centre.y + 150 * finalScale) - 150 * finalScale
            }
        }
        let objects = components(at: centre, scale: finalScale)
        session.checkpoint()
        session.board.elements += objects
        session.tool = .select
        session.selectedIDs = Set(objects.map(\.id))
        session.changed()
    }
}

extension VelinLinked {
    /// Render the last saved version, leaving the editable board and its history alone.
    @MainActor
    public static func exportPNG(at url: URL) throws -> Data {
        try BoardSnapshot.png(BoardFile.decode(LinkedBoardFile.read(url)))
    }
}

@MainActor
enum BoardSnapshot {
    /// Draw directly into a bounded bitmap. The desktop scaling factor must
    /// not multiply the bitmap size and the editor's selection stays private.
    static func png(_ board: Board) throws -> Data {
        try BoardFile.validate(board)
        let paper = CGRect(x: 0, y: 0, width: board.width, height: board.height)
        let region = paper.union(LinkedViewport.drawing(board)).integral
        let scale = min(2, 3840 / max(region.width, region.height))
        let w = max(1, Int(ceil(region.width * scale))), h = max(1, Int(ceil(region.height * scale)))
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let cg = graphics.cgContext
        NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
        let dark = board.background == .dark || board.background == .blueprint
        cg.setFillColor((dark ? NSColor(srgbRed: 0.1, green: 0.12, blue: 0.15, alpha: 1) : .white).cgColor)
        cg.fill(CGRect(x: 0, y: 0, width: w, height: h))
        cg.translateBy(x: 0, y: CGFloat(h))
        cg.scaleBy(x: scale, y: -scale)
        cg.translateBy(x: -region.minX, y: -region.minY)
        // Draw the paper once, then draw all objects, including strokes outside
        // the original sheet. No mutation of coordinates or undo history.
        var empty = board
        empty.elements = []
        BoardRenderer.draw(board: empty)
        for highlighter in [true, false] {
            for item in board.elements where (item.kind == .stroke && item.pen == .highlighter) == highlighter {
                BoardRenderer.draw(element: item, on: board, context: cg)
            }
        }
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    static func save(_ board: Board, failure: @escaping (String) -> Void) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = String(board.title.prefix(110))
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".png"
        panel.begin { response in
            guard response == .OK, let url = panel.url, url.pathExtension.lowercased() == "png" else { return }
            do { try png(board).write(to: url, options: .atomic) }
            catch { failure(error.localizedDescription) }
        }
    }
}
