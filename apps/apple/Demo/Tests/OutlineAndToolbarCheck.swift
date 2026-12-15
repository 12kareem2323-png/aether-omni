import AppKit

@main struct OutlineAndToolbarCheck {
  @MainActor static func main() throws {
    let header = "---\r\ntitle: Trolley  A # do  not  touch\r\n---\r\n"
    let first = header + "- [ ] Start\r\n"
    let source = first + "- [x] Stop\r\n  - Item 1\r\n    - More\r\n  Detail\r\n\r\n- Outside"
    let nested = ListOutline.adjust(source, at: first.utf16.count, indent: true)!
    precondition(nested.line == "  - [x] Stop" && nested.delta == 2)
    precondition(nested.text == first + "  - [x] Stop\r\n    - Item 1\r\n      - More\r\n    Detail\r\n\r\n- Outside")
    let restored = ListOutline.adjust(nested.text, at: first.utf16.count, indent: false)!
    precondition(restored.text.utf8.elementsEqual(source.utf8))
    precondition(ListOutline.adjust(source, at: header.utf16.count, indent: true) == nil)
    precondition(ListOutline.adjust("~~~\n- one\n- two\n~~~\n", at: 10, indent: true) == nil)
    let numbered = ListOutline.adjust("13. One\n14. Two", at: 8, indent: true)
    precondition(numbered?.line == "    14. Two")
    let body = "A  test    with  spaces.  \r\n    code  line\r\n<!--  comment -->\r\n" +
      "~~~swift\r\nlet  i = 1\r\n~~~\r\n[Text  A](note.md)\r\n"
    let tidy = PluginWritingAction.spacing.transform(body: NoteFiles.body(header + body))
    precondition(tidy == body.replacingOccurrences(of: "A  test    with  spaces.", with: "A test with spaces."))
    precondition(tidy.utf8.elementsEqual(PluginWritingAction.spacing.transform(body: tidy).utf8))
    let spaced = header + body + "$$\r\nX  =  Y\r\n$$\r\n"
    let reviewed = PluginWritingAction.spacing.transform(note: spaced)
    precondition(reviewed.utf8.elementsEqual((header + tidy + "$$\r\nX  =  Y\r\n$$\r\n").utf8))
    precondition(reviewed.utf8.elementsEqual(PluginWritingAction.spacing.transform(note: reviewed).utf8))
    let unfinished = "---\ntitle: This  entry\n"
    precondition(PluginWritingAction.spacing.transform(note: unfinished) == unfinished)
    var hidden = ""
    for action in [InlineStyle.italic, .strike, .code, .bold] {
      hidden = ToolbarPreference.changing(hidden, action: action, show: false)
    }
    precondition(ToolbarPreference.items(hidden) == [.bold])
    let selected = NSRange(location: 0, length: 4)
    let action = ToolbarPreference.items(hidden).first!
    let changed = action.toggling(in: "mass", selection: selected)!
    precondition(changed.source == "**mass**")
    precondition(action.toggling(in: changed.source, selection: changed.selection)?.source == "mass")
    precondition(ToolbarPreference.items("") == InlineStyle.allCases)
    let suite = UUID().uuidString
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    let root = URL(fileURLWithPath: "/tmp/" + suite, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let session = NotesSession(modelResources: nil)
    session.openVault(root, remember: false)
    session.newNote()
    let undo = UndoManager()
    undo.groupsByEvent = false
    session.pageEdits.connect(undo)
    let plain = session.text + "mass"
    session.changeStructure(plain, undo: undo, action: "Type")
    session.changeStructure(String(plain.dropLast(4)) + changed.source, undo: undo, action: "Bold")
    precondition(session.text.hasSuffix("**mass**"))
    precondition(session.pageEdits.replay(redo: false) && session.text == plain)
    precondition(session.save())
    var style = VaultStyle()
    style.choose(.nord)
    style.face = .serif
    style.accent = .rose
    style.save(for: root, defaults: prefs)
    let reopened = VaultStyle.load(for: root, defaults: prefs)
    precondition(PageTypeface.vault.resolved(in: reopened) == .serif && reopened.accent == .rose)
    precondition(PageTypeface.round.resolved(in: reopened) == .round)
    style.choose(.terminal)
    precondition(style.face == nil && style.readingFace == NoteTheme.terminal.typeface)
    print("List subtrees, line endings, fenced code, spacing preview, toolbar choices and persistent independent typography passed.")
  }
}
