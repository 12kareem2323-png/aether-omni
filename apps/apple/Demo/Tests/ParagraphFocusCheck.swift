import AppKit
import SwiftUI

/// SwiftUI can construct the next editor a run loop before installing it
/// in the window. Reproduce that ordering without using a live vault.
@main struct ParagraphFocusCheck {
  @MainActor static func main() async throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 250),
                          styleMask: [.titled], backing: .buffered, defer: false)
    let text = "a 🟡 b"
    let caret = ParagraphCaret(range: NSRange(location: 2, length: 2))
    let page = NativeParagraph(text: text, font: .systemFont(ofSize: 14), color: .labelColor,
      placeholder: "", label: "Edit block", caret: caret, suffix: "", spelling: false,
      autocorrect: false, history: PageEdits(), edit: { _, _, _ in }, selection: { _, _ in },
      focus: { _ in }, command: { _, _ in false })
    let owner = page.makeCoordinator()
    let editor = BlockTextView(usingTextLayoutManager: true)
    editor.frame = NSRect(x: 16, y: 12, width: 360, height: 33)
    editor.string = text
    owner.position(caret, in: editor)
    try await Task.sleep(for: .milliseconds(45))
    window.contentView!.addSubview(editor)
    try await Task.sleep(for: .milliseconds(75))
    precondition(window.firstResponder === editor, "The detached paragraph lost its focus request")
    precondition(editor.selectedRange() == caret.range, "The new paragraph lost the requested UTF-16 selection")

    // A refresh of the same paragraph after the user moves to another
    // control must never take the keyboard away from that control.
    let search = NSTextView(frame: NSRect(x: 16, y: 70, width: 360, height: 33))
    window.contentView!.addSubview(search)
    precondition(window.makeFirstResponder(search))
    owner.position(caret, in: editor)
    try await Task.sleep(for: .milliseconds(45))
    precondition(window.firstResponder === search)

    editor.removeFromSuperview()
    let staleRequest = ParagraphCaret(range: NSRange(location: 0, length: 0))
    let latest = ParagraphCaret(range: NSRange(location: text.utf16.count, length: 0))
    owner.position(staleRequest, in: editor)
    owner.position(latest, in: editor)
    window.contentView!.addSubview(editor)
    try await Task.sleep(for: .milliseconds(75))
    precondition(window.firstResponder === editor && editor.selectedRange() == latest.range)
    precondition(window.makeFirstResponder(search))
    editor.removeFromSuperview()
    owner.position(ParagraphCaret(), in: editor)
    NativeParagraph.dismantleNSView(editor, coordinator: owner)
    window.contentView!.addSubview(editor)
    try await Task.sleep(for: .milliseconds(45))
    precondition(window.firstResponder === search)
    print("Delayed paragraph attachment, emoji selection, latest request, focus handoff and teardown passed.")
  }
}
