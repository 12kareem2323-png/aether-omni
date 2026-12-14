import AppKit

@main struct PageEditsCheck {
  @MainActor static func main() async throws {
    let pairs = [("📝😀 e\u{301}", "📝😀 é"), ("", "📝"), ("A\r\nB", "A\nB"), ("ab12cd", "abcd"),
                 ("🧑‍🔬", "👨‍🔬"), ("a", "aa"), ("a", ""), ("#", "# 🪐"), ("", ""), ("\r\n", "\r")]
    for (before, after) in pairs {
      let part = PageEdits.Edit(before: before, after: after)
      precondition(part.replacing(in: before, backwards: false)!.utf8.elementsEqual(after.utf8))
      precondition(part.replacing(in: after, backwards: true)!.utf8.elementsEqual(before.utf8))
    }
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = NotesSession()
    session.openVault(root, remember: false)
    session.newNote()
    let baseline = session.text
    let manager = UndoManager()
    manager.groupsByEvent = false
    session.pageEdits.connect(manager)
    func apply(_ value: String, _ action: String) {
      session.changeStructure(value, undo: manager, action: action)
    }
    let original = baseline + "Force 🪐 "
    apply(original, "Insert Text")
    for ch in "accel" { apply(session.text + String(ch), "Typing") }
    let accepted = original + "acceleration"
    apply(accepted, "Accept Suggestion")
    precondition(session.save())
    precondition(manager.undoActionName == "Accept Suggestion")
    precondition(session.pageEdits.replay(redo: false) && session.text == original + "accel")
    precondition(session.pageEdits.restoredCaret == session.text.utf16.count)
    precondition(session.pageEdits.replay(redo: true) && session.text == accepted)
    apply(accepted + "\n\n", "New Paragraph")
    apply(session.text + "check", "Typing")
    for expected in [accepted + "\n\n", accepted, original + "accel", original, baseline] {
      precondition(session.pageEdits.replay(redo: false) && session.text == expected, session.text)
    }
    precondition(!manager.canUndo)
    for expected in [original, original + "accel", accepted, accepted + "\n\n", accepted + "\n\ncheck"] {
      precondition(session.pageEdits.replay(redo: true) && session.text == expected, session.text)
    }
    precondition(session.save())
    session.newNote()
    precondition(!manager.canUndo && !manager.canRedo)
    print("Reversible UTF-16 typing, Tab accept, undo after save, cross-paragraph redo and note isolation passed")
  }
}
