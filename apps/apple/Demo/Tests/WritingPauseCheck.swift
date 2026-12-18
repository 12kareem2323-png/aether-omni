import AppKit

@main struct WritingPauseCheck {
  @MainActor static func wait(_ reason: String, for condition: () -> Bool) async throws {
    let limit = ContinuousClock.now.advanced(by: .seconds(18))
    while !condition() {
      precondition(ContinuousClock.now < limit, reason)
      try await Task.sleep(for: .milliseconds(35))
    }
  }

  @MainActor static func main() async throws {
    _ = NSApplication.shared
    let id = "AetherWriting." + UUID().uuidString
    let prefs = UserDefaults(suiteName: id)!
    let ledger = PendingNoteLinks(prefs)
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(id)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer {
      prefs.removePersistentDomain(forName: id)
      try? FileManager.default.removeItem(at: root)
    }
    let hub = try NoteFiles.create(root, in: root, name: "Thermal Expansion", text: "# Thermal Expansion\n\nMetal rods expand.")
    let targets = try (1...4).map { try NoteFiles.create(root, in: root, name: "Trial \($0)", text: "# Trial \($0)\r\n\r\n") }
    let app = NotesSession(modelResources: nil, pendingLinks: ledger)
    app.openVault(root, remember: false)
    try await wait("index", for: { !app.isIndexing })
    let manager = UndoManager()
    manager.groupsByEvent = false
    let line = "I observed Thermal Expansion when the metal rod was heated."
    let link = "[[Thermal Expansion]]"

    func start(_ index: Int, raw: Bool = false) async throws {
      let url = targets[index]
      app.openNote(url, edit: raw)
      let offset = app.text.utf16.count
      app.hasActiveParagraph = !raw
      app.editingLineOffset = raw ? nil : offset
      app.changeStructure(app.text + line, undo: manager, action: "Typing")
      precondition(app.save())
      let bytes = Data(app.text.utf8)
      let revision = app.textRevision
      try await wait("automatic match on trial \(index)", for: { !app.waitingConnectionTitles.isEmpty })
      let disk = try Data(contentsOf: url)
      precondition(app.waitingConnectionTitles == ["Thermal Expansion"])
      precondition(disk == bytes && app.textRevision == revision && app.note == url)
      precondition(manager.undoActionName == "Typing" && !app.text.contains(link))
    }

    try await start(0)
    // A fresh keystroke invalidates the old match without touching the caret.
    let added = line + " ΔL > 0."
    precondition(app.changeParagraph(in: targets[0], at: app.editingLineOffset!, original: line,
                                     with: added, undo: manager, action: "Typing"))
    precondition(app.waitingConnectionTitles.isEmpty && app.save())
    let body = app.text
    try await wait("revised match", for: { !app.waitingConnectionTitles.isEmpty })
    precondition(app.text == body)
    app.hasActiveParagraph = false
    try await wait("finish writing", for: { app.text.contains(link) })
    precondition(app.text == body + "\r\n\r\n> See also · " + link)
    precondition(app.undoStructure(redo: false) && app.text == body)
    precondition(app.undoStructure(redo: true) && app.text.hasPrefix(body))
    precondition(app.save() && app.waitingConnectionTitles.isEmpty)

    try await start(1)
    app.openNote(hub)
    let elsewhere = app.text
    try await wait("link previous page", for: { ledger.pending(in: root).isEmpty })
    let linked = try String(contentsOf: targets[1], encoding: .utf8)
    precondition(linked.components(separatedBy: link).count == 2)
    precondition(app.note == hub && app.text == elsewhere && app.waitingConnectionTitles.isEmpty)

    try await start(2, raw: true)
    let external = "A newer version saved by another editor.\r\n"
    try external.write(to: targets[2], atomically: true, encoding: .utf8)
    app.isEditing = false
    try await wait("stale write refused", for: { ledger.pending(in: root).isEmpty })
    let disk = try String(contentsOf: targets[2], encoding: .utf8)
    precondition(disk == external && app.waitingConnectionTitles.isEmpty)

    try await start(3)
    let changed = "A new title and a revised explanation."
    try changed.write(to: hub, atomically: true, encoding: .utf8)
    app.hasActiveParagraph = false
    try await wait("changed destination", for: { ledger.pending(in: root).isEmpty })
    precondition(!app.text.contains(link) && app.waitingConnectionTitles.isEmpty)
    print("Live writing, automatic matching, undo, CRLF, switching pages and external edits passed.")

    let editor = BlockTextView(usingTextLayoutManager: true)
    editor.string = "My diagram 🛒"
    let range = NSRange(location: editor.string.utf16.count, length: 0)
    editor.setSelectedRange(range)
    var finishCount = 0
    editor.command = { command, selection in
      if case .finishWriting = command {
        precondition(selection == range)
        finishCount += 1
        return true
      }
      return false
    }
    for key: UInt16 in [36, 76] {
      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                  timestamp: 0, windowNumber: 0, context: nil, characters: "\r",
                                  charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: key)!
      editor.keyDown(with: event)
    }
    precondition(finishCount == 2 && editor.string == "My diagram 🛒")
    print("Command-Return and Command-keypad-Enter leave the text and Unicode caret intact.")
  }
}
