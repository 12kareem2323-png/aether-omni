import AppKit

/// The on-screen paragraph is transient. Undo belongs to the document and must
/// outlive native text views when scrolling, splitting blocks or following a link.
/// Store only changed text. All locations and carets use the TextKit UTF-16 space.
@MainActor
final class PageEdits {
  struct Edit {
    let position: Int
    var original: String
    var changed: String

    var removed: NSRange { NSRange(location: position, length: original.utf16.count) }
    var inserted: NSRange { NSRange(location: position, length: changed.utf16.count) }

    func replacing(in source: String, backwards: Bool) -> String? {
      let expected = backwards ? changed : original
      let replacement = backwards ? original : changed
      let range = backwards ? inserted : removed
      guard let slice = Range(range, in: source),
            source[slice].utf8.elementsEqual(expected.utf8) else { return nil }
      var result = source
      result.replaceSubrange(slice, with: replacement)
      return result
    }

    /// Use grapheme boundaries. Canonically equivalent Unicode with different
    /// bytes must also round trip without silently normalising existing text.
    init(before: String, after: String, offset: Int = 0) {
      var a = before.startIndex, b = after.startIndex
      var endA = before.endIndex, endB = after.endIndex
      while a < endA, b < endB {
        let nextA = before.index(after: a), nextB = after.index(after: b)
        guard before[a..<nextA].utf8.elementsEqual(after[b..<nextB].utf8) else { break }
        a = nextA; b = nextB
      }
      while a < endA, b < endB {
        let lastA = before.index(before: endA), lastB = after.index(before: endB)
        guard before[lastA..<endA].utf8.elementsEqual(after[lastB..<endB].utf8) else { break }
        endA = lastA; endB = lastB
      }
      position = offset + before[..<a].utf16.count
      original = String(before[a..<endA])
      changed = String(after[b..<endB])
    }
  }

  private final class Group {
    let page: URL
    var edit: Edit
    let name: String
    var time = ProcessInfo.processInfo.systemUptime
    let caret: Bool

    init(_ page: URL, edit: Edit, name: String, caret: Bool) {
      self.page = page
      self.edit = edit
      self.name = name
      self.caret = caret
    }

    func append(_ next: Edit, to page: URL, action: String) -> Bool {
      let now = ProcessInfo.processInfo.systemUptime
      guard self.page == page, name == "Typing", name == action, now - time < 1.2,
            next.original.isEmpty, next.changed.count == 1,
            !next.changed.contains(where: \.isWhitespace), edit.original.isEmpty,
            !edit.changed.contains(where: \.isWhitespace), edit.changed.count < 64,
            NSMaxRange(edit.inserted) == next.position else { return false }
      edit.changed.append(next.changed)
      time = now
      return true
    }
  }

  private weak var recent: Group?
  private weak var connected: UndoManager?
  private let standalone = UndoManager()
  private(set) var restoredCaret: Int?
  var manager: UndoManager { connected ?? standalone }

  func connect(_ new: UndoManager?) {
    guard let new, new !== connected else { return }
    reset()
    connected = new
  }

  func reset() {
    manager.removeAllActions(withTarget: self)
    recent = nil
    restoredCaret = nil
  }

  func record(_ edit: Edit, page: URL, session: NotesSession, action: String, caret: Bool) {
    guard manager.isUndoRegistrationEnabled else { return }
    if recent?.append(edit, to: page, action: action) == true { return }
    // A text service can send edits and commands in the same run-loop event.
    // Keep our command boundaries (including word coalescing) without closing
    // a group opened by the host. Restore the window's policy synchronously.
    let history = manager
    let ownGroup = history.groupingLevel == 0
    let automatic = ownGroup && history.groupsByEvent
    if automatic { history.groupsByEvent = false }
    if ownGroup { history.beginUndoGrouping() }
    defer {
      if ownGroup { history.endUndoGrouping() }
      if automatic { history.groupsByEvent = true }
    }
    let group = Group(page, edit: edit, name: action, caret: caret)
    register(group, session: session, backwards: true)
    recent = group
    restoredCaret = nil
  }

  private func register(_ group: Group, session: NotesSession, backwards: Bool) {
    manager.registerUndo(withTarget: self) { [weak session] edits in
      edits.recent = nil
      guard let session, session.note == group.page, !session.isEditing,
            let updated = group.edit.replacing(in: session.text, backwards: backwards) else { return }
      edits.restoredCaret = group.caret ? NSMaxRange(backwards ? group.edit.removed : group.edit.inserted) : nil
      session.replayPageEdit(updated)
      edits.register(group, session: session, backwards: !backwards)
    }
    manager.setActionName(group.name)
  }

  func replay(redo: Bool) -> Bool {
    guard !manager.isUndoing, !manager.isRedoing else { return false }
    if redo && manager.canRedo { manager.redo(); return true }
    if !redo && manager.canUndo { manager.undo(); return true }
    return false
  }
}
