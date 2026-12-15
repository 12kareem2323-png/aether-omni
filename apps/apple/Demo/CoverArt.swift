import SwiftUI

/// Shared by the Mac notebook and the static website preview renderer.
enum PageCover: String, Codable, Sendable, CaseIterable, Identifiable {
  case alpine, ember, fjord, sakura, orbit, cyanotype, waves, lavender, plain
  var id: Self { self }
  static let pictures = allCases.filter { $0 != .plain }
  var title: String {
    switch self {
    case .alpine: "First light"
    case .ember: "Painted dunes"
    case .fjord: "Northern sky"
    case .sakura: "Spring tide"
    case .orbit: "Orbit"
    case .cyanotype: "Blueprint"
    case .waves: "Open sea"
    case .lavender: "Afterglow"
    case .plain: "No cover"
    }
  }

  // Sky, horizon, disc, distant to near silhouettes. Fixed contrasts keep
  // the small previews and the wide editor composition equally recognisable.
  var palette: [UInt32] {
    switch self {
    case .alpine: [0x578CBB, 0xFFE9C5, 0xFFF8CE, 0x93C2C6, 0x5589A2, 0x255373, 0x102D4A]
    case .ember: [0xE9593A, 0xFFD38C, 0xFFF0A3, 0xEB8D4B, 0xDB562A, 0xA72E34, 0x511F3A]
    case .fjord: [0x081C49, 0x54DCCD, 0xFCFBEE, 0x41849F, 0x305586, 0x182F60, 0x10183D]
    case .sakura: [0xF39BAB, 0xFFE3C9, 0xFFF5DD, 0xD693AD, 0xAE679A, 0x773F76, 0x3D275A]
    case .orbit: [0x0B1038, 0x5941B4, 0xFFF0EC, 0xFFC499, 0xDA8DB6, 0x9B6AE1, 0x362183]
    case .cyanotype: [0x113675, 0x147AAA, 0xD1FFFF, 0x52CBDB, 0x8DDCEF, 0xADDEF5, 0x072F68]
    case .waves: [0x95E3D9, 0xFCEAB3, 0xFFFBE5, 0x2DB3AD, 0x118F9C, 0x0B587D, 0x093655]
    case .lavender: [0x453387, 0xFEB09F, 0xFFEAD6, 0xC580BB, 0x945FBB, 0x5940A1, 0x241F5D]
    case .plain: []
    }
  }
}

/// Repaint only for size, art or a short user-initiated movement. The canvas
/// never schedules frames of its own. Pin the sun and stars to a true circle
/// instead of stretching them when the window gets wider.
struct CoverArt: View, Animatable {
  let picture: PageCover
  nonisolated var drift: CGFloat = 0
  nonisolated var animatableData: CGFloat {
    get { drift }
    set { drift = newValue }
  }

  var body: some View {
    let colors = picture.palette.map { value in
      Color(red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }
    Canvas { context, size in
      guard colors.count == 7, size.width > 0, size.height > 0 else { return }
      let scene = Landscape(ctx: context, w: size.width, h: size.height, shift: drift, c: colors)
      scene.draw(picture)
    }
    .clipped().accessibilityHidden(true)
  }

  private struct Landscape {
    var ctx: GraphicsContext
    let w, h, shift: CGFloat
    let c: [Color]
    var rect: Path { Path(CGRect(x: 0, y: 0, width: w, height: h)) }
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * w, y: y * h) }
    func disc(at point: CGPoint, _ r: CGFloat) -> Path {
      Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
    }

