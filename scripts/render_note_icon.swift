// swift scripts/render_note_icon.swift <output.iconset>
// Each representation is drawn at its actual pixel size for a crisp Dock and Finder icon.
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let mobile = CommandLine.arguments.dropFirst(2).contains("--mobile")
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
  let p: (CGFloat, CGFloat) -> NSPoint = NSPoint.init(x:y:)
  let tile = NSRect(x: 84, y: 84, width: 856, height: 856)
  // The phone, tablet and watch apply their own mask. Supply opaque artwork.
  let plate = mobile ? NSBezierPath(rect: NSRect(x: 0, y: 0, width: 1024, height: 1024))
                     : NSBezierPath(roundedRect: tile, xRadius: 198, yRadius: 198)
  let small = pixels <= 32
  func stroke(_ path: NSBezierPath, _ tone: Int, _ width: CGFloat, _ opacity: CGFloat) {
    path.lineWidth = width
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    rgb(tone).withAlphaComponent(opacity).setStroke()
    path.stroke()
  }
  func paint(_ shape: NSBezierPath, _ colors: [Int], _ angle: CGFloat, shadow: CGFloat = 0) {
    cg.saveGState()
    if shadow > 0 {
      cg.setShadow(offset: CGSize(width: 0, height: -5 * CGFloat(pixels) / 1024),
                   blur: shadow * CGFloat(pixels) / 1024, color: rgb(0x06082F).withAlphaComponent(0.48).cgColor)
      rgb(colors[0]).setFill()
      shape.fill()
    }
    cg.restoreGState()
    NSGradient(colors: colors.map(rgb))!.draw(in: shape, angle: angle)
  }
  func light(_ x: CGFloat, _ y: CGFloat, _ color: Int, _ alpha: CGFloat, _ spread: CGFloat) {
    NSGradient(starting: rgb(color).withAlphaComponent(alpha), ending: rgb(color).withAlphaComponent(0))!
      .draw(fromCenter: p(x, y), radius: 0, toCenter: p(x, y), radius: spread, options: [])
  }

  // A midnight-blue glass tile with a soft horizon of refracted light.
  paint(plate, [0x354DC0,0x15164D,0x0B1138], -78, shadow: 22)
  cg.saveGState()
  plate.addClip()
  light(825, 912, 0x9760FF, 0.95, 730)
  light(55, 145, 0x07BBD6, 0.87, 652)
  light(354, 1022, 0x40D6FF, 0.54, 480)
  light(915, 201, 0x753AFF, 0.45, 384)
  light(636, 56, 0x0D073A, 0.65, 300)
  if !small {
    let horizon = NSBezierPath()
    horizon.move(to: p(mobile ? -15 : 60,95))
    horizon.curve(to: p(mobile ? 1040 : 969,674), controlPoint1: p(239,450), controlPoint2: p(797,230))
    horizon.line(to:p(mobile ? 1040 : 975,mobile ? -10 : 20))
    horizon.line(to:p(mobile ? -15 : 60,mobile ? -10 : 20))
    horizon.close()
    NSGradient(starting: NSColor.white.withAlphaComponent(0.155), ending: NSColor.white.withAlphaComponent(0.006))!.draw(in:horizon, angle:-72)
    stroke(horizon, 0x80D7FF, 3.5, 0.16)
    light(626, 917, 0xECEBFF, 0.27, 110)
    if !mobile {
      stroke(plate, 0x232458, 32, 0.15)
      stroke(plate, 0xA8E3FF, 17, 0.19)
      stroke(plate, 0xC4D5FF, 5, 0.75)
    }
  }
  cg.restoreGState()

  // Fold one brush stroke over itself. The broad inner edge stays open
  // at Finder sizes, and the pen stroke carries on past the letter.
  let back = NSBezierPath()
  back.move(to: p(457,729))
  back.curve(to: p(621,728), controlPoint1:p(486,827), controlPoint2:p(585,827))
  back.line(to: p(794,294))
  back.curve(to: p(815,251), controlPoint1:p(800,277), controlPoint2:p(808,261))
  back.curve(to: p(797,228), controlPoint1:p(826,234), controlPoint2:p(811,226))
  back.line(to: p(727,232))
  back.curve(to: p(651,293), controlPoint1:p(692,235), controlPoint2:p(665,252))
  back.line(to: p(511,677))
  back.close()
  paint(back, [0x3936AC,0x8B84FA,0xD3C1FF,0xF3E7FF], -69, shadow: 24)

  let up = NSBezierPath()
  up.move(to:p(220,277))
  up.curve(to:p(268,352), controlPoint1:p(234,285), controlPoint2:p(252,318))
  up.line(to:p(444,733))
  up.curve(to:p(622,724), controlPoint1:p(489,832), controlPoint2:p(584,832))
  up.curve(to:p(553,663), controlPoint1:p(600,758), controlPoint2:p(576,727))
  up.line(to:p(406,312))
  up.curve(to:p(244,244), controlPoint1:p(377,242), controlPoint2:p(327,203))
  up.curve(to:p(220,277), controlPoint1:p(222,250), controlPoint2:p(210,267))
  up.close()
  paint(up, [0x1FAECB,0x62DFFF,0xE5FAFF,0xFFFFFF], 70, shadow: 24)
  if !small {
    let highlight = NSBezierPath()
    highlight.move(to:p(290,385))
    highlight.line(to:p(449,735))
    highlight.curve(to:p(580,777), controlPoint1:p(476,794), controlPoint2:p(526,813))
    stroke(highlight, 0xF5FFFF, 5, 0.76)
    let seam = NSBezierPath()
    seam.move(to:p(621,719))
    seam.line(to:p(784,306))
    stroke(seam, 0xFAF8FF, 4, 0.53)
  }
  // The crossbar is a loose calligraphic sweep that also reads as a page.
  let swash = NSBezierPath()
  swash.move(to:p(226,251))
  swash.curve(to:p(371,425), controlPoint1:p(176,298), controlPoint2:p(217,387))
  swash.curve(to:p(752,497), controlPoint1:p(489,455), controlPoint2:p(641,412))
  swash.curve(to:p(768,483), controlPoint1:p(768,510), controlPoint2:p(775,502))
  swash.curve(to:p(393,342), controlPoint1:p(697,340), controlPoint2:p(504,385))
  swash.curve(to:p(242,243), controlPoint1:p(308,310), controlPoint2:p(217,275))
  swash.close()
  paint(swash, [0x25CCF9,0x55FADE,0xCAFFEA], 15, shadow: 15)
  if !small {
    let lightEdge = NSBezierPath()
    lightEdge.move(to:p(257,369))
    lightEdge.curve(to:p(719,468), controlPoint1:p(383,475), controlPoint2:p(612,402))
    stroke(lightEdge,0xE4FFF7,5,0.55)
  }
  let star = NSBezierPath()
  star.move(to:p(771,769))
  for (a,b,c) in [(p(859,677),p(783,706),p(799,690)),
                  (p(771,585),p(799,664),p(783,647)),
                  (p(683,677),p(759,647),p(743,664)),
                  (p(771,769),p(743,690),p(759,706))] {
    star.curve(to:a, controlPoint1:b, controlPoint2:c)
  }
  star.close()
  cg.saveGState()
  light(771,677,0x77FFEE,0.37,129)
  cg.restoreGState()
  paint(star,[0xFFFFFF,0x91FFDE],-78)
  NSGraphicsContext.restoreGraphicsState()
  if mobile {
    let flat = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    flat.draw(bitmap.cgImage!, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
    let result = NSMutableData()
    let target = CGImageDestinationCreateWithData(result, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(target, flat.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(target))
    return result as Data
  }
  return bitmap.representation(using: .png, properties: [:])!
}

if mobile {
  try render(1024).write(to: output.appendingPathComponent("Aether.png"))
  exit(0)
}
for points in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
    try render(points * scale).write(to: output.appendingPathComponent(name))
  }
}
