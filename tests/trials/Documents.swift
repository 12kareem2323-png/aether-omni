import Foundation

/// Invoke in a separate process per option. Filenames refer to synthetic
/// fixtures or public research only. No notebook contents enter the report.
@main struct DocumentTrial {
  struct Probe: Codable {
    let page: Int
    let term: String
  }
  struct Result: Codable {
    let page: Int
    let found, exact, rightPage, fromOCR: Bool
    var located: Bool
  }
  struct Report: Codable {
    var results: [Result]
    let textBytes: Int
    let importSeconds: TimeInterval
    let rejectsStale: Bool?
  }

  static func main() async throws {
    let args = CommandLine.arguments
    let input = URL(fileURLWithPath: args[1])
    let mode = args[2]
    if mode == "image" {
      print(ImageText.recognize(input) ?? "")
      return
    }
    let fm = FileManager.default
    let vault = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: vault, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: vault) }
    let probes = try JSONDecoder().decode([Probe].self, from: Data(contentsOf: URL(fileURLWithPath: args[3])))
    let before = Date()
    let scan = mode == "vision" ? ImageText.recognize(input) : nil
    let imported = try importDrop(vault: vault.path, folder: "References", source: input.path,
                                  lecture: nil, renderedHtml: nil, recognizedText: scan)
    let seconds = Date().timeIntervalSince(before)
    guard let path = imported.notes.first, imported.indexWarning == nil else { throw PocketTrialError.index }
    let file = vault.appendingPathComponent(path)
    let text = try String(contentsOf: file, encoding: .utf8)
    let worker = VaultSearchWorker()
    _ = try await worker.refresh(vault, rebuild: false)
    var results = [Result]()
    var witness: StudySource?
    let stamp = CatalogFileStamp(file)!
    for p in probes {
      let hits = try await worker.search(vault, query: p.term)
      let hit = hits.first { $0.relativePath == path }
      // Use the real app's FTS match, never a test-only global substring
      // (e.g. "ensemble" can also occur inside "ensembles").
      guard let hit, let resolved = try await worker.resolve(vault, path: path, query: p.term),
            resolved.hit.paragraphUtf16Offset == hit.paragraphUtf16Offset,
            resolved.hit.excerpt == hit.excerpt, resolved.text.utf8.elementsEqual(text.utf8),
            let offset = Int(exactly: hit.paragraphUtf16Offset) else {
        results.append(.init(page: p.page, found: hit != nil, exact: false, rightPage: false, fromOCR: false, located: false))
        continue
      }
      var source = StudySource(page: file, stamp: stamp, title: hit.title, path: path, excerpt: hit.excerpt,
        offset: offset, lesson: nil, semantic: false, lookup: p.term)
      source.evidence = try StudyEvidence.note(source, text: resolved.text, in: vault)
      var exact = false
      if let e = source.evidence {
        let copied = try source.citation(in: vault)
        exact = text.range(of: e.text, options: .literal) != nil && copied.hasPrefix(e.text + "\n\n— ") &&
          e.text.range(of: p.term, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        witness = source
      }
      let locator = source.evidence?.locator ?? ""
      results.append(.init(page: p.page, found: true, exact: exact,
        rightPage: locator.contains("p. \(p.page) · "), fromOCR: locator.hasPrefix("OCR"),
        located: source.evidence != nil))
    }
    var refused: Bool?
    if let witness, let original = witness.evidence?.pdf {
      var changed = try Data(contentsOf: original)
      changed[0] ^= 1
      try changed.write(to: original, options: .atomic)
      refused = (try? witness.citation(in: vault)) == nil
      precondition(refused == true)
    }
    let report = Report(results: results, textBytes: text.utf8.count, importSeconds: seconds,
                        rejectsStale: refused)
    print(String(decoding: try JSONEncoder().encode(report), as: UTF8.self))
  }
}
private enum PocketTrialError: Error { case index }
