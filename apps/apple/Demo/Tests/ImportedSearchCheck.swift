import Foundation

@main struct ImportedSearchCheck {
  static func main() async throws {
    let fm = FileManager.default
    let base = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    let vault = base.appendingPathComponent("Practice")
    let package = base.appendingPathComponent("Week 4.textbundle")
    let fixtures = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("core/aether-core/tests/fixtures")
    try fm.createDirectory(at: vault, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: base) }
    try fm.createDirectory(at: package.appendingPathComponent("assets"), withIntermediateDirectories: true)
    let expected = Data("# Test\r\n\r\nTorque calculation\r\n![diagram](assets/diagram.png)\r\n".utf8)
    let image = fixtures.appendingPathComponent("diagram.png")
    let png = try Data(contentsOf: image)
    try expected.write(to: package.appendingPathComponent("text.markdown"))
    try png.write(to: package.appendingPathComponent("assets/diagram.png"))
    func drop(_ url: URL, ocr: String? = nil) throws -> String {
      let result = try importDrop(vault: vault.path, folder: "Class", source: url.path,
                                  lecture: nil, renderedHtml: nil, recognizedText: ocr)
      precondition(result.notes.count == 1 && result.indexWarning == nil)
      return result.notes[0]
    }
    // Deterministic Vision output at the OS boundary for headless CI.
    let document = try drop(package)
    let scan = try drop(image, ocr: "Torque reading on the dial")
    let slide = try drop(fixtures.appendingPathComponent("lecture.pdf"))
    let page = vault.appendingPathComponent(document)
    try fm.removeItem(at: package)
    let bytes = try Data(contentsOf: page)
    let offline = try Data(contentsOf: page.deletingLastPathComponent().appendingPathComponent("assets/diagram.png"))
    precondition(bytes == expected && offline == png)
    let worker = VaultSearchWorker()
    _ = try await worker.refresh(vault, rebuild: true)
    let hits = try await worker.search(vault, query: "Torque")
    precondition(Set(hits.map(\.relativePath)) == [document, scan, slide])
    for hit in hits {
      precondition(hit.excerpt.localizedCaseInsensitiveContains("torque") && !hit.highlights.isEmpty)
      let resolved = try await worker.resolve(vault, path: hit.relativePath, query: "Torque")
      precondition(resolved != nil)
    }
    print("Offline TextBundle with image, PDF and OCR text indexed. Search resolved all three sources.")
  }
}
