import SwiftUI

/// Resolution-independent illustration for Quick Class and the live theme
/// picker. No network imagery, timers or continually animated backgrounds.
struct ThemeIllustration: View, Animatable {
  let look: StudioLook
  nonisolated var tilt: CGFloat = 0
  nonisolated var animatableData: CGFloat {
    get { tilt }
    set { tilt = newValue }
  }
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    let accent = look.accent, detail = look.contrasting, ink = look.ink, paper = look.paper
    let motif = look.motif
    let dark = scheme == .dark
    Canvas { ctx, size in
      guard size.width > 1 && size.height > 1 else { return }
      let u = min(size.height / 138, size.width / 190)
      ctx.translateBy(x: size.width - u * 230, y: size.height / 2 - u * 69)
      ctx.scaleBy(x: u, y: u)
      let dx = tilt * 4
      func disc(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat, _ color: Color, _ rim: Color? = nil) {
        let point = CGPoint(x: x, y: y)
        let ellipse = Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
        if let rim {
          ctx.fill(ellipse, with: .radialGradient(Gradient(colors: [.white.opacity(0.98), color, rim]),
                  center: CGPoint(x: point.x - radius * 0.34, y: point.y - radius * 0.45), startRadius: 0.2, endRadius: radius * 1.55))
          ctx.stroke(ellipse, with: .color(.white.opacity(0.42)), lineWidth: 0.7)
        } else { ctx.fill(ellipse, with: .color(color)) }
      }
      func line(_ points: [CGPoint], _ color: Color, width: CGFloat = 1) {
        var path = Path()
        path.addLines(points)
        ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
      }
      let glow = Path(ellipseIn: CGRect(x: 5, y: -85, width: 310, height: 310))
      ctx.fill(glow, with: .radialGradient(Gradient(colors: [accent.opacity(0.36), detail.opacity(0.12), .clear]),
                       center: CGPoint(x: 160, y: 70), startRadius: 0, endRadius: 155))
      if ThemePrints(look: look, motion: dx).draw(in: &ctx) { return }
      switch motif {
      case .orbit:
        let cx: CGFloat = 134 + dx
        for i in 0...32 {
          let x = CGFloat((19 + 77 * i) % 239), y = CGFloat((21 + 47 * i * i) % 137)
          disc(x, y, i.isMultiple(of: 5) ? 1.3 : 0.65, ink.opacity(0.35))
        }
        for i in 0...2 {
          var c = ctx
          c.translateBy(x: cx, y: 65)
          c.rotate(by: .degrees(Double(-22 + i * 7) - Double(dx)))
          let a = CGFloat(77 + i * 17), b = CGFloat(23 + i * 11)
          let ring = Path(ellipseIn: CGRect(x: -a, y: -b, width: a * 2, height: b * 2))
          c.stroke(ring, with: .color((i == 1 ? detail : accent).opacity(0.56)), lineWidth: i == 0 ? 1.2 : 0.68)
        }
        disc(cx, 65, 37, accent, NotebookPalette.color(0x272572, 0x38336E))
        var loop = Path()
        loop.move(to: CGPoint(x: cx - 69, y: 95))
        loop.addCurve(to: CGPoint(x: cx + 69, y: 34), control1: CGPoint(x: cx - 58, y: 123), control2: CGPoint(x: cx + 63, y: 74))
        ctx.stroke(loop, with: .linearGradient(Gradient(colors: [accent, .white, detail]),
            startPoint: CGPoint(x: 65, y: 92), endPoint: CGPoint(x: 187, y: 65)), lineWidth: 4.5)
        disc(202 + dx, 28, 10, detail, accent)
        disc(62 - dx, 97, 7.6, detail, accent)
        disc(187, 113, 3.8, .orange, .pink)
      case .ridge, .sunset:
        disc(159 + dx, 44, 25, motif == .sunset ? .orange : detail.opacity(0.58), accent)
        if motif == .sunset {
          for y in stride(from: 36, through: 68, by: 6) {
            line([CGPoint(x: 132 + dx, y: CGFloat(y)), CGPoint(x: 186 + dx, y: CGFloat(y))], paper.opacity(0.5))
          }
        } else {
          for i in 0..<9 {
            var arc = Path()
            arc.move(to: CGPoint(x: 30, y: i * 2))
            arc.addCurve(to: CGPoint(x: 224, y: 5), control1: CGPoint(x: 72, y: 82 - i * 6), control2: CGPoint(x: 165, y: -34 + i * 6))
            ctx.stroke(arc, with: .color(detail.opacity(0.17)), lineWidth: 2.3)
          }
        }
        for i in 0..<4 {
          var path = Path()
          let y = CGFloat(54 + i * 18)
          path.move(to: CGPoint(x: -30, y: 150))
          if motif == .sunset {
            path.addCurve(to: CGPoint(x: 270, y: y), control1: CGPoint(x: 94, y: y - 84),
                          control2: CGPoint(x: 134, y: y + 111 - 38 * CGFloat(i)))
          } else {
            for x in 0...8 {
              let bump = CGFloat([0, 12, 36, 5, 21, 39, 10, 15, 0][(x + i) % 9])
              path.addLine(to: CGPoint(x: CGFloat(35 * x) + dx * CGFloat(i), y: y + 29 - bump))
            }
          }
          path.addLine(to: CGPoint(x: 290, y: 160)); path.closeSubpath()
          let base = i.isMultiple(of: 2) ? accent : detail
          ctx.fill(path, with: .linearGradient(Gradient(colors: [base.opacity(0.40 + Double(i) * 0.09), paper.opacity(0.7)]),
                                            startPoint: CGPoint(x: 90, y: y), endPoint: CGPoint(x: 120, y: 159)))
          ctx.stroke(path, with: .color(ink.opacity(0.32)), lineWidth: 0.75)
        }
      case .water:
        for i in 0..<24 {
          let y = CGFloat(i * 4 + 31)
          var stroke = Path()
          stroke.move(to: CGPoint(x: -12, y: y + 8))
          stroke.addCurve(to: CGPoint(x: 253, y: y - 8), control1: CGPoint(x: 125, y: y + 66 - 3 * CGFloat(i) + dx),
                          control2: CGPoint(x: 122, y: y - 115 + 6 * CGFloat(i)))
          ctx.stroke(stroke, with: .linearGradient(Gradient(colors: [detail.opacity(0.18), accent.opacity(0.78), detail.opacity(0.8)]),
                    startPoint: .zero, endPoint: CGPoint(x: 210, y: 65)), lineWidth: 1.5)
        }
        disc(168 + dx, 35, 17, detail, accent)
        disc(195 - dx, 17, 6, accent, detail)
      case .blossom:
        for i in 0..<18 {
          var c = ctx
          c.translateBy(x: 144 + dx, y: 72)
          c.rotate(by: .degrees(Double(i) * 20 + Double(dx)))
          let petal = Path(ellipseIn: CGRect(x: -14, y: -94 + CGFloat(i % 3) * 13, width: 31, height: 92))
          c.fill(petal, with: .linearGradient(Gradient(colors: [(i.isMultiple(of: 3) ? detail : accent).opacity(0.45),
            paper.opacity(0.6)]), startPoint: CGPoint(x: 6, y: -88), endPoint: .zero))
          c.stroke(petal, with: .color((dark ? Color.white : accent).opacity(0.34)), lineWidth: 0.65)
        }
        disc(144 + dx, 72, 19, accent, detail)
      case .drafting:
        for i in 0..<14 {
          let offset = CGFloat(i * 16)
          line([CGPoint(x: offset, y: 0), CGPoint(x: offset, y: 140)], accent.opacity(0.19), width: 0.7)
          line([CGPoint(x: 0, y: offset), CGPoint(x: 240, y: offset)], accent.opacity(0.19), width: 0.7)
        }
        for i in 0..<4 {
          let y = CGFloat(75 - i * 15)
          let x = 138 + dx * CGFloat(i)
          let edges = [CGPoint(x: x, y: y - 26), CGPoint(x: x + 62, y: y + 3), CGPoint(x: x, y: y + 33),
                       CGPoint(x: x - 62, y: y + 3), CGPoint(x: x, y: y - 26)]
          var path = Path()
          path.addLines(edges)
          ctx.fill(path, with: .color((i.isMultiple(of: 2) ? accent : detail).opacity(0.21)))
          line(edges, i == 3 ? accent : ink.opacity(0.47), width: 1.25)
        }
        disc(201, 35, 4, detail)
      }
    }.mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .white, location: 0.39)],
                          startPoint: .leading, endPoint: .trailing))
    .accessibilityHidden(true).allowsHitTesting(false)
  }
}
