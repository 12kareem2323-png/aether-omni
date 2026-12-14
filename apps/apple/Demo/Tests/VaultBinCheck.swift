import Foundation
import AppKit

@main enum VaultBinCheck {
  static func mustFail(_ block: () throws -> Void) {
    do { try block(); fatalError("operation unexpectedly succeeded") } catch {}
  }

  @MainActor static func main() async throws {
    let fm = FileManager.default
    let sandbox = fm.temporaryDirectory.appendingPathComponent("bin-" + UUID().uuidString)
    let root = sandbox.appendingPathComponent("My Notes", isDirectory: true)
    let folder = root.appendingPathComponent("Year 1", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: sandbox) }
    let text = "---\r\ntags: [class]\r\n---\r\n# Test 🧲\r\n- [x] Save\r\n- [ ] Come back\r\n~~~\r\n- [ ] Literal\r\n~~~"
    let note = try NoteFiles.create(root, in: folder, name: "Magnet", text: text)
    let audio = note.deletingPathExtension().appendingPathExtension("assets").appendingPathComponent("Lectures")
    try fm.createDirectory(at: audio, withIntermediateDirectories: true)
    try Data([1,2,3]).write(to: audio.appendingPathComponent("retained"))
    let page = NoteFiles.describe(note, modified: .now)
    precondition(page.tasks.total == 2 && page.tasks.done == 1)
    mustFail { _ = try VaultBin.store(page, in: root, expected: Data(), starred: false) }
    let row = try VaultBin.store(page, in: root, expected: Data(text.utf8), starred: true)
    let list = try VaultBin.list(in: root), catalog = try NoteFiles.catalog(root)
    precondition(row.starred && row.originalPath == "Year 1/Magnet.md" && list == [row])
    precondition(catalog.notes.isEmpty && !fm.fileExists(atPath: note.path))
    mustFail { _ = try NoteFiles.create(root, in: folder, name: "Magnet", text: "New", useExisting: true) }
    let another = try NoteFiles.create(root, in: folder, name: "Magnet", text: "New")
    precondition(another.lastPathComponent == "Magnet 2.md")
    try Data("Newer".utf8).write(to: note, options: .withoutOverwriting)
    mustFail { _ = try VaultBin.restore(row, in: root) }
    let newer = try Data(contentsOf: note)
    precondition(newer == Data("Newer".utf8))
    try fm.removeItem(at: note)
    let result = try VaultBin.restore(row, in: root)
    let existing = try NoteFiles.create(root, in: folder, name: "Magnet", text: "Existing", useExisting: true)
    precondition(existing == result)
    let bytes = try Data(contentsOf: result), retained = try Data(contentsOf: audio.appendingPathComponent("retained"))
    let empty = try VaultBin.list(in: root)
    precondition(result.path == note.path && bytes == Data(text.utf8) && retained == Data([1,2,3]) && empty.isEmpty)
    mustFail { _ = try VaultBin.restore(row, in: root) }
    for components in [["..","other.md"], ["x/y.md"], [".git","info.md"], ["not-a-note"], ["a\u{0}.md"]] {
      let forged = VaultBin.Receipt(id: UUID(), title: "Bad", components: components, deleted: .now, starred: false)
      mustFail { _ = try VaultBin.destination(forged, in: root) }
    }
    let unsafeRoot = sandbox.appendingPathComponent("Other")
    try fm.createDirectory(at: unsafeRoot, withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: unsafeRoot.appendingPathComponent(".aether"), withDestinationURL: root)
    mustFail { _ = try VaultBin.list(in: unsafeRoot) }
    mustFail { _ = try NoteFiles.create(root, in: folder, name: "../b", text: "bad") }

    let sample = QuickClassPage(subject: "  Heat / transfer \n  and:  work  ")
    precondition(sample.markdown.hasPrefix("# Heat / transfer and: work\n") && !sample.filename.contains("/"))
    for index in 0...2 {
      precondition(ClassOrbit.offset(index, 0) == .zero && ClassOrbit.offset(index, 1) == .zero)
      precondition(ClassOrbit.offset(index, 0.45).height < 0)
    }
    let session = NotesSession()
    session.openVault(root, remember: false)
    session.quickClass("Warm up")
    let new = session.note!
    precondition(session.indexedNote(new) != nil && session.text.contains("## Questions") && !session.isDirty)
    precondition(LectureCapture.shared.recording == nil)
    while session.isIndexing { try await Task.sleep(for: .milliseconds(20)) }
    precondition(session.catalog.notes.count == 3)
    session.changeText(session.text + "New line")
    session.togglePin(new)
    session.trashNote(new)
    precondition(session.error == nil && session.note == nil && session.indexedNote(new) == nil)
    try session.restoreNote(session.undoDeletion!, open: true)
    precondition(session.pins.contains(new.path) && session.note == new && session.text.hasSuffix("New line"))
    try Data("New external text".utf8).write(to: new, options: .atomic)
    session.trashNote(new)
    precondition(session.error != nil && session.note == new && session.undoDeletion == nil)
    let external = try NoteFiles.read(new, in: root)
    precondition(external.0 == "New external text")
    print("Vault bin recovery, collisions, sidecar retention, Quick Class, task count and spring endpoints passed")
  }
}
