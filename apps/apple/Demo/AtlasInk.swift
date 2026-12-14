import SwiftUI

/// A mirrored outline gives sparse notebooks a recognisable shape without
/// adding artificial nodes. Every connection drawn above it is note data.
enum AtlasInk {
  private static let silhouette: Path = {
    var lobe = Path()
    lobe.move(to: CGPoint(x: 0.489, y: 0.133))
    lobe.addCurve(to: CGPoint(x: 0.324, y: 0.033), control1: CGPoint(x: 0.478, y: 0.032), control2: CGPoint(x: 0.394, y: -0.007))
    lobe.addCurve(to: CGPoint(x: 0.163, y: 0.088), control1: CGPoint(x: 0.268, y: -0.001), control2: CGPoint(x: 0.203, y: 0.039))
    lobe.addCurve(to: CGPoint(x: 0.057, y: 0.253), control1: CGPoint(x: 0.094, y: 0.112), control2: CGPoint(x: 0.06, y: 0.174))
    lobe.addCurve(to: CGPoint(x: 0.023, y: 0.46), control1: CGPoint(x: 0.012, y: 0.308), control2: CGPoint(x: -0.006, y: 0.39))
    lobe.addCurve(to: CGPoint(x: 0.042, y: 0.666), control1: CGPoint(x: -0.003, y: 0.542), control2: CGPoint(x: 0.007, y: 0.618))
    lobe.addCurve(to: CGPoint(x: 0.137, y: 0.832), control1: CGPoint(x: 0.052, y: 0.773), control2: CGPoint(x: 0.088, y: 0.81))
    lobe.addCurve(to: CGPoint(x: 0.289, y: 0.946), control1: CGPoint(x: 0.167, y: 0.934), control2: CGPoint(x: 0.235, y: 0.968))
    lobe.addCurve(to: CGPoint(x: 0.484, y: 0.898), control1: CGPoint(x: 0.372, y: 1.018), control2: CGPoint(x: 0.456, y: 0.98))
    lobe.addCurve(to: CGPoint(x: 0.48, y: 0.69), control1: CGPoint(x: 0.5, y: 0.834), control2: CGPoint(x: 0.477, y: 0.773))
    lobe.addCurve(to: CGPoint(x: 0.486, y: 0.39), control1: CGPoint(x: 0.497, y: 0.58), control2: CGPoint(x: 0.47, y: 0.47))
    lobe.addCurve(to: CGPoint(x: 0.489, y: 0.133), control1: CGPoint(x: 0.498, y: 0.312), control2: CGPoint(x: 0.476, y: 0.223))
    lobe.closeSubpath()
    return lobe
  }()
  private static let folds: Path = {
    var path = Path()
    func arc(_ x: Double, _ y: Double, _ ax: Double, _ ay: Double,
             _ bx: Double, _ by: Double, _ u: Double, _ v: Double) {
      path.move(to: CGPoint(x: x,y: y))
      path.addCurve(to: CGPoint(x: u,y: v), control1: CGPoint(x: ax,y: ay), control2: CGPoint(x: bx,y: by))
    }
    arc(0.324,0.033,0.276,0.101,0.345,0.189,0.407,0.171)
    arc(0.057,0.253,0.16,0.156,0.264,0.23,0.24,0.371)
    arc(0.163,0.088,0.146,0.136,0.166,0.176,0.19,0.224)
    arc(0.023,0.46,0.09,0.475,0.085,0.300,0.154,0.348)
    arc(0.487,0.308,0.433,0.303,0.368,0.37,0.365,0.475)
    arc(0.49,0.55,0.363,0.55,0.374,0.43,0.25,0.471)
    arc(0.042,0.666,0.115,0.547,0.216,0.65,0.217,0.558)
    arc(0.137,0.832,0.105,0.74,0.2,0.671,0.268,0.741)
    arc(0.289,0.946,0.337,0.84,0.274,0.81,0.398,0.79)
    arc(0.48,0.69,0.447,0.632,0.342,0.669,0.332,0.613)
    return path
  }()

  static func brain(in ctx: inout GraphicsContext, transform: CGAffineTransform, look: StudioLook) {
    for right in [false, true] {
      let mapping = right ? transform.translatedBy(x: 1, y: 0).scaledBy(x: -1, y: 1) : transform
      let tint = right ? look.contrasting : look.accent
      let outline = silhouette.applying(mapping)
      ctx.fill(outline, with: .color(tint.opacity(0.053)))
      ctx.stroke(outline, with: .color(tint.opacity(0.26)), style: StrokeStyle(lineWidth: 1.4, lineJoin: .round))
      ctx.stroke(folds.applying(mapping), with: .color(tint.opacity(0.14)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
    }
  }

  static func palette(_ look: StudioLook) -> [Color] {
    [look.accent, look.contrasting, PageEmblem.Tint.lilac.color(in: look), PageEmblem.Tint.orange.color(in: look),
     PageEmblem.Tint.rose.color(in: look), PageEmblem.Tint.green.color(in: look)]
  }

  static func pulse(_ ctx: inout GraphicsContext, at point: CGPoint, tint: Color,
                    progress: CGFloat, radius: CGFloat) {
    let extent = radius + 2 + 16 * progress
    let ripple = CGRect(x: point.x - extent, y: point.y - extent, width: 2 * extent, height: 2 * extent)
    ctx.stroke(Path(ellipseIn: ripple), with: .color(tint.opacity(0.72 * (1 - progress))), lineWidth: 1.8)
  }
}