    func draw(_ picture: PageCover) {
      ctx.fill(rect, with: .linearGradient(Gradient(colors: [c[0], c[1]]), startPoint: p(0, 0), endPoint: p(0, 0.74)))
      if picture == .cyanotype { drafting(); return }
      if picture == .orbit { orrery(); return }
      let dark = picture == .fjord || picture == .lavender
      if picture == .fjord { aurora() }
      if dark { stars(upTo: 0.62) }
      let sun = p((picture == .ember || picture == .sakura ? 0.34 : 0.69) + 0.012 * shift, 0.36 - 0.04 * shift)
      let r = h * (picture == .fjord ? 0.081 : picture == .ember ? 0.205 : 0.143)
      ctx.fill(rect, with: .radialGradient(Gradient(colors: [c[2].opacity(0.54), c[2].opacity(0)]),
        center: sun, startRadius: r * 0.7, endRadius: h * 0.88))
      ctx.fill(disc(at: sun, r), with: .color(c[2]))

      if picture == .sakura || picture == .ember || picture == .waves || picture == .lavender {
        for i in 0..<4 {
          let level = CGFloat(i)
          var hill = Path()
          hill.move(to: p(-0.05, 1.04))
          for x in 0...88 {
            let t = CGFloat(x) / 80 - 0.05
            let phase = (level + 1) * 1.92 + shift * (0.12 + level * 0.09)
            let k: CGFloat = picture == .waves ? 16.2 : 7.4
            let y = 0.48 + level * 0.12 + 0.093 * sin(t * k + phase) + 0.041 * cos(t * 12 - phase)
            hill.addLine(to: p(t, y))
          }
          hill.addLine(to: p(1.05, 1.04))
          hill.closeSubpath()
          ctx.fill(hill, with: .linearGradient(Gradient(colors: [c[3 + i], c[min(6, 4 + i)]]),
                    startPoint: p(0.16, 0.36), endPoint: p(0.95, 1.22)))
          if picture == .waves || picture == .ember {
            for j in 1...4 {
              let line = hill.applying(.init(translationX: 0, y: h * CGFloat(j) * 0.021))
              ctx.stroke(line, with: .color(c[2].opacity(0.30 - Double(j) * 0.05)), lineWidth: max(0.5, h * 0.006))
            }
          }
        }
        if picture == .sakura { blossom() }
      } else {
        ridge([0.56,0.41,0.48,0.17,0.44,0.32,0.53,0.49,0.56,0.34,0.6,0.48,0.42,0.25,0.38,0.40,0.5], 3, snow: true)
        ridge([0.34,0.48,0.25,0.42,0.56,0.43,0.66,0.57,0.63,0.61,0.53,0.58,0.30,0.47,0.37,0.46,0.25], 4, snow: true)
        ridge([0.36,0.45,0.54,0.58,0.55,0.61,0.69,0.7,0.76,0.73,0.70,0.75,0.70,0.63,0.57,0.42,0.46], 5)
        lake(sun)
        forest()
      }
      if !dark && picture != .sakura { birds() }
    }

    func ridge(_ y: [CGFloat], _ layer: Int, snow: Bool = false) {
      let dx = (CGFloat(layer) - 3.6) * shift * 0.02
      let step = 1.1 / CGFloat(y.count - 1)
      var path = Path()
      path.move(to: p(-0.08, 1))
      for i in y.indices {
        let x = -0.05 + dx + CGFloat(i) * step
        if i > 0 {
          path.addLine(to: p(x - step * 0.6, 0.55*y[i-1] + 0.45*y[i] - 0.018))
          path.addLine(to: p(x - step * 0.36, 0.38*y[i-1] + 0.62*y[i] + 0.014))
        }
        path.addLine(to: p(x,y[i]))
      }
      path.addLine(to: p(1.08, 1))
      path.closeSubpath()
      ctx.fill(path, with: .color(c[layer]))
      guard snow else { return }
      for i in 1..<(y.count - 1) where y[i] + 0.075 < min(y[i-1],y[i+1]) {
        let x = -0.05 + dx + CGFloat(i) * step
        var ice = Path()
        ice.addLines([p(x,y[i]), p(x-step*0.32, y[i]+0.068), p(x-step*0.09,y[i]+0.052),
                      p(x+step*0.1,y[i]+0.11),p(x+step*0.13,y[i]+0.048),p(x+step*0.43,y[i]+0.071)])
        ice.closeSubpath()
        ctx.fill(ice, with: .color(c[2].opacity(layer == 3 ? 0.82 : 0.62)))
      }
    }

