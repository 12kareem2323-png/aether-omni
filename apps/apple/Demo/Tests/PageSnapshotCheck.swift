import AppKit

@main struct PageSnapshotCheck {
  private static func equal(_ current: PageSnapshot, _ source: String) {
    let fresh = MarkdownBlock.parse(source)
    precondition(fresh.count == current.rows.count)
    for (i, pair) in zip(fresh, current.rows).enumerated() {
      let (a, b) = pair
      precondition(current.index(at: a.id) == i)
      if a.length > 1 { precondition(current.index(at: a.id + 1) == nil) }
      precondition(a.range == b.range && a.isCode == b.isCode && a.separator == b.separator &&
                   a.source.utf8.elementsEqual(b.source.utf8))
    }
    let headings = fresh.filter { !$0.isCode && $0.source.firstMatch(of: /^#{1,6}\s+\S/) != nil }
    precondition(current.headings.map(\.id) == headings.map(\.id))
    precondition(current.headings.map(\.source) == headings.map(\.source))
    precondition(current.queries == VaultQuery.fences(in: fresh))
    let blank = fresh.allSatisfy { $0.source.trimmingCharacters(in: .whitespaces).isEmpty }
    precondition(current.firstEmpty == (blank ? fresh.first?.id : nil))
  }

  @MainActor static func main() throws {
    let fence = String(repeating: "\u{60}", count: 3)
    let sources = [
      "", "\n", " \n \r\n", "One\rTwo\nThree\r\nFour\n",
      "\u{feff}---\r\ntitle: Science\r\n---\r\n# Class\r\nλ = v/f\r\n## Lab\r\n",
      "---\ntitle: not closed\nText\n", "\u{feff}# Title\n👩🏽‍🔬\n- [x] 12 N\n[[A]]\n",
      "# Intro\nA\nB\n\(fence)dataview\nLIST\n\(fence)\n### End\nMore text\n",
      "~~~swift\n# Literal\n~~~\nNext line\n", "First\n\n\u{2028}\u{2029}AA\n",
      "a\rb\nc", "---\ntitle: Test\n...", "\u{feff} ---\nA\n...\n",
      "# Name\n## Before\n# Change\n## After\n\(fence)dataview\nLIST\n\(fence)\n"
    ]
    var exercised = 0
    for source in sources {
      let snapshot = PageSnapshot(source)
      equal(snapshot, source)
      for row in snapshot.rows {
        for replacement in ["", "·", "é", "e\u{301}", "🧑‍💻 A", "## Test", " ", "\t", "- [x] Task", "[[Test]]",
                            "  ... ", "---", "~~~", "\(fence)swift", "new\r\nline",
                            "\u{feff}Name", " ---\u{feff}", "\nstart", "end\r", "e\n\n## 📖",
                            "## 1\r\n \r\n# 2\n\n", "a\n---\nb", "B\n\(fence)dataview\nLIST",
                            "A\n\u{feff}X", String(repeating: "\n", count: 28)] {
          let expected = (source as NSString).replacingCharacters(in: row.range, with: replacement)
          if let next = snapshot.replacing(at: row.id, original: row.source, with: replacement) {
            equal(next, expected)
            exercised += 1
          }
        }
      }
    }
    precondition(exercised >= 300)
    let title = PageSnapshot("# Title\n\nBody\n# Final")
    let renamed = title.replacing(at: 0, original: "# Title", with: "# First\n\n## Second")!
    equal(renamed, "# First\n\n## Second\n\nBody\n# Final")
    let oldRows = PageSnapshot("# Sample\r\nForce\r\n- [ ] Graph\r\nNext").rows
    let typed = PageSnapshot("# Sample\r\nForce 🛒\r\n- [ ] Graph\r\nNext")
    let box = CGRect(x: 12, y: 80, width: 200, height: 20)
    let frames = [typed.rows[2].id: box, Int.max: CGRect.zero]
    precondition(typed.framesBeforeEdit(frames, priorOffsets: oldRows.map(\.id)) == [oldRows[2].id: box])
    precondition(typed.framesBeforeEdit(frames, priorOffsets: [0]).isEmpty)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let session = NotesSession(modelResources: nil)
    session.openVault(directory, remember: false)
    session.newNote()
    let page = session.note!
    let manager = UndoManager()
    manager.groupsByEvent = false
    session.changeText(sources[4])
    let row = session.pageSnapshot.rows[1]
    let edited = "## Acceleration 🪐"
    precondition(session.changeParagraph(in: page, at: row.id, original: row.source, with: edited, undo: manager, action: "Edit"))
    let expected = (sources[4] as NSString).replacingCharacters(in: row.range, with: edited)
    precondition(session.text.utf8.elementsEqual(expected.utf8))
    equal(session.pageSnapshot, expected)
    precondition(!session.changeParagraph(in: page, at: row.id, original: row.source, with: "Stale", undo: manager, action: "Edit"))
    precondition(!session.changeParagraph(in: page, at: row.id, original: "##", with: "", undo: manager, action: "Edit"))
    precondition(session.undoStructure(redo: false))
    equal(session.pageSnapshot, sources[4])
    precondition(session.undoStructure(redo: true))
    equal(session.pageSnapshot, expected)
    precondition(session.save())
    let saved = try Data(contentsOf: page)
    precondition(saved == Data(expected.utf8))
    session.newNote()
    precondition(!session.changeParagraph(in: page, at: 0, original: "", with: "Stale", undo: manager, action: "Edit"))
    equal(session.pageSnapshot, session.text)

    let sample = String(repeating: "Each observation has ten words so we can measure speed.\n", count: 10_000)
    let start = ProcessInfo.processInfo.systemUptime
    let full = PageSnapshot(sample)
    let initial = ProcessInfo.processInfo.systemUptime - start
    var times = [Double]()
    for i in 0..<50 {
      let t = ProcessInfo.processInfo.systemUptime
      let row = full.rows[i * 198]
      let update = full.replacing(at: row.id, original: row.source, with: row.source + " 👋")!
      times.append((ProcessInfo.processInfo.systemUptime - t) * 1000)
      precondition(update.rows.last!.id == sample.utf16.count + 3)
    }
    print("PASS \(exercised) incremental edits matched fresh parses, undo, redo, stale rows, saved bytes and note changes.")
    print(String(format: "100,000 words • snapshot construction %.2f ms, one-row update median %.3f ms, p95 %.3f ms (50 edits)",
                 initial * 1000, times.sorted()[25], times.sorted()[47]))
  }
}
