import AppKit

@main struct HomeActionsCheck {
  @MainActor static func main() async throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let folder = root.appendingPathComponent("Week 2", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let a = root.appendingPathComponent("My list.md")
    let b = folder.appendingPathComponent("My list.md")
    let source = "---\r\ntitle: Force # keep\r\n---\r\n# Force"
    try Data(source.utf8).write(to: a)
    try Data("# Example\n".utf8).write(to: b)
    let manager = UndoManager()
    manager.groupsByEvent = false
    let tasks = "AetherNotes.recents." + root.path
    defer {
      try? HomeNote.save(nil, in: root)
      try? FileManager.default.removeItem(at: root)
      UserDefaults.standard.removeObject(forKey: tasks)
    }
    let a1 = NotesSession(modelResources: nil)
    a1.openVault(root, remember: false)
    for _ in 0..<250 where a1.isIndexing { try await Task.sleep(for: .milliseconds(10)) }
    precondition(a1.indexedNote(a) != nil && a1.indexedNote(b) != nil)
    a1.openNote(a); a1.openNote(b); a1.openNote(a)
    precondition(a1.recentNotes.map(\.url) == [a,b])
    a1.setHome(b)
    precondition(HomeNote.load(in: folder) == nil)
    let a2 = NotesSession(modelResources: nil)
    a2.openVault(root, remember: false)
    for _ in 0..<250 where a2.isIndexing { try await Task.sleep(for: .milliseconds(10)) }
    precondition(a2.note == b && a2.homeNote == b)
    precondition(a2.recentNotes.map(\.url) == [b,a])
    a2.forgetRecent(a)
    precondition(a2.recentNotes.map(\.url) == [b] && FileManager.default.fileExists(atPath: a.path))
    precondition(QuickEntry.todo.render("  ") == nil && QuickEntry.idea.render("a\nb") == nil)
    for entry in ["Measure acceleration", "Record the force"] {
      let input = QuickEntry.todo.render(entry)!
      precondition(a2.quickAdd(input, to: a, undo: manager))
    }
    let expected = source + "\r\n- [ ] Measure acceleration\r\n- [ ] Record the force\r\n"
    let written = try Data(contentsOf: a)
    precondition(written == Data(expected.utf8) && a2.note == a)
    precondition(a2.pageEdits.replay(redo: false) && a2.text == source + "\r\n- [ ] Measure acceleration\r\n")
    precondition(a2.save())
    let existing = try Data(contentsOf: b)
    precondition(existing == Data("# Example\n".utf8))
    let missing = root.appendingPathComponent("Missing.md")
    precondition(!a2.quickAdd("- [ ] Not here", to: missing, undo: manager))
    try FileManager.default.removeItem(at: b)
    precondition(HomeNote.load(in: root) == nil)
    try FileManager.default.createSymbolicLink(at: b, withDestinationURL: a)
    precondition(HomeNote.load(in: root) == nil)
    print("Quick Add twice with undo and CRLF, unique Recent Files, startup Home Note, duplicate names, deleted and symlink destinations passed.")
  }
}
