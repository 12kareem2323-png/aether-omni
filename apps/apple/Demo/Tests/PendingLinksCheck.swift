import Foundation

@main struct PendingLinksCheck {
  @MainActor static func wait(_ reason: String, until condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(24))
    while !condition() {
      precondition(ContinuousClock.now < deadline, reason)
      try await Task.sleep(for: .milliseconds(50))
    }
  }

  @MainActor static func main() async throws {
    let id = "AetherCheck." + UUID().uuidString
    let preferences = UserDefaults(suiteName: id)!
    defer { preferences.removePersistentDomain(forName: id) }
    let ledger = PendingNoteLinks(preferences)
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(id)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let vault = root.appendingPathComponent("Study", isDirectory: true)
    let away = root.appendingPathComponent("Other", isDirectory: true)
    for dir in [vault, away] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
    let example = "I wrote about Thermal Expansion when the metal rod was heated."
    _ = try NoteFiles.create(vault, in: vault, name: "Thermal Expansion", text: "# Thermal Expansion\n\nThe rod expands.")
    let untouched = try NoteFiles.create(vault, in: vault, name: "Before", text: example)
    let pages = try (0...6).map { try NoteFiles.create(vault, in: vault, name: "Class \($0)", text: "# Class \($0)\n\n") }
    let app = NotesSession(modelResources: nil, pendingLinks: ledger)
    app.openVault(vault, remember: false)
    try await wait("first index") { !app.isIndexing }
    precondition(ledger.pending(in: vault).isEmpty)
    for url in pages {
      app.openNote(url)
      // The last page's preview is calculated asynchronously. Its pending
      // comparison must still refer to the bytes just written to disk.
      let extra = url == pages.last ? "\n\n" + String(repeating: "Read the scale carefully.\n", count: 640) : ""
      app.changeText(app.text + example + extra)
      precondition(app.save())
    }
    // Change vault before the three-second pause. The next session must
    // recover all seven saved pages, even though only three fit in flight.
    app.openVault(away, remember: false)
    try await wait("second index") { !app.isIndexing }
    precondition(ledger.pending(in: vault).count == 7 && ledger.pending(in: away).isEmpty)
    let serialized = String(decoding: preferences.data(forKey: "AetherNotes.pendingConnections.v1")!, as: UTF8.self)
    precondition(!serialized.contains(vault.path) && !serialized.contains("Thermal") && !serialized.contains("Class 0"))
    let changed = "Updated from outside the app.\n" + example
    try changed.write(to: pages[0], atomically: true, encoding: .utf8)
    let bytes = try Data(contentsOf: pages[1])
    try bytes.write(to: pages[1], options: .atomic)
    let resumed = NotesSession(modelResources: nil, pendingLinks: PendingNoteLinks(preferences))
    resumed.openVault(vault, remember: false)
    try await wait("background queue") { !resumed.isIndexing && ledger.pending(in: vault).isEmpty }
    let preserved = try Data(contentsOf: pages[1])
    precondition(preserved == bytes, "Replaced file was retargeted")
    let external = try String(contentsOf: pages[0], encoding: .utf8)
    precondition(external == changed)
    let original = try String(contentsOf: untouched, encoding: .utf8)
    precondition(original == example)
    for url in pages.dropFirst(2) {
      let text = try String(contentsOf: url, encoding: .utf8)
      precondition(text.components(separatedBy: "[[Thermal Expansion]]").count == 2, text)
    }
    let page = resumed.indexedNote(pages[1])!
    let old = ledger.save(page, in: vault, bytes: bytes, afterClass: true)!
    let newer = ledger.save(page, in: vault, bytes: bytes, afterClass: true)!
    ledger.finish(old)
    precondition(ledger.pending(in: vault) == [newer])
    precondition(PendingNoteLinks.read(page, receipt: newer, vault: away) == nil)
    ledger.clear()
    precondition(ledger.pending(in: vault).isEmpty)
    print("Seven interrupted comparisons checked. Only unchanged pages were linked. External changes and old notes were preserved.")
  }
}
