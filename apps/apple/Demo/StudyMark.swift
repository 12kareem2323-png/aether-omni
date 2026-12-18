import SwiftUI

/// The four study tools share the split-point strokes of the Aether pen.
/// Draw at the window's native scale. Nothing ticks once the mark settles.
struct StudyMark: View {
  enum Tool: CaseIterable { case notebook, tutor, map, recording }
  let tool: Tool
  let size: CGFloat
  @Environment(\.noteTheme) private var theme
  @Environment(\.notebookReduceMotion) private var reduced
  @Environment(\.simpleNotebookSurfaces) private var simple
  @Environment(\.colorSchemeContrast) private var contrast
  @State private var visible = false

  init(_ tool: Tool, size: CGFloat = 36) {
    self.tool = tool
    self.size = size
  }

  var body: some View {
    let look = StudioLook(preset: theme)
    let mono = contrast == .increased
    let primary = mono ? Color.primary : look.accent
    let detail = mono ? Color.primary : look.contrasting
    let settled = visible || reduced || simple
    Canvas { context, bounds in
      context.scaleBy(x: bounds.width / 32, y: bounds.height / 32)
      func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
      func stroke(_ points: [CGPoint], _ colour: Color, _ width: CGFloat = 2.5) {
        var path = Path()
        path.addLines(points)
        context.stroke(path, with: .color(colour),
                       style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
      }
      func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ tint: Color) {
        context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2,
                                            height: radius * 2)), with: .color(tint))
      }
      switch tool {
      case .notebook:
        stroke([point(4, 8), point(11, 9), point(16, 12), point(21, 9), point(28, 8),
                point(28, 23), point(21, 24), point(16, 27), point(11, 24), point(4, 23), point(4, 8)], primary)
        stroke([point(16, 12), point(16, 26)], primary, 2)
        stroke([point(8, 14), point(12, 15)], detail, 2)
        stroke([point(8, 18), point(12, 19)], detail, 2)
        stroke([point(20, 17), point(22, 19), point(25, 14)], detail, 2)
      case .tutor:
        var bubble = Path()
        bubble.move(to: point(24, 15))
        bubble.addCurve(to: point(13, 24), control1: point(24, 22), control2: point(19, 24))
        bubble.addLines([point(13, 24), point(6, 28), point(7, 22)])
        bubble.addCurve(to: point(16, 6), control1: point(-2, 15), control2: point(5, 6))
        context.stroke(bubble, with: .color(primary), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        var sparkle = Path()
        sparkle.addLines([point(23, 2), point(25, 7), point(30, 9), point(25, 11),
                          point(23, 16), point(21, 11), point(16, 9), point(21, 7)])
        context.fill(sparkle, with: .color(detail))
        dot(10, 16, 1.6, primary)
        dot(15.5, 16, 1.6, primary)
      case .map:
        stroke([point(5, 23), point(15, 6), point(26, 25)], primary, 2.7)
        stroke([point(5, 23), point(17, 18), point(27, 13)], detail, 2)
        dot(5, 23, 3.4, primary)
        dot(15, 6, 3.4, primary)
        dot(26, 25, 3.4, primary)
        dot(17, 18, 3.1, detail)
        dot(27, 13, 2.5, detail)
      case .recording:
        for (i, height) in [3, 7, 12, 6, 9, 3].enumerated() {
          let x = CGFloat(6 + i * 4), half = CGFloat(height)
          stroke([point(x, 16 - half), point(x, 16 + half)], i < 3 ? primary : detail, 2.6)
        }
      }
    }
    .frame(width: size * 0.79, height: size * 0.79)
    .scaleEffect(settled ? 1 : 0.86)
    .offset(y: settled ? 0 : 2)
    .frame(width: size, height: size)
    .background(primary.opacity(0.11), in: look.tile(size * 0.32))
    .onAppear {
      guard !visible else { return }
      withAnimation(reduced || simple ? nil : .spring(duration: 0.28, bounce: 0.14)) { visible = true }
    }
    .allowsHitTesting(false).accessibilityHidden(true)
  }
}
