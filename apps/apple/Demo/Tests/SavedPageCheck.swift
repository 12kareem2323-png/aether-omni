import AppKit

@main struct SavedPageCheck {
  @MainActor static func main() async throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = try NoteFiles.create(root, in: root, name: "One", text: "# First\n- [x] Done")
    let other = try NoteFiles.create(root, in: root, name: "Two", text: "# Other\n- [ ] Revise")
    let session = NotesSession(modelResources: nil)
    session.openVault(root, remember: false)
    for _ in 0..<150 where session.isIndexing { try await Task.sleep(for: .milliseconds(20)) }
    precondition(!session.isIndexing && session.taskCounts.done == 1 && session.taskCounts.total == 2)
    precondition(LibraryBrowser.Filter.complete.includes(session.indexedNote(file)!, pins: []))
    precondition(LibraryBrowser.Filter.remaining.includes(session.indexedNote(other)!, pins: []))
    let alias = FileManager.default.temporaryDirectory
      .appendingPathComponent(root.lastPathComponent).appendingPathComponent("One.md")
    session.openNote(alias)
    precondition(session.note == file && session.indexedNote(session.note!)?.title == "First")
    // Start a vault scan, then edit and select a different page in the same turn.
    session.reload(selecting: file, refreshSearch: false)
    session.changeText("# Updated\n- [ ] Check\n- [ ] Ask\n- [x] Review\n")
    precondition(session.save())
    precondition(session.taskCounts.total == 4 && session.taskCounts.done == 1)
    session.openNote(other)
    for _ in 0..<200 where session.isIndexing { try await Task.sleep(for: .milliseconds(20)) }
    precondition(!session.isIndexing && session.note == other)
    precondition(session.indexedNote(file)?.title == "Updated")
    precondition(session.taskCounts.total == 4 && session.taskCounts.done == 1)
    precondition(session.folderCounts[root.path] == 2)
    let long = String(repeating: "The pressure reading and the temperature are in the table.\n", count: 4_000)
    session.changeText("# Large obsolete page\n" + long + "- [x] Old\n")
    precondition(session.save())
    session.changeText("# Most recent\n" + long + "- [x] Measure\n- [x] Save\n")
    precondition(session.save())
    session.openNote(file)
    for _ in 0..<300 {
      if session.indexedNote(other)?.title == "Most recent" { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    precondition(session.note == file && session.title == "Updated")
    precondition(session.indexedNote(other)?.title == "Most recent")
    precondition(session.taskCounts.total == 5 && session.taskCounts.done == 3)
    precondition(!LibraryBrowser.Filter.remaining.includes(session.indexedNote(other)!, pins: []))
    precondition(LibraryBrowser.Filter.complete.includes(session.indexedNote(other)!, pins: []))
    session.openNote(other)
    precondition(session.text.contains("Most recent") && !session.text.contains("obsolete"))
    session.changeText("# Short again")
    precondition(session.save() && session.title == "Short again")
    precondition(session.taskCounts.total == 3 && session.taskCounts.done == 1)
    precondition(!LibraryBrowser.Filter.complete.includes(session.indexedNote(other)!, pins: []))
    // Several short lessons can cross the preview worker threshold between
    // keystrokes. Reopening the page must not revive an older preview.
    let lesson = String(repeating: "Slope of velocity against time gives acceleration.\n", count: 375)
    let latest = "# Medium lesson\n" + lesson + "- [x] Label both axes\n"
    session.changeText("# First draft\n" + lesson + "- [ ] TODO\n")
    precondition(session.save())
    session.changeText(latest)
    precondition(session.save())
    session.openNote(file)
    for _ in 0..<250 where session.indexedNote(other)?.title != "Medium lesson" {
      try await Task.sleep(for: .milliseconds(20))
    }
    precondition(session.note == file && session.indexedNote(other)?.title == "Medium lesson")
    precondition(session.taskCounts.total == 4 && session.taskCounts.done == 2)
    session.openNote(other)
    precondition(session.text.utf8.elementsEqual(latest.utf8))
    // Both pages have outstanding work. Changing the first back to a short
    // page must cancel only that page's job, and none of the obsolete drafts
    // should return after a newer version was published.
    for i in 0..<8 {
      session.changeText("# Superseded \(i)\n" + lesson + "- [ ] Not the latest\n")
      precondition(session.save())
    }
    session.changeText("# Final B\n" + lesson + "- [x] Recheck\n")
    precondition(session.save())
    session.openNote(file)
    session.changeText("# Old A\n" + lesson + "- [ ] Older task")
    precondition(session.save())
    session.changeText("# Final A\n- [x] Final task")
    precondition(session.save())
    precondition(session.indexedNote(file)?.title == "Final A")
    for _ in 0..<250 where session.indexedNote(other)?.title != "Final B" {
      try await Task.sleep(for: .milliseconds(20))
    }
    precondition(session.indexedNote(other)?.title == "Final B")
    precondition(session.indexedNote(file)?.title == "Final A")
    precondition(session.taskCounts.total == 2 && session.taskCounts.done == 2)
    print("PASS canonical paths, saves during refresh, page switches, superseded scans and task counts.")
  }
}
