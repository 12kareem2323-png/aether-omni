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
  surface(tile, radius: 187, start: 0x8061C3, end: 0x38274E)
  let rim = NSBezierPath(roundedRect: tile.insetBy(dx: 2, dy: 2), xRadius: 185, yRadius: 185)
  NSColor.white.withAlphaComponent(0.18).setStroke(); rim.lineWidth = 4; rim.stroke()

  cg.saveGState()
  cg.translateBy(x: 506, y: 512)
  cg.rotate(by: 5 * .pi / 180)
  surface(NSRect(x: -244, y: -304, width: 492, height: 596), radius: 52, start: 0x382346, end: 0x2D1B40)
  surface(NSRect(x: -244, y: -287, width: 484, height: 590), radius: 48, start: 0xD9CBDF, end: 0xB29DBE)
  surface(NSRect(x: -244, y: -269, width: 484, height: 583), radius: 48, start: 0xFFFCF5, end: 0xF0E9EE)
  let spine = NSBezierPath()
  spine.move(to: NSPoint(x: -178, y: -267)); spine.line(to: NSPoint(x: -178, y: 311))
  rgb(0xD5C7DA).setStroke(); spine.lineWidth = 7; spine.stroke()

  let ribbon = NSBezierPath()
  ribbon.move(to: NSPoint(x: 89, y: 314)); ribbon.line(to: NSPoint(x: 158, y: 314))
  ribbon.line(to: NSPoint(x: 158, y: 123)); ribbon.line(to: NSPoint(x: 124, y: 149))
  ribbon.line(to: NSPoint(x: 89, y: 123)); ribbon.close()
  NSGradient(starting: rgb(0xF0A262), ending: rgb(0xC76749))!.draw(in: ribbon, angle: -92)

  for (x, y, width, height, tone) in [(-117, 58, 206, 23, 0x543D70),
                                        (-117, -20, 280, 15, 0xBAA9C7),
                                        (-117, -79, 228, 15, 0xBAA9C7)] {
    rgb(tone).setFill()
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height),
      xRadius: CGFloat(height) / 2, yRadius: CGFloat(height) / 2).fill()
  }
  cg.restoreGState()
  NSGraphicsContext.restoreGraphicsState()
  return bitmap.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
    try render(points * scale).write(to: output.appendingPathComponent(name))
  }
}
