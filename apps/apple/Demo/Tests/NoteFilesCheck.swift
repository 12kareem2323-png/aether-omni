import Foundation

@main struct NoteDiskCheck {
  static func main() throws {
    let root = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("aether-disk-check-" + UUID().uuidString)
      .resolvingSymlinksInPath()
    let physics = root.appendingPathComponent("Physics")
    try FileManager.default.createDirectory(at: physics, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let raw =
      "\u{feff}---\r\n# metadata comment\r\ntitle: Preserved\r\n---\r\n# Torque\r\nTen newtons."
    let first = try NoteFiles.create(root, in: physics, name: "Untitled", text: raw)
    let second = try NoteFiles.create(root, in: physics, name: "Untitled", text: "# Second")
    precondition(
      first.lastPathComponent == "Untitled.md" && second.lastPathComponent == "Untitled 2.md")
    let (source, bytes) = try NoteFiles.read(first, in: root)
    precondition(source == raw && bytes == Data(raw.utf8))
    precondition(NoteFiles.body(raw).hasPrefix("# Torque"))
    precondition(NoteFiles.body("---\n---\n# Empty header") == "# Empty header")
    let catalog = try NoteFiles.catalog(root)
    precondition(catalog.notes.count == 2 && catalog.folders.count == 1)
    precondition(catalog.notes.contains { $0.title == "Torque" })
    let cached = Dictionary(uniqueKeysWithValues: catalog.notes.map { ($0.url, $0) })
    let warm = try NoteFiles.catalog(root, previous: cached)
    precondition(warm.notes.allSatisfy { $0.catalogStamp != nil && $0.catalogStamp == cached[$0.url]?.catalogStamp })
    let revised = source + "\nWorked example."
    let saved = try NoteFiles.save(first, in: root, text: revised, expected: bytes)
    precondition(saved == Data(revised.utf8))
    let externalEdit = Data("# Renamed externally".utf8)
    try externalEdit.write(to: first, options: .atomic)
    do {
      _ = try NoteFiles.save(first, in: root, text: revised + " another draft", expected: bytes)
      fatalError("External change was overwritten")
    } catch NoteFileError.changed {}
    let refreshed = try NoteFiles.catalog(root, previous: cached)
    precondition(refreshed.notes.first { NoteFiles.canonical($0.url) == NoteFiles.canonical(first) }?.title == "Renamed externally")
    let retained = try Data(contentsOf: first)
    precondition(retained == externalEdit)
    let copy = try NoteFiles.create(root, in: physics, name: "Recovered note", text: revised)
    let copyBytes = try Data(contentsOf: copy)
    precondition(copyBytes == saved)
    print(
      "Note disk checks passed: create, name collisions, UTF-8 and YAML, edit, external conflict, and recovery"
    )
  }
}
