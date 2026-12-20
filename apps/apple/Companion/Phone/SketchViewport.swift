import UIKit
import PencilKit

/// Fit the camera to an imported page without rewriting any ink. The centre
/// is in drawing coordinates. Negative origins are valid after lasso moves.
struct InkCamera {
    let zoom: CGFloat
    let offset: CGPoint
    let sheet: CGSize
    let padding: UIEdgeInsets

    init(view: CGSize, ink: CGRect) {
        let width = max(view.width, 1), height = max(view.height, 1)
        let bounds = ink.standardized
        let active = !bounds.isNull && !bounds.isInfinite && !bounds.isEmpty
            && [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY].allSatisfy { $0.isFinite && abs($0) <= 200_000 }
            && max(bounds.width, bounds.height) <= 12_000
        let content = active ? bounds : CGRect(origin: .zero, size: view)
        let fit = min(max(1, width - 44) / content.width, max(1, height - 44) / content.height)
        zoom = active ? min(1, max(0.01, fit)) : 1
        offset = active ? CGPoint(x: content.midX * zoom - width / 2, y: content.midY * zoom - height / 2) : .zero
        // Reserve a little space beyond the ink so it can be annotated.
        sheet = CGSize(width: max(width, content.maxX + 100), height: max(height, content.maxY + 100))
        padding = UIEdgeInsets(top: max(52, -offset.y + 24), left: max(52, -offset.x + 24),
                               bottom: max(52, height + offset.y - sheet.height * zoom + 24),
                               right: max(52, width + offset.x - sheet.width * zoom + 24))
    }
}

/// UIKit repaints the visible paper when panning or zooming. Pencil samples
/// stay on PencilKit's rendering path. They never cause SwiftUI to redraw.
@MainActor private final class SketchBackground: UIView {
    var paper = SketchPaper.plain { didSet { if paper != oldValue { setNeedsDisplay() } } }
    private var scale: CGFloat = 1
    private var offset = CGPoint.zero

    func follow(_ canvas: PKCanvasView) {
        guard scale != canvas.zoomScale || offset != canvas.contentOffset else { return }
        scale = canvas.zoomScale
        offset = canvas.contentOffset
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        guard scale.isFinite, scale > 0, offset.x.isFinite, offset.y.isFinite else { return }
        context.saveGState()
        context.translateBy(x: -offset.x, y: -offset.y)
        context.scaleBy(x: scale, y: scale)
        let region = CGRect(x: (offset.x + rect.minX) / scale, y: (offset.y + rect.minY) / scale,
                            width: rect.width / scale, height: rect.height / scale)
        paper.render(context, in: region, zoom: scale)
        context.restoreGState()
    }
}

@MainActor final class SketchViewport: UIView {
    let canvas = PKCanvasView()
    private let paper = SketchBackground()
    private var previousSize = CGSize.zero
    private var needsFit = true

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        paper.backgroundColor = .white
        paper.contentMode = .redraw
        paper.isUserInteractionEnabled = false
        addSubview(paper)
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.panGestureRecognizer.minimumNumberOfTouches = 2
        canvas.showsVerticalScrollIndicator = false
        canvas.showsHorizontalScrollIndicator = false
        canvas.maximumZoomScale = 5
        canvas.accessibilityIdentifier = "sketch.canvas"
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = "Drawing area"
        canvas.accessibilityHint = "Pinch to zoom or move with two fingers. Fit drawing brings all strokes into view."
        canvas.accessibilityTraits = .allowsDirectInteraction
        addSubview(canvas)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("This view is constructed in code") }

    func show(_ style: SketchPaper) {
        paper.paper = style
    }

    func updatePaper() {
        paper.follow(canvas)
    }

    func fit() {
        needsFit = true
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        guard needsFit || previousSize != bounds.size else { return }
        previousSize = bounds.size
        needsFit = false
        paper.frame = bounds
        canvas.frame = bounds
        let camera = InkCamera(view: bounds.size, ink: canvas.drawing.bounds)
        canvas.minimumZoomScale = min(0.25, camera.zoom)
        canvas.setZoomScale(1, animated: false)
        canvas.contentSize = camera.sheet
        canvas.contentInset = camera.padding
        canvas.setZoomScale(camera.zoom, animated: false)
        canvas.setContentOffset(camera.offset, animated: false)
        updatePaper()
    }
}
