import AppKit
import PencilKit

/// One explicit conversion. Never reinterpret a pasted PNG as a pen stroke,
/// write over the original PencilKit document, or rejoin erased sections.
extension VelinLinked {
    public static func pencilBoard(from data: Data, title: String, paper: Paper) throws -> Data {
        guard !data.isEmpty, data.count <= 32 * 1024 * 1024 else { throw PencilImportError.size }
        let drawing: PKDrawing
        do { drawing = try PKDrawing(data: data) }
        catch { throw PencilImportError.source }
        guard !drawing.strokes.isEmpty else { throw PencilImportError.source }
        guard drawing.strokes.count <= 10_000 else { throw PencilImportError.size }
        let bounds = drawing.bounds
        guard !bounds.isNull, !bounds.isInfinite,
              [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY].allSatisfy({ $0.isFinite && abs($0) <= 200_000 }),
              max(bounds.width, bounds.height) <= 12_000 else { throw PencilImportError.size }

        var board = Board()
        board.title = String(title.prefix(100))
        board.background = paper.kind
        board.gridSpacing = paper == .lines ? 28 : 22
        // Centre the visible drawing with room around it to keep writing.
        board.width = max(600, ceil(bounds.width) + 96)
        board.height = max(360, ceil(bounds.height) + 96)
        let dx = board.width / 2 - bounds.midX
        let dy = board.height / 2 - bounds.midY
        var budget = 180_000
        for stroke in drawing.strokes {
            try Task.checkCancellation()
            let transform = stroke.transform
            let scale = sqrt(abs(transform.a * transform.d - transform.b * transform.c))
            guard scale > 0, scale.isFinite,
                  let rgb = stroke.ink.color.usingColorSpace(.sRGB) else { throw PencilImportError.source }
            let color = InkColor(r: rgb.redComponent, g: rgb.greenComponent,
                                 b: rgb.blueComponent, a: rgb.alphaComponent)
            let pen: PenKind
            switch stroke.ink.inkType {
            case .pencil: pen = .pencil
            case .marker: pen = .highlighter
            default: pen = .technical
            }

            let path = stroke.path
            guard !path.isEmpty, path.count <= 180_000 else { throw PencilImportError.size }
            // PencilKit stores a B-spline. Its control points aren't necessarily
            // on the mark the student drew. Sample the displayed path including
            // the final endpoint, after applying lasso moves and rotations.
            for visible in stroke.maskedPathRanges {
                guard visible.lowerBound >= 0, visible.upperBound <= CGFloat(path.count - 1)
                else { throw PencilImportError.source }
                guard board.elements.count < 10_000 else { throw PencilImportError.size }
                let steps = Int(ceil((visible.upperBound - visible.lowerBound) * 2))
                guard steps < budget else { throw PencilImportError.size }
                budget -= steps + 1
                var points: [InkPoint] = []
                points.reserveCapacity(steps + 1)
                var widths = 0.0
                for index in 0...steps {
                    if index.isMultiple(of: 512) { try Task.checkCancellation() }
                    let distance = visible.upperBound - visible.lowerBound
                    let t = index == steps ? visible.upperBound :
                        visible.lowerBound + distance * CGFloat(index) / CGFloat(steps)
                    let sample = path.interpolatedPoint(at: t)
                    let position = sample.location.applying(transform)
                    let thickness = max(sample.size.width, sample.size.height) * scale
                    guard [position.x, position.y, sample.force, thickness].allSatisfy(\.isFinite),
                          position.x >= bounds.minX - 32, position.x <= bounds.maxX + 32,
                          position.y >= bounds.minY - 32, position.y <= bounds.maxY + 32
                    else { throw PencilImportError.source }
                    widths += min(256, max(0.5, thickness))
                    let force = min(1.0, max(0, sample.force))
                    points.append(InkPoint(x: position.x + dx, y: position.y + dy,
                                           pressure: force, rawPressure: force))
                }
                // A single dot should also survive a round trip in the editor.
                let width = widths / Double(points.count)
                if points.count == 1, var dot = points.first {
                    dot.x += 0.01
                    points.append(dot)
                }
                board.elements.append(DrawingElement(kind: .stroke, points: points, color: color,
                                                     width: width, pen: pen))
            }
        }
        guard !board.elements.isEmpty else { throw PencilImportError.source }
        try Task.checkCancellation()
        return try BoardFile.encode(board)
    }
}

private enum PencilImportError: LocalizedError {
    case size, source
    var errorDescription: String? {
        switch self {
        case .size: return "This sketch is too large to convert. The original is still available."
        case .source: return "The original pen strokes couldn’t be read. Try sharing the drawing again from Aether."
        }
    }
}
