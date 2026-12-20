import SwiftUI

/// Draw each cover in a 230 × 138 point space. The right half remains
/// recognisable on tiny swatches. No texture uploads or off-screen animation.
struct ThemePrints {
  let look: StudioLook
  let motion: CGFloat

  func draw(in ctx: inout GraphicsContext) -> Bool {
    guard let theme = look.preset else { return false }
    let a = look.accent, b = look.contrasting, ink = look.ink, stock = look.paper
    let x = CGFloat(141) + motion
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
    func polar(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ angle: CGFloat) -> CGPoint {
      point(cx + r * cos(angle), cy + r * sin(angle))
    }
    func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> Path {
      Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
    }
    func fill(_ path: Path, _ color: Color, _ end: Color? = nil) {
      if let end {
        let box = path.boundingRect
        ctx.fill(path, with: .linearGradient(Gradient(colors: [color, end]),
          startPoint: point(box.minX, box.minY), endPoint: point(box.maxX, box.maxY)))
      } else { ctx.fill(path, with: .color(color)) }
    }
    func stroke(_ path: Path, _ color: Color, _ weight: CGFloat = 1) {
      ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: weight, lineCap: .round, lineJoin: .round))
    }
    func path(_ vertices: [CGPoint]) -> Path {
      var p = Path()
      p.addLines(vertices)
      return p
    }
    func line(_ start: CGPoint, _ end: CGPoint, _ color: Color, _ weight: CGFloat = 1) {
      stroke(path([start, end]), color, weight)
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat = 0) -> Path {
      Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: radius)
    }
    func spark(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
      var p = Path()
      p.move(to: point(x, y - r))
      for i in 0...3 {
        p.addQuadCurve(to: polar(x, y, r, .pi / 2 * CGFloat(i)), control: point(x, y))
      }
      fill(p, color)
    }
    func dial(_ cx: CGFloat, _ cy: CGFloat, _ radius: CGFloat, _ count: Int) {
      stroke(circle(cx, cy, radius), a.opacity(0.6), 1.2)
      stroke(circle(cx, cy, radius - 5), a.opacity(0.35))
      for i in 0..<count {
        let angle = CGFloat(i) * .pi * 2 / CGFloat(count)
        let full = i.isMultiple(of: 5)
        line(polar(cx, cy, radius - (full ? 12 : 8), angle), polar(cx, cy, radius - 4, angle),
             full ? b : a.opacity(0.64), full ? 1.5 : 0.75)
      }
    }
    func leaf(_ from: CGPoint, _ to: CGPoint, _ width: CGFloat, _ color: Color) {
      let mid = point((from.x + to.x) / 2, (from.y + to.y) / 2)
      let angle = atan2(to.y - from.y, to.x - from.x) + .pi / 2
      var p = Path()
      p.move(to: from)
      p.addQuadCurve(to: to, control: polar(mid.x, mid.y, width, angle))
      p.addQuadCurve(to: from, control: polar(mid.x, mid.y, width * 0.88, angle + .pi))
      fill(p, color.opacity(0.9), color.opacity(0.23))
      stroke(p, color.opacity(0.7), 0.8)
      line(from, to, stock.opacity(0.7), 0.8)
    }
    func word(_ text: String, _ font: Font, _ color: Color, _ position: CGPoint) {
      ctx.draw(Text(text).font(font).foregroundColor(color), at: position)
    }

    switch theme {
    case .halo, .dusk, .fjord, .marine, .sakura, .blueprint: return false
    case .blueHour:
      fill(circle(164 + motion, 40, 18), .white)
      fill(circle(171 + motion, 35, 17), Color(red: 0.17, green: 0.17, blue: 0.22))
      for (i, color) in [b, a, ink].enumerated() {
        let y = CGFloat(69 + 17 * i)
        let x0 = CGFloat(22 + 22 * i) + motion
        var peaks = path([point(-6, y + 41), point(x0 + 73, y - 20), point(x0 + 121, y + 8),
                          point(211, y - 5), point(238, y + 11), point(238, 148), point(-6, 148)])
        peaks.closeSubpath()
        fill(peaks, color.opacity(0.3 + Double(i) * 0.16))
      }
    case .stickerBook:
      var ribbon = Path()
      ribbon.move(to: point(65, 143))
      ribbon.addCurve(to: point(x + 39, 91), control1: point(131, -42), control2: point(222, 4))
      ribbon.addCurve(to: point(237, 55), control1: point(x - 30, 174), control2: point(88, 17))
      stroke(ribbon, StudyStudio.rgb(0x4da2ff), 19)
      for (cx, cy, color) in [(x - 31, 57.0, UInt32(0xffd731)), (x + 49, 91.0, 0x55db9c)] {
        let spot = circle(cx, cy, 20)
        fill(spot, StudyStudio.rgb(color))
        stroke(spot, .black, 2)
        line(point(cx - 9, cy), point(cx - 3, cy + 6), .black, 3)
        line(point(cx - 3, cy + 6), point(cx + 10, cy - 7), .black, 3)
      }
    case .observatory:
      for i in 0..<25 {
        spark(CGFloat(35 + i * 43 % 201), CGFloat(6 + i * i * 7 % 127), i % 4 == 0 ? 4 : 1.6, b)
      }
      let points = [point(48, 83), point(74, 32), point(117, 56), point(143, 28), point(190, 76), point(212, 27)]
      stroke(path(points), ink.opacity(0.55))
      for p in points { fill(circle(p.x, p.y, 2.4), b) }
      fill(circle(x, 74, 43), a, b)
      fill(circle(x + 16, 59, 38), stock)
      spark(x + 10, 56, 17, a)
      spark(x + 39, 78, 7, b)
    case .nord:
      for j in 0..<3 {
        let cx = x + CGFloat(j - 1) * 64
        let cy: CGFloat = j == 1 ? 64 : (j == 0 ? 25 : 103)
        let size: CGFloat = j == 1 ? 55 : 18
        let color = j == 1 ? a : b
        for i in 0..<6 {
          let angle = CGFloat(i) * .pi / 3 + 0.25 + motion * 0.01
          line(point(cx, cy), polar(cx, cy, size, angle), color, 2.1)
          for k in [0.48, 0.69] as [CGFloat] {
            let u = polar(cx, cy, size * k, angle)
            for sign: CGFloat in [-1, 1] {
              line(u, polar(u.x, u.y, size * 0.26, angle + sign * 0.85), color, 1.6)
            }
          }
          fill(circle(polar(cx, cy, size, angle).x, polar(cx, cy, size, angle).y, 2), color)
        }
      }
    case .koi:
      for r in [22, 41, 57, 78] as [CGFloat] { stroke(circle(x, 68, r), b.opacity(0.24)) }
      for j in 0..<2 {
        var koi = ctx
        koi.translateBy(x: x, y: 68)
        koi.rotate(by: .degrees(Double(j) * 180 - 22 + Double(motion)))
        var fish = Path()
        fish.move(to: point(-13, -38))
        fish.addCurve(to: point(40, 14), control1: point(42, -44), control2: point(49, 0))
        fish.addCurve(to: point(20, 12), control1: point(35, 24), control2: point(24, 24))
        fish.addQuadCurve(to: point(-13, -38), control: point(22, -27))
        let color = j == 0 ? a : b
        koi.fill(fish, with: .color(color.opacity(0.84)))
        koi.fill(path([point(-10, -38), point(-29, -47), point(-25, -38), point(-36, -27)]), with: .color(color))
        koi.fill(circle(34, 11, 2.4), with: .color(stock))
        koi.fill(circle(26, -8, 6), with: .color(stock.opacity(0.64)))
      }
    case .glacier, .alpine:
      let ice = theme == .glacier
      for i in 0..<3 {
        let cx = x + CGFloat(i == 0 ? -57 : i == 1 ? 55 : 0)
        let y: CGFloat = i == 2 ? 13 : 44
        let left = point(cx - 72, 112), top = point(cx, y), right = point(cx + 62, 112)
        fill(path([left, top, right]), i == 2 ? a : b.opacity(0.61), stock)
        fill(path([top, right, point(cx - 9, 90)]), i == 2 ? b.opacity(0.92) : ink.opacity(0.22), a.opacity(0.4))
        fill(path([top, point(cx + 24, y + 40), point(cx + 8, y + 30), point(cx - 9, y + 42),
                   point(cx - 13, y + 29), point(cx - 31, y + 43)]), .white.opacity(0.86), stock)
        stroke(path([left, top, right]), ink.opacity(0.35), 0.7)
      }
      if ice {
        for i in 0..<9 {
          let edge = CGFloat(i * 8), y = CGFloat(112 + i * 3)
          line(point(30 + edge, y), point(233 - edge, y), i % 2 == 0 ? a.opacity(0.5) : b.opacity(0.44), 1.6)
        }
      } else {
        for i in 0..<11 {
          let cx = CGFloat(26 + i * 22), height = CGFloat(24 + i * i * 21 % 40)
          fill(path([point(cx - 16, 142), point(cx, 142 - height), point(cx + 16, 142)]), a, ink)
        }
      }
    case .field:
      dial(x, 70, 56, 60)
      for i in 0..<8 {
        let angle = CGFloat(i) * .pi / 4 - 0.41
        let tip = polar(x, 70, i % 2 == 0 ? 41 : 20, angle)
        fill(path([point(x, 70), polar(x, 70, 7, angle - .pi / 2), tip]), i == 6 ? b : a.opacity(0.9))
        fill(path([point(x, 70), polar(x, 70, 7, angle + .pi / 2), tip]), i == 6 ? b.opacity(0.5) : a.opacity(0.4))
      }
      fill(circle(x, 70, 5), stock); stroke(circle(x, 70, 5), b, 2)
    case .herbarium, .lavender:
      let lavender = theme == .lavender
      for branch in 0..<3 {
        let bottom = point(x + CGFloat(branch * 7), 148)
        let top = point(x + CGFloat(branch * 57 - 49), CGFloat(branch == 1 ? 8 : 32))
        let count = lavender ? 10 : 6
        line(bottom, top, a, 1.6)
        for i in 0..<count {
          let at = CGFloat(i + 1) / CGFloat(count + 1)
          let origin = point(bottom.x * (1 - at) + top.x * at, bottom.y * (1 - at) + top.y * at)
          let direction: CGFloat = i % 2 == 0 ? -1 : 1
          let bud = lavender && at > 0.46
          let width: CGFloat = bud ? 11 : (lavender ? 7 : 18)
          let end = point(origin.x + direction * (bud ? 10 : 27) + CGFloat(branch - 1) * 6,
                          origin.y - (bud ? 16 : 25))
          leaf(origin, end, width, bud || (!lavender && i % 5 == 0) ? b : a)
        }
      }
    case .coral:
      for i in 0..<4 {
        let base = point(x + CGFloat(i * 36 - 65), 146)
        let color = i % 2 == 0 ? b : a
        for j in 0..<4 {
          let f = CGFloat(j)
          let up = CGFloat(80 + (i * 13 + j * 33) % 48)
          var p = Path()
          p.move(to: base)
          let tip = point(base.x + f * 15 - 22, base.y - up + abs(f - 2) * 21)
          p.addCurve(to: tip, control1: point(base.x + 12, 93), control2: point(tip.x - 12, tip.y + 56))
          stroke(p, color.opacity(0.82), 5)
          fill(circle(tip.x, tip.y, 5), color)
        }
      }
      for i in 0...9 { stroke(circle(CGFloat(59 + i * 37 % 160), CGFloat(7 + i * 27 % 73), CGFloat(2 + i % 4)), b.opacity(0.64)) }
    case .citrus:
      for i in 0..<2 {
        let cx = x + CGFloat(i * 47 - 19), cy = CGFloat(56 + i * 33), r = CGFloat(50 - 10 * i)
        let color = i == 0 ? a : b
        fill(circle(cx, cy, r), stock)
        stroke(circle(cx, cy, r), color, 5)
        for s in 0..<9 {
          var wedge = Path()
          let theta = Double(s) * 40 + Double(motion)
          wedge.move(to: point(cx, cy))
          wedge.addArc(center: point(cx, cy), radius: r - 6, startAngle: .degrees(theta),
                       endAngle: .degrees(theta + 36), clockwise: false)
          wedge.closeSubpath()
          fill(wedge, color.opacity(0.9), color.opacity(0.31))
        }
        fill(circle(cx, cy, 6), stock)
      }
      leaf(point(x + 9, 52), point(x + 62, 19), 27, b)
    case .espresso:
      fill(circle(x, 79, 52), ink.opacity(0.17), a.opacity(0.4))
      stroke(circle(x, 79, 48), stock, 3)
      stroke(box(x + 29, 63, 24, 32, 10), stock, 8)
      fill(circle(x, 77, 38), a, ink)
      stroke(circle(x, 77, 38), stock, 5)
      for i in 0..<4 {
        let y = CGFloat(53 + i * 8)
        let length = CGFloat(10 + i * 4)
        leaf(point(x, y + 13), point(x - length, y), 10, stock)
        leaf(point(x, y + 13), point(x + length, y), 10, stock)
      }
      line(point(x, 58), point(x, 102), stock, 2)
    case .desert:
      fill(circle(x + 26, 40, 26), b.opacity(0.8), a)
      for j in 0...7 {
        let y = CGFloat(58 + j * 9)
        var p = Path()
        p.move(to: point(12, y + 19))
        p.addCurve(to: point(262, y + 8), control1: point(x, y - 80), control2: point(x + 8, y + 64))
        p.addLine(to: point(255, 159)); p.addLine(to: point(12, 159))
        fill(p, a.opacity(0.28), stock)
        stroke(p, ink.opacity(0.35), 0.7)
      }
    case .manuscript, .letterpress:
      let vintage = theme == .manuscript
      for j in 0..<3 {
        let left = x - CGFloat(41 - j * 5), top = CGFloat(23 - j * 5)
        let page = box(left, top, 78, 102, 5)
        fill(page, stock); stroke(page, a, 1.5)
        if j == 2 {
          word(vintage ? "A" : "Aa", .system(size: 35, weight: .bold, design: .serif), a, point(left + 39, top + 30))
          for k in 0..<6 {
            let y = top + CGFloat(57 + k * 6)
            line(point(left + 12, y), point(left + CGFloat(k == 5 ? 49 : 67), y), ink.opacity(0.48))
          }
        }
      }
      if vintage {
        leaf(point(x + 16, 99), point(x + 73, 23), 37, b)
        line(point(x + 1, 118), point(x + 63, 36), ink, 1.5)
      } else {
        fill(box(x - 64, 48, 58, 52, 3), b, a)
        word("¶", .system(size: 37, weight: .semibold, design: .serif), stock, point(x - 35, 74))
      }
    case .mulberry:
      for i in 0...3 {
        for j in 0..<(4 - i) {
          let p = point(x - 38 + CGFloat(j * 25 + i * 12), CGFloat(49 + i * 22))
          fill(circle(p.x, p.y, 14), i.isMultiple(of: 2) ? a : b, ink.opacity(0.85))
          fill(circle(p.x - 4, p.y - 6, 3), stock.opacity(0.65))
        }
      }
      leaf(point(x, 36), point(x + 56, 7), 25, b)
      leaf(point(x, 36), point(x - 38, 11), 22, a)
    case .brass:
      for j in 0...4 {
        var p = Path()
        let y = CGFloat(j * 11 + 48)
        p.move(to: point(12, y + 9))
        p.addCurve(to: point(240, y), control1: point(125, y - 57), control2: point(145, y + 61))
        stroke(p, ink.opacity(0.48), 1.1)
      }
      word("♫", .system(size: 98, weight: .bold, design: .serif), a, point(x, 68))
      word("♪", .system(size: 54, weight: .medium, design: .serif), b, point(x + 57, 48))
    case .arcade:
      // A tiny joystick with a fire button, drawn in square pixels.
      let lines = ["00011100000", "00111110000", "00011100000", "00001000000",
                   "00001000110", "01111111110", "11111111111", "11000000011"]
      for (j, row) in lines.enumerated() {
        for (i, pixel) in row.enumerated() where pixel == "1" {
          fill(box(x - 57 + CGFloat(i * 10), CGFloat(25 + j * 10), 9.6, 9.6, 1.4), j < 4 ? b : a)
        }
      }
      for i in 0..<5 { spark(CGFloat(40 + i * 39), CGFloat(i % 2 == 0 ? 117 : 17), 7, b) }
    case .terminal:
      let window = box(x - 68, 20, 137, 94, 6)
      fill(window, stock, a.opacity(0.10)); stroke(window, a, 1.6)
      for i in 0..<3 { fill(circle(x - 57 + CGFloat(i * 9), 30, 2.5), i == 0 ? b : a) }
      line(point(x - 68, 40), point(x + 69, 40), a)
      word(">_", .system(size: 35, design: .monospaced), a, point(x - 30, 72))
      for i in 0...2 { fill(box(x - 4, CGFloat(i * 10 + 62), CGFloat(49 - i * 9), 3, 1), i == 2 ? b : a.opacity(0.62)) }
    case .drafting:
      dial(x + 8, 69, 46, 40)
      for p in [CGFloat(-1), 1] {
        line(point(x + 8, 5), point(x + 8, 137), b.opacity(0.6))
        line(point(37, 69), point(225, 69), b.opacity(0.6))
        line(point(x - 69, 69 + p * 46), point(x + 9, 69 + p * 46), ink.opacity(0.5))
        fill(path([point(x - 59, 69 + p * 46), point(x - 63, 69 + p * 36), point(x - 55, 69 + p * 36)]), a)
      }
      line(point(x - 59, 26), point(x - 59, 111), a)
      stroke(circle(x + 8, 69, 21), b, 1.5)
    case .slate, .graphite, .zine:
      if theme == .slate {
        for i in 0..<7 {
          let y = CGFloat(90 - i * 11), dx = CGFloat(i * 3)
          let plate = path([point(x - 76 + dx, y), point(x - 13 + dx, y - 18),
                            point(x + 57 + dx, y + 5), point(x - 13 + dx, y + 26), point(x - 76 + dx, y)])
          fill(plate, stock, i % 3 == 1 ? b : a); stroke(plate, ink.opacity(0.56))
        }
      } else if theme == .graphite {
        for i in 0..<55 {
          var loop = ctx
          loop.translateBy(x: x, y: 68)
          loop.rotate(by: .degrees(Double(i * 3) + Double(motion)))
          loop.stroke(Path(ellipseIn: CGRect(x: -67, y: -22, width: 126, height: 49)),
                      with: .color(i % 8 == 0 ? b : a.opacity(0.53)), lineWidth: 0.75)
        }
      } else {
        for i in 0..<15 {
          let radius: CGFloat = i.isMultiple(of: 2) ? 59 : 29
          let start = CGFloat(i) * 2 * .pi / 15
          fill(path([point(x, 69), polar(x, 69, radius, start), polar(x, 69, 70, start + 0.38)]),
               i.isMultiple(of: 2) ? b : a, a.opacity(0.55))
        }
        fill(circle(x, 69, 30), stock)
        word("!", .system(size: 44, weight: .black), a, point(x, 69))
      }
    }
    return true
  }
}
