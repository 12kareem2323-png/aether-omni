import AppKit

@main struct NoteTabsCheck {
  @MainActor static func main() async throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let urls = ["A", "B", "C"].map { root.appendingPathComponent($0 + ".md") }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
      try? FileManager.default.removeItem(at: root)
      UserDefaults.standard.removeObject(forKey: "AetherNotes.recents." + root.path)
    }
    let text = "# Trolley\n- [ ] Check 🛞 axle\n"
    for page in urls { try Data(text.utf8).write(to: page) }
    let app = NotesSession(modelResources: nil)
    app.openVault(root, remember: false)
    for page in urls { app.openNote(page) }
    precondition(app.note == urls[2] && app.openPages == urls)
    let block = app.pageSnapshot.rows[1]
    let caret = (block.source as NSString).range(of: "axle").location
    let spot = NoteTabStop(block, caret: caret)
    precondition(spot.locate(in: app.pageSnapshot)?.source == block.source)
    precondition(NoteTabStop(block, caret: caret - 2).locate(in: app.pageSnapshot) == nil)
    precondition(spot.locate(in: PageSnapshot(text.replacingOccurrences(of: "axle", with: "tube"))) == nil)
    precondition(spot.locate(in: PageSnapshot("Inserted\n" + text)) == nil)
    let frames = [0: CGRect(x: 0, y: -50, width: 25, height: 25),
                  10: CGRect(x: 0, y: 0, width: 25, height: 25),
                  44: CGRect(x: 0, y: 73, width: 25, height: 23),
                  75: CGRect(x: 0, y: 102, width: 25, height: 33)]
    precondition(NoteViewport.range(frames, height: 100) == 10...44)
    let viewport = NoteViewport()
    viewport.owner = urls[2]
    viewport.visible = 0...block.id
    viewport.writing = (block.id, caret)
    app.activeViewport = viewport
    app.cycleTab(1)
    precondition(app.tabStops[urls[2]]?.caret == caret)
    precondition(app.activeViewport == nil)
    precondition(app.note == urls[0])
    app.cycleTab(-1)
    precondition(app.note == urls[2] && app.resumeTab == urls[2])
    app.activeViewport = viewport
    app.changeText(text + "After")
    app.closePage(urls[2])
    precondition(app.tabStops[urls[2]]?.caret == caret)
    let saved = try String(contentsOf: urls[2], encoding: .utf8)
    precondition(saved == text + "After" && app.note == urls[1])
    app.reopenTab()
    precondition(app.note == urls[2] && app.closedPages.isEmpty && app.text == saved)
    app.closeOtherTabs()
    precondition(app.openPages == [urls[2]] && app.closedPages == [urls[1], urls[0]])
    try FileManager.default.removeItem(at: urls[0])
    app.reopenTab()
    precondition(app.note == urls[1] && app.closedPages.isEmpty)
    // A concurrent edit must keep the writer in place, including when using the keyboard.
    app.changeText(text + "Local")
    try Data((text + "External").utf8).write(to: urls[1], options: .atomic)
    app.cycleTab(1)
    precondition(app.note == urls[1] && app.text == text + "Local" && app.isDirty)
    app.closePage(urls[1])
    precondition(app.openPages.contains(urls[1]) && app.closedPages.isEmpty)
    let bytes = try Data(contentsOf: urls[1])
    precondition(bytes == Data((text + "External").utf8))
    print("Tab cycling, save, reopen, missing files, Unicode caret, visible blocks and external conflict protection passed.")
  }
}
