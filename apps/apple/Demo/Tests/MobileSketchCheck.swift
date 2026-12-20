import AppKit
import PencilKit
import VelinLinked

@main enum MobileSketchCheck {
  static func main() async throws {
    let fm = FileManager.default
    let root = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    let vault = root.appendingPathComponent("Vault")
    let assets = vault.appendingPathComponent("_assets")
    try fm.createDirectory(at: assets, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let name = "sketch-" + UUID().uuidString
    let png = assets.appendingPathComponent(name + ".png")
    let ink = assets.appendingPathComponent(name + ".drawing")
    let note = vault.appendingPathComponent("Statics.md")
    let link = "![Sketch](_assets/\(name).png)"
    let body = "# 📖\r\n" + link + "\r\nConclusion"
    try Data(body.utf8).write(to: note)
    let source = PageImageReference(link, note: note, vault: vault)!
    for path in ["../\(name).png", "_assets/sketch-aaa.png", "_assets/Diagram.png", "_assets/folder/\(name).png"] {
      let other = PageImageReference("![Sketch](\(path))", note: note, vault: vault)!
      precondition(!MobileSketch.recognizes(other))
    }
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let pixels = bitmap.representation(using: .png, properties: [:])!
    try pixels.write(to: png)
    precondition(MobileSketch(source) == nil)
    let reader = MobileInkReader.shared
    let outside = root.appendingPathComponent("Other.drawing")
    try Data("Outside".utf8).write(to: outside)
    try fm.createSymbolicLink(at: ink, withDestinationURL: outside)
    precondition(MobileSketch(source) == nil)
    try fm.removeItem(at: ink)
    try Data("Bad drawing".utf8).write(to: ink)
    let invalid = MobileSketch(source)!
    let refused = try? await reader.prepare(invalid)
    precondition(refused == nil)

    let stroke = PKStroke(ink: PKInk(.pen, color: .red),
      path: PKStrokePath(controlPoints: (0..<5).map { n in
        PKStrokePoint(location: .init(x: 20, y: 20 + n * 14), timeOffset: Double(n) / 60,
                      size: .init(width: 5, height: 5), opacity: 1, force: 0.5, azimuth: 0, altitude: .pi / 2)
      }, creationDate: .now))
    let bytes = PKDrawing(strokes: [stroke]).dataRepresentation()
    try bytes.write(to: ink, options: .atomic)
    let drawing = MobileSketch(source)!
    let prepared = try await reader.prepare(drawing)
    try pixels.write(to: png, options: .atomic)
    let stale = try? await reader.persist(prepared, for: drawing)
    precondition(stale == nil)
    let refreshed = MobileSketch(source)!
    let copy = try await reader.persist(try await reader.prepare(refreshed), for: refreshed)
    let valid = try VelinLinked.validatedBytes(at: copy.file)
    precondition(!valid.isEmpty)
    precondition(VelinBoardLink.resolve(copy.token, in: vault, beside: note) == copy.file)
    let offset = "# 📖\r\n".utf16.count
    let target = BlockDestination(belowImageAt: offset, original: link)
    let after = BlockPlacement(in: body, at: target, insert: copy.token, focus: .after)!
    precondition(after.source == "# 📖\r\n" + link + "\r\n\r\n" + copy.token + "\r\n\r\nConclusion")
    precondition(BlockPlacement(in: "# 📖\r\nOther", at: target, insert: copy.token, focus: .after) == nil)
    let start = BlockDestination(belowImageAt: 0, original: link)
    for suffix in ["", "\n", "\n\n", "\n\nMore notes", "\nMore notes"] {
      let placed = BlockPlacement(in: link + suffix, at: start, insert: copy.token, focus: .after)!
      precondition(placed.source.hasPrefix(link + "\n\n" + copy.token + "\n"))
      precondition(placed.source.hasSuffix(suffix))
      precondition(placed.caret == (link + "\n\n" + copy.token + "\n").utf16.count)
    }
    await reader.discard(copy, in: vault)
    precondition(!fm.fileExists(atPath: copy.file.path))
    let second = try await reader.persist(prepared, for: refreshed)
    try valid.write(to: second.file, options: .atomic)
    await reader.discard(second, in: vault)
    let originals = try (Data(contentsOf: ink), Data(contentsOf: png), Data(contentsOf: second.file))
    precondition(originals.0 == bytes && originals.1 == pixels && originals.2 == valid)
    print("Verified editable copies, mixed Unicode and CRLF, modified files, cancelled insertion and linked-path safety.")
  }
}
