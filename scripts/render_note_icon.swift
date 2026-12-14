// swift scripts/render_note_icon.swift <output.iconset>
// Each representation is drawn at its actual pixel size for a crisp Dock and Finder icon.
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func rgb(_ value: Int) -> NSColor {
  NSColor(srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
          blue: CGFloat(value & 255) / 255, alpha: 1)
}

func render(_ pixels: Int) -> Data {
  let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  let context = NSGraphicsContext(bitmapImageRep: bitmap)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = context
  let cg = context.cgContext
  cg.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
  func surface(_ rect: NSRect, radius: CGFloat, start: Int, end: Int) {
    let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    NSGradient(starting: rgb(start), ending: rgb(end))!.draw(in: shape, angle: -68)
  }
  let tile = NSRect(x: 82, y: 82, width: 860, height: 860)
  surface(tile, radius: 191, start: 0x3A397B, end: 0x0B1026)
  let rim = NSBezierPath(roundedRect: tile.insetBy(dx: 3, dy: 3), xRadius: 188, yRadius: 188)
  let p: (CGFloat, CGFloat) -> NSPoint = NSPoint.init(x:y:)
  cg.saveGState()
  rim.addClip()
  for (x, y, c) in [(820, 800, 0x6B4DE1), (120, 135, 0x066D90)] {
    NSGradient(starting: rgb(c).withAlphaComponent(0.72), ending: rgb(c).withAlphaComponent(0))!
      .draw(fromCenter: p(CGFloat(x), CGFloat(y)), radius: 0, toCenter: p(CGFloat(x), CGFloat(y)), radius: 680, options: [])
  }
  cg.restoreGState()
  NSColor.white.withAlphaComponent(0.2).setStroke(); rim.lineWidth = 5; rim.stroke()

  // A folded page makes the two strokes of the A. Its loose lower edge
  // becomes a pen stroke at the join. Keep the mark legible at 16 points.
  let fold = NSBezierPath()
  fold.move(to: p(446, 745))
  fold.curve(to: p(580,748), controlPoint1: p(476,816), controlPoint2: p(551,816))
  fold.line(to: p(796,286))
  fold.curve(to: p(785,265), controlPoint1: p(803,272), controlPoint2: p(797,265))
  fold.line(to: p(692,265))
  fold.curve(to: p(633,304), controlPoint1: p(662,265), controlPoint2: p(645,276))
  fold.line(to: p(464,687)); fold.close()
  NSGradient(colors: [rgb(0x5843B0),rgb(0xAA94FF),rgb(0xCFD6FF)])!.draw(in: fold, angle: -58)

  let sheet = NSBezierPath()
  sheet.move(to: p(224,291))
  sheet.line(to: p(440,744))
  sheet.curve(to: p(587,732), controlPoint1: p(466,804), controlPoint2: p(556,816))
  sheet.curve(to: p(539,675), controlPoint1: p(574,758), controlPoint2: p(553,709))
  sheet.line(to: p(382,314))
  sheet.curve(to: p(309,265), controlPoint1: p(366,277), controlPoint2: p(344,265))
  sheet.line(to: p(242,265))
  sheet.curve(to: p(224,291), controlPoint1: p(224,265), controlPoint2: p(216,274))
  sheet.close()
  NSGradient(colors: [rgb(0xF7FFFF),rgb(0xB4EDFF),rgb(0x66DEF1)])!.draw(in: sheet, angle: -120)

  let swoop = NSBezierPath()
  swoop.move(to: p(261,369))
  swoop.curve(to: p(715,469), controlPoint1: p(395,499), controlPoint2: p(586,415))
  swoop.curve(to: p(333,289), controlPoint1: p(620,330), controlPoint2: p(414,424))
  swoop.curve(to: p(261,369), controlPoint1: p(295,287), controlPoint2: p(279,310))
  swoop.close()
  NSGradient(colors: [rgb(0x63DFF1),rgb(0xA7F9EB),rgb(0x78FFD4)])!.draw(in: swoop, angle: 12)
  let glint = NSBezierPath(ovalIn: NSRect(x: 711, y: 505, width: 94, height: 94))
  NSGradient(starting: rgb(0xDCFFF2), ending: rgb(0x6BF4DA))!.draw(in: glint, angle: -66)
  NSGraphicsContext.restoreGraphicsState()
  return bitmap.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
    try render(points * scale).write(to: output.appendingPathComponent(name))
  }
}
