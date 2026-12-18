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
    // macOS uses automatic event grouping by default. A completion should
    // undo on its own even when the run loop hasn't processed another event.
    let windowHistory = UndoManager()
    let typed = baseline + "Δv 🛒 is 10 plus 5"
    session.changeStructure(typed, undo: windowHistory, action: "Typing")
    session.changeStructure(typed + " = 15", undo: windowHistory, action: "Accept Suggestion")
    precondition(windowHistory.groupsByEvent && windowHistory.groupingLevel == 0)
    precondition(session.undoStructure(redo: false) && session.text == typed)
    precondition(session.undoStructure(redo: true) && session.text == typed + " = 15")
    precondition(session.undoStructure(redo: false) && session.undoStructure(redo: false) && session.text == baseline)
    windowHistory.groupsByEvent = false
    windowHistory.beginUndoGrouping()
    session.changeStructure(typed, undo: windowHistory, action: "Typing")
    session.changeStructure(typed + ".", undo: windowHistory, action: "Insert")
    precondition(!windowHistory.groupsByEvent && windowHistory.groupingLevel == 1)
    windowHistory.endUndoGrouping()
    precondition(session.undoStructure(redo: false) && session.text == baseline)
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
    let current = session.note!
    let answer = "The velocity stays constant. Δv = 0."
    func exerciseEnd(_ source: String, expected: String) throws {
      session.changeText(source)
      let target = session.continueParagraph(in: current, undo: manager)!
      precondition(target.source.isEmpty && target.id == expected.utf16.count)
      precondition(session.text.utf8.elementsEqual(expected.utf8))
      // Clicking twice must reuse the same writing position.
      precondition(session.continueParagraph(in: current, undo: manager)?.id == target.id)
      precondition(session.changeParagraph(in: current, at: target.id, original: "", with: answer,
                                           undo: manager, action: "Typing"))
      precondition(session.save())
      let written = try Data(contentsOf: current)
      precondition(written == Data((expected + answer).utf8))
      precondition(session.undoStructure(redo: false) && session.text == expected)
      if source != expected {
        precondition(session.undoStructure(redo: false) && session.text == source)
        precondition(session.undoStructure(redo: true) && session.text == expected)
      }
      precondition(session.undoStructure(redo: true) && session.text == expected + answer)
    }
    for eol in ["\n", "\r\n", "\r"] {
      let intro = "\u{feff}---" + eol + "course: Mechanics" + eol + "---"
      try exerciseEnd(intro, expected: intro + eol)
      try exerciseEnd(intro + eol, expected: intro + eol)
      for line in ["- [ ] Compare the forces 🛒", "> Friction", "A paragraph", "[Whiteboard](<forces.engboard>)"] {
        let content = intro + eol + line
        for count in 0...3 {
          try exerciseEnd(content + String(repeating: eol, count: count),
                          expected: content + String(repeating: eol, count: max(count, 2)))
        }
      }
    }
    try exerciseEnd("", expected: "")
    try exerciseEnd("\u{feff}", expected: "\u{feff}")
    try exerciseEnd("~~~swift\nlet x = 1\n", expected: "~~~swift\nlet x = 1\n")
    try exerciseEnd("# Heading\n\n- [x] Task\r\n", expected: "# Heading\n\n- [x] Task\r\n\r\n")
    try exerciseEnd("Text\n  \n", expected: "Text\n  \n")
    let saved = session.text
    precondition(session.continueParagraph(in: root.appendingPathComponent("Stale.md"), undo: manager) == nil)
    precondition(session.text == saved)
    session.changeText("a\rb\nc")
    precondition(session.changeParagraph(in: session.note!, at: 2, original: "b", with: "",
                                         undo: manager, action: "Edit Paragraph"))
    precondition(session.text.utf8.elementsEqual("a\r\nc".utf8))
    precondition(session.undoStructure(redo: false) && session.text.utf8.elementsEqual("a\rb\nc".utf8))
    precondition(session.undoStructure(redo: true) && session.text.utf8.elementsEqual("a\r\nc".utf8))
    session.changeText("A\n\u{301}b")
    let delta = PageEdits.Edit(before: "\n", after: "", offset: 1)
    session.changeStructure("A\u{301}b", undo: manager, action: "Join Paragraphs", edit: delta)
    precondition(session.undoStructure(redo: false) && session.text.utf8.elementsEqual("A\n\u{301}b".utf8))
    precondition(session.undoStructure(redo: true) && session.text.utf8.elementsEqual("A\u{301}b".utf8))
    print("Continue writing preserves checklist, board, YAML, Unicode and mixed line boundaries through save, undo and redo.")
    print("Reversible UTF-16 typing, Tab accept, undo after save, cross-paragraph redo and note isolation passed")
  }
}
