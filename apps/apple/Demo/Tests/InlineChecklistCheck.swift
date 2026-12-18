import AppKit

/// Verify the same parser, edit history and disk writes used by an inline
/// drag. The separate Arrange Blocks sheet still treats a list as one unit.
@main struct InlineChecklistCheck {
  @MainActor static func main() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let editor = NotesSession()
    editor.openVault(folder, remember: false)
    editor.newNote()
    guard let file = editor.note else { fatalError("Missing temporary page") }
    let undo = UndoManager()
    undo.groupsByEvent = false
    let header = "---\r\ntitle: 'Forces 🧑🏽‍🔬'\r\n---\r\n"
    let task = "- [ ] Plot the graph\r\n  - [x] Label axes"
    let body = "Check the slope."
    let other = "- [x] Calculate the gradient"
    let before = header + [task, body, other].joined(separator: "\r\n\r\n")
    editor.changeText(before)
    precondition(editor.save())
    let blocks = PageArrangement.forEditor(source: before)
    let moved = try await blocks.reorderedText(order: [1, 0, 2], original: before).get()
    let expected = header + [body, task, other].joined(separator: "\r\n\r\n")
    precondition(moved.utf8.elementsEqual(expected.utf8))
    precondition(editor.applyArrangement(note: file, expected: before, replacement: moved, undo: undo))
    precondition(editor.save())
    let saved = try Data(contentsOf: file)
    precondition(saved == Data(expected.utf8))
    let targets = PageArrangement.forEditor(source: moved).summaries()
    precondition(targets.count == 3 && targets[1].lineCount == 2)
    precondition(targets[1].insertionEndOffset == targets[2].lastLineOffset)
    precondition(PageArrangement(source: moved).summaries().count == 2)
    // A slow drag completion can't replace a page the writer has since changed.
    precondition(!editor.applyArrangement(note: file, expected: before, replacement: "", undo: undo))
    precondition(editor.undoStructure(redo: false) && editor.save())
    let restored = try Data(contentsOf: file)
    precondition(restored == Data(before.utf8))
    precondition(editor.undoStructure(redo: true) && editor.save())
    let redone = try Data(contentsOf: file)
    precondition(redone == saved)
    print("Inline checklist, nested tasks, insertion, stale drop, save, undo and redo passed")
  }
}
