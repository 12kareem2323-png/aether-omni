import SwiftUI
import PencilKit
import ImageIO

enum SketchPaper: String, CaseIterable, Identifiable {
    case plain = "Plain", dots = "Dots", grid = "Grid", ruled = "Ruled"
    var id: Self { self }

    /// The ordinary PNG contains the paper choice so editable ink remains
    /// a standard PKDrawing. Older drawings default to clean white paper.
    static func fromPreview(_ data: Data) -> Self {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let info = metadata[kCGImagePropertyPNGDictionary] as? [CFString: Any],
              let description = info[kCGImagePropertyPNGDescription] as? String,
              description.hasPrefix("Aether paper ") else { return .plain }
        return Self(rawValue: String(description.dropFirst("Aether paper ".count))) ?? .plain
    }

    /// Match the saved paper to the canvas even after cropping the strokes.
    func render(_ context: CGContext, in bounds: CGRect, zoom: CGFloat = 1) {
        context.setFillColor(UIColor.white.cgColor)
        context.fill(bounds)
        guard self != .plain else { return }
        // At full-page scales only show major grid lines. Bound drawing
        // work by screen area even for an imported 12,000-point diagram.
        guard zoom.isFinite, zoom > 0 else { return }
        var pitch: CGFloat = self == .ruled ? 28 : 22
        while pitch * zoom < 11 { pitch *= 2 }
        let x0 = (bounds.minX / pitch).rounded(.down) * pitch
        let y0 = (bounds.minY / pitch).rounded(.down) * pitch
        let x = stride(from: x0, through: bounds.maxX, by: pitch)
        let y = stride(from: y0, through: bounds.maxY, by: pitch)
        if self == .dots {
            context.setFillColor(UIColor(red: 0.75, green: 0.78, blue: 0.88, alpha: 1).cgColor)
            for i in x {
                for j in y {
                    let radius = 1 / max(0.05, zoom)
                    context.fillEllipse(in: CGRect(x: i - radius, y: j - radius, width: radius * 2, height: radius * 2))
                }
            }
        } else {
            context.setStrokeColor(UIColor(red: 0.84, green: 0.88, blue: 0.95, alpha: 1).cgColor)
            context.setLineWidth(0.72 / max(0.05, zoom))
            if self == .grid {
                for i in x {
                    context.move(to: .init(x: i, y: bounds.minY))
                    context.addLine(to: .init(x: i, y: bounds.maxY))
                }
            }
            for j in y {
                context.move(to: .init(x: bounds.minX, y: j))
                context.addLine(to: .init(x: bounds.maxX, y: j))
            }
            context.strokePath()
        }
    }
}

struct PaperUnderlay: View {
    let paper: SketchPaper
    var body: some View {
        Canvas(opaque: true, rendersAsynchronously: false) { ctx, size in
            ctx.withCGContext { paper.render($0, in: CGRect(origin: .zero, size: size)) }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

/// A StateObject's deferred initialiser owns one canvas for a sheet's
/// lifetime. SwiftUI body updates never allocate another drawing surface.
@MainActor final class SketchSession: ObservableObject {
    let viewport = SketchViewport(frame: .zero)
    var canvas: PKCanvasView { viewport.canvas }
}

struct SketchExport: Sendable {
    let png: Data
    let ink: Data

    static func make(_ drawing: PKDrawing, paper: SketchPaper) async throws -> Self {
        try await Task.detached(priority: .userInitiated) {
            guard !drawing.strokes.isEmpty else { throw PocketError.empty }
            let bounds = drawing.bounds.insetBy(dx: -20, dy: -20).integral
            // Reject corrupt coordinates before allocating a bitmap.
            guard !bounds.isNull, !bounds.isInfinite, bounds.width > 0, bounds.height > 0,
                  [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY].allSatisfy({ $0.isFinite && abs($0) <= 200_000 }),
                  max(bounds.width, bounds.height) <= 12_000 else { throw PocketError.largeSketch }
            let scale = min(2, 2200 / max(bounds.width, bounds.height))
            let image = drawing.image(from: bounds, scale: scale)
            let format = UIGraphicsImageRendererFormat()
            format.opaque = true
            format.scale = scale
            let rendered = UIGraphicsImageRenderer(size: bounds.size, format: format).image { surface in
                let context = surface.cgContext
                context.saveGState()
                context.translateBy(x: -bounds.minX, y: -bounds.minY)
                paper.render(context, in: bounds)
                context.restoreGState()
                image.draw(in: CGRect(origin: .zero, size: bounds.size))
            }
            let data = NSMutableData()
            guard let cg = rendered.cgImage, let encoder = CGImageDestinationCreateWithData(
                data, "public.png" as CFString, 1, nil) else { throw PocketError.storage }
            CGImageDestinationAddImage(encoder, cg, [
                kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: "Aether paper " + paper.rawValue]
            ] as CFDictionary)
            guard CGImageDestinationFinalize(encoder) else { throw PocketError.storage }
            return Self(png: data as Data, ink: drawing.dataRepresentation())
        }.value
    }
}
