import AppKit
import Combine
import Observation
import Synchronization

@main struct EditorIndexCheck {
  @MainActor static func main() async throws {
    _ = NSApplication.shared
    let fm = FileManager.default
    let root = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString, isDirectory: true)
    let classA = root.appendingPathComponent("Class A", isDirectory: true)
    let classB = root.appendingPathComponent("Class B", isDirectory: true)
    try fm.createDirectory(at: classA, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: classB, withIntermediateDirectories: true)
    let a = try NoteFiles.create(root, in: classA, name: "Lecture", text: "# Lecture A")
    let b = try NoteFiles.create(root, in: classB, name: "LECTURE", text: "# Lecture B")
    let page = try NoteFiles.create(root, in: root, name: "Revision", text: "# Revision")
    let local = try NoteFiles.create(root, in: classA, name: "Local", text: "# Revision")
    let session = NotesSession(modelResources: nil)
    func settle() async throws {
      for _ in 0..<500 where session.isIndexing { try await Task.sleep(for: .milliseconds(10)) }
      precondition(!session.isIndexing && session.error == nil)
    }
    session.openVault(root, remember: false)
    try await settle()
    session.openNote(page)

    // Inspector state changes remain observable, without refreshing the whole window.
    let observed = Mutex(false)
    var broadRefreshes = 0
    let token = session.objectWillChange.sink { broadRefreshes += 1 }
    withObservationTracking {
      _ = session.activeEmphasis
    } onChange: {
      observed.withLock { $0 = true }
    }
    session.hasActiveParagraph = true
    session.editingLineOffset = 0
    session.activeEmphasis = [.bold]
    precondition(observed.withLock { $0 } && broadRefreshes == 0)
    session.hasActiveParagraph = false
    session.editingLineOffset = nil
    session.activeEmphasis = []
    precondition(broadRefreshes == 0)
    token.cancel()

    let frozen = session.wikiIndex!
    let priorLink = WikiCompletion.link(to: session.indexedNote(a)!, from: page, in: frozen)
    precondition(priorLink == "[[Class A/Lecture|Lecture A]]")
    func resolve(_ value: String, from source: URL? = nil) -> URL? {
      session.wikiIndex?.resolve(value, from: source ?? page)
    }
    precondition(resolve("lecture") == nil && resolve("Lecture", from: local) == a)
    precondition(resolve("Class B/Lecture") == b)
    session.trashNote(a)
    precondition(resolve("Class A/Lecture") == nil && resolve("lecture") == b)
    precondition(frozen.resolve("Class A/Lecture", from: page) == a)
    try session.restoreNote(session.undoDeletion!, open: false)
    precondition(resolve("lecture") == nil && resolve("Lecture", from: local) == a)
    session.newNote()
    let created = session.note!
    let stem = created.deletingPathExtension().lastPathComponent
    precondition(resolve(stem) == created)
    let replacement = classB.appendingPathComponent("Moved.md")
    try fm.moveItem(at: b, to: replacement)
    session.reload()
    try await settle()
    precondition(resolve("lecture") == a && resolve("Moved") == replacement)
    precondition(resolve("Class B/LECTURE") == nil)
    session.openVault(classB, remember: false)
    try await settle()
    precondition(resolve("Moved", from: replacement) == replacement)
    precondition(resolve("lecture", from: replacement) == nil)
    print("PASS local focus and inspector observation, duplicate links, delete, undo, create, external rename and vault switch.")
  }
}