    func lake(_ sun: CGPoint) {
      ctx.fill(Path(CGRect(x: 0, y: h * 0.72, width: w, height: h * 0.29)), with:
        .linearGradient(Gradient(colors: [c[1], c[4]]), startPoint: p(0,0.72), endPoint: p(0,1)))
      for i in 0..<23 {
        let y = h * (0.728 + CGFloat(i) * 0.012)
        let x = sun.x + sin(CGFloat(i) * 9.2) * h * 0.062
        let half = h * (0.14 + CGFloat(i % 5) * 0.034)
        var reflection = Path()
        reflection.move(to: CGPoint(x: x - half, y: y))
        reflection.addLine(to: CGPoint(x: x + half, y: y))
        ctx.stroke(reflection, with: .color(c[2].opacity(0.62 - Double(i) * 0.022)), lineWidth: h * 0.008)
      }
    }

    func forest() {
      var silhouette = Path()
      silhouette.move(to: p(-0.04,1))
      let n = Int(min(170, max(50, w * 0.39)))
      for i in 0...n {
        let t = CGFloat(i) / CGFloat(n) * 1.12 - 0.06 + shift * 0.03
        let base = 1.04 - abs(t - 0.59) * 0.75 + 0.045 * sin(t * 19)
        let a = h * (0.03 + CGFloat((i * 71) % 43) * 0.002) * abs(t - 0.57) * 3.4
        let point = p(t,base)
        let b = max(w / CGFloat(n) * 0.5, a * 0.27)
        silhouette.addLine(to: CGPoint(x: point.x-b, y: point.y))
        silhouette.addLine(to: CGPoint(x: point.x-b*0.41, y: point.y-a*0.42))
        silhouette.addLine(to: CGPoint(x: point.x-b*0.68, y: point.y-a*0.38))
        silhouette.addLine(to: CGPoint(x: point.x, y: point.y-a))
        silhouette.addLine(to: CGPoint(x: point.x+b*0.55, y: point.y-a*0.36))
        silhouette.addLine(to: CGPoint(x: point.x+b*0.31, y: point.y-a*0.40))
        silhouette.addLine(to: CGPoint(x: point.x+b, y: point.y))
      }
      silhouette.addLine(to: p(1.07, 1.1))
      silhouette.closeSubpath()
      ctx.fill(silhouette, with: .color(c[6]))
    }

    func stars(upTo limit: CGFloat) {
      for i in 0..<78 {
        let x = CGFloat((73 * i + 21) % 193) / 193
        let y = CGFloat((127 * i * i + i * 3 + 1) % 179) / 179
        if y > limit { continue }
        let r = max(0.5, h * (i.isMultiple(of: 7) ? 0.009 : 0.004))
        ctx.fill(disc(at: p(x,y),r), with: .color(.white.opacity(i.isMultiple(of: 4) ? 0.9 : 0.48)))
      }
    }

    func aurora() {
      for i in 0...2 {
        let dy = CGFloat(i) * 0.089
        var curve = Path()
        curve.move(to: p(-0.12,-0.3))
        curve.addLine(to: p(1.12,-0.3))
        curve.addLine(to: p(1.12,0.33+dy))
        curve.addCurve(to: p(0.49,0.26+dy), control1: p(0.77,-0.26+dy),
                       control2: p(0.68-shift*0.08,0.81+dy))
        curve.addCurve(to: p(-0.12,0.36+dy), control1: p(0.27,-0.23+dy),
                       control2: p(0.2+shift*0.08,0.63+dy))
        let tint = i.isMultiple(of: 2) ? Color.mint : Color.purple
        ctx.fill(curve, with: .linearGradient(Gradient(colors: [tint.opacity(0), tint.opacity(0.57)]),
                 startPoint: p(0,0.02+dy), endPoint: p(0,0.41+dy)))
      }
    }

