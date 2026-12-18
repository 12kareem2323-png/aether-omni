// Compile against the same optimised module as FrameProbe. All notes are synthetic.
@testable import AetherBenchSubject
import AppKit

@main @MainActor struct NotebookWorkloads {
  static func main() async throws {
    _ = NSApplication.shared
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory)
      .appendingPathComponent("AetherStudy-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    guard useDeviceSearchCache(directory: root.appendingPathComponent("Search").path) else {
      fatalError("Isolated search cache unavailable")
    }
    let folder = root.appendingPathComponent("Physics", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    let count = 10_000
    let page = "# Trolley experiment\n\n" + String(repeating: "A trolley moves at constant speed across the horizontal surface.\n", count: count)
    let url = try NoteFiles.create(folder, in: folder, name: "Intro", text: page)
    let notes = (0..<count).map { n in
      NoteFile(url: folder.appendingPathComponent("Experiment \(n).md"), title: "Experiment \(n)",
               summary: "Record the velocity of the trolley \(n % 2 == 0 ? "and the mass" : "and direction").",
               modified: Date(timeIntervalSince1970: 0), wikiLinks: [])
    }
    let topics = WritingTopicIndex(notes)
    let session = NotesSession(modelResources: nil)
    session.openVault(folder, remember: false)
    while session.isIndexing { try await Task.sleep(for: .milliseconds(25)) }
    session.openNote(url)
    guard session.text.utf8.elementsEqual(page.utf8) else { fatalError("Test file did not reopen") }
    var sink = 0
    func measure(_ name: String, repeats: Int = 30, _ body: (Int) -> Int) {
      var samples = [Double]()
      for i in 0...repeats {
        let t = ProcessInfo.processInfo.systemUptime
        sink &+= body(i)
        if i > 0 { samples.append((ProcessInfo.processInfo.systemUptime - t) * 1000) }
      }
      samples.sort()
      print(String(format: "%@ n=%d median_ms=%.3f p95_ms=%.3f", name, repeats,
                   samples[repeats / 2], samples[Int(ceil(0.95 * Double(repeats))) - 1]))
    }
    measure("topics-10000", repeats: 12) { i in
      let hits = topics.related("experiment velocity trolley mass", excluding: notes[i].url, limit: 8)
      precondition(hits.count == 8 && !hits.contains(notes[i].url))
      return hits[0].path.utf8.count
    }
    measure("links-10000", repeats: 6) { i in
      let index = WikiLinkIndex(vault: folder, notes: notes)
      let hit = index.resolve("Experiment \(i)", from: url)
      precondition(hit == notes[i].url)
      return hit!.path.utf8.count
    }
    // Match the path used by the editor when accepting a completion. Current
    // sessions have the index ready after catalogue loading. Older sessions
    // rebuilt it for each accepted link. Both must produce identical Markdown.
    #if !LEGACY_PROBE
    let ready = WikiLinkIndex(vault: folder, notes: notes)
    #endif
    measure("accept-link-10000", repeats: 12) { i in
      #if LEGACY_PROBE
      let ready = WikiLinkIndex(vault: folder, notes: notes)
      #endif
      let markup = WikiCompletion.link(to: notes[i], from: url, in: ready)
      precondition(markup == "[[Experiment \(i)]]")
      return markup.utf8.count
    }
    let manager = UndoManager()
    func edit(_ index: Int, _ i: Int) -> Int {
      let old = session.pageSnapshot.rows[index]
      let new = (index == 0 ? "# Lesson " : "Lab ") + String(i) + " 🛒"
      precondition(session.changeParagraph(in: url, at: old.id, original: old.source, with: new, undo: manager, action: "Typing"))
      let updated = session.pageSnapshot
      precondition(updated.rows[index].source == new && updated.rows.count == count + 3)
      return updated.rows.last!.id
    }
    measure("title-10000") { edit(0, $0) }
    measure("middle-10000") { edit(count / 2, $0) }
    measure("toggle-10000", repeats: 14) { i in
      let row = session.pageSnapshot.rows[count / 2]
      session.replace(row, with: (i % 2 == 0 ? "- [ ] Cart" : "- [x] Cart"))
      let current = session.pageSnapshot
      precondition(current.rows[count / 2].source.hasSuffix("Cart"))
      return current.rows.last!.id
    }
    precondition(session.save())
    let disk = try Data(contentsOf: url)
    precondition(disk == Data(session.text.utf8))
    print("checks_passed checksum=\(sink)")
  }
}
