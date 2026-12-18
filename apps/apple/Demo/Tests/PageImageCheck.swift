import AppKit
import ImageIO
import UniformTypeIdentifiers

@main struct PageImageCheck {
  static func write(_ url: URL, width: Int, height: Int) throws {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(red: 0.1, green: 0.1, blue: 0.75, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let bytes = NSMutableData()
    let output = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(output, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(output))
    try (bytes as Data).write(to: url, options: .atomic)
  }

  static func main() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let vault = root.appendingPathComponent("Notebook")
    let note = vault.appendingPathComponent("Lesson.md")
    let target = vault.appendingPathComponent("force diagram.png")
    try fm.createDirectory(at: vault, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    func ref(_ path: String) -> PageImageReference? {
      PageImageReference("![Force](<\(path)>)", note: note, vault: vault)
    }
    for bad in ["/tmp/picture.png", "https://example.org/test.png", "//example.org/test.png",
                "file:///private/figure.png", "pic%00.png", "board.engboard", "plan.md"] {
      precondition(ref(bad) == nil)
    }
    let actor = PageImages()
    let source = ref("force%20diagram.png")!
    precondition(source.label == "Force" && source.path == "force diagram.png")
    let outside = root.appendingPathComponent("outside.png")
    try write(outside, width: 80, height: 40)
    let escaped = await actor.load(ref("../outside.png")!)
    precondition(escaped == nil)
    try write(target, width: 3200, height: 1600)
    guard case let .raster(first) = await actor.load(source),
          case let .raster(second) = await actor.load(source) else { fatalError("PNG missing") }
    precondition(first === second && first.width == PageImages.maximumSide && first.height == 800)
    let cost = await actor.residentBytes
    precondition(cost == first.bytesPerRow * first.height)
    try write(target, width: 100, height: 60)
    guard case let .raster(new) = await actor.load(source) else { fatalError("replacement missing") }
    precondition(new.width == 100 && new.height == 60)
    let tiny = PageImages(budget: 10)
    _ = await tiny.load(source)
    let stored = await tiny.residentBytes
    precondition(stored == 0)
    try fm.removeItem(at: target)
    try fm.createSymbolicLink(at: target, withDestinationURL: outside)
    let symlink = await actor.load(source)
    precondition(symlink == nil)
    try fm.removeItem(at: target)
    try Data("broken image".utf8).write(to: target)
    let damaged = await actor.load(source)
    precondition(damaged == nil)
    let handle = try FileHandle(forWritingTo: target)
    try handle.truncate(atOffset: UInt64(PageImages.limit + 1))
    try handle.close()
    let oversized = await actor.load(source)
    precondition(oversized == nil)
    print("Page images passed. Local previews, downsampling, cache, replacement and invalid paths.")
  }
}