    func drafting() {
      var grid = Path()
      let gap = h / 8
      for i in 1..<Int(min(170, w / gap + 1)) {
        grid.move(to: CGPoint(x: CGFloat(i)*gap, y: 0)); grid.addLine(to: CGPoint(x: CGFloat(i)*gap, y: h))
      }
      for i in 1...7 {
        let y = CGFloat(i)*gap
        grid.move(to: CGPoint(x: 0,y: y)); grid.addLine(to: CGPoint(x: w,y: y))
      }
      ctx.stroke(grid, with: .color(c[2].opacity(0.22)), lineWidth: 0.54)
      for i in 0..<4 {
        var path = Path()
        for j in 0...144 {
          let t = CGFloat(j)/144
          path.addLineFromStart(p(t, 0.53 + (0.31 - 0.05 * CGFloat(i)) * sin(t * 15 + shift * 0.56 + CGFloat(i) * 0.48)))
        }
        ctx.stroke(path, with: .color(c[2].opacity(1 - Double(i)*0.21)), lineWidth: max(0.8,h*0.012))
      }
      for i in 1...3 {
        let r = CGFloat(i)*0.13*h
        ctx.stroke(disc(at: p(0.67,0.5),r), with: .color(c[2].opacity(0.83)), lineWidth: 0.9)
      }
    }

    func orrery() {
      stars(upTo: 1)
      let center = p(0.52 + shift * 0.03, 0.52)
      ctx.fill(rect, with: .radialGradient(Gradient(colors: [c[3].opacity(0.6), c[4].opacity(0)]),
               center: center, startRadius: 0, endRadius: h * 0.93))
      var scene = ctx
      scene.translateBy(x: center.x, y: center.y)
      scene.rotate(by: .degrees(-15 + shift * 5))
      for i in 1...4 {
        let x = h * (CGFloat(i) * 0.43 + 0.19), y = h * CGFloat(i) * 0.104
        scene.stroke(Path(ellipseIn: .init(x: -x, y: -y, width: 2*x, height: 2*y)),
                     with: .color(c[2].opacity(0.41)), lineWidth: max(0.5,h * 0.006))
        let angle = 2.35 * CGFloat(i) + shift * 0.36
        scene.fill(disc(at: CGPoint(x: cos(angle)*x, y: sin(angle)*y),h * CGFloat(i+2) * 0.009),
                   with: .color(i.isMultiple(of: 2) ? .mint : c[3]))
      }
      scene.fill(disc(at: .zero, h * 0.30), with:
        .radialGradient(Gradient(colors: [c[2], c[3], c[4], c[6]]), center: .init(x: -h*0.11, y: -h*0.16),
                        startRadius: h*0.012, endRadius: h*0.45))
      var ring = Path()
      ring.move(to: .init(x: -h*0.61, y: 0))
      ring.addCurve(to: .init(x: h*0.61, y: 0), control1: .init(x: -h*0.6, y: h*0.15), control2: .init(x: h*0.6, y: h*0.15))
      scene.stroke(ring, with: .color(c[2].opacity(0.88)), lineWidth: h*0.025)
    }

    func birds() {
      for i in 0..<4 {
        let n = CGFloat(i)
        let point = p(0.46 + 0.049*n + shift * 0.023, 0.24 - 0.04*n + (i.isMultiple(of: 2) ? 0 : 0.08))
        let r = h * (i == 0 ? 0.039 : 0.027)
        var path = Path()
        path.move(to: CGPoint(x: point.x-r,y: point.y))
        path.addQuadCurve(to: CGPoint(x: point.x,y: point.y+r*0.43), control: CGPoint(x: point.x-r*0.16,y: point.y-r*0.23))
        path.addQuadCurve(to: CGPoint(x: point.x+r,y: point.y), control: CGPoint(x: point.x+r*0.16,y: point.y-r*0.23))
        ctx.stroke(path, with: .color(c[6].opacity(0.7)), lineWidth: max(0.7,r*0.21))
      }
    }

    func blossom() {
      for i in 0..<27 {
        let x = CGFloat(i * 29 % 151) / 151
        let y = CGFloat((i * i + 17) * 89 % 157) / 177
        var petal = ctx
        petal.translateBy(x: (x + shift * 0.035) * w, y: y * h)
        petal.rotate(by: .degrees(Double(i)*37 + shift * 26))
        petal.fill(Path(ellipseIn: .init(x: 0,y: 0,width: h*0.047,height: h*0.025)),
                   with: .color(.white.opacity(0.65)))
      }
    }
  }
}

private extension Path {
  mutating func addLineFromStart(_ point: CGPoint) {
    if isEmpty { move(to: point) } else { addLine(to: point) }
  }
}
