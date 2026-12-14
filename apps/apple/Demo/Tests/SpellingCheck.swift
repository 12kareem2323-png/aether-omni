import AppKit

@main struct SpellingCheck {
  @MainActor static func main() {
    _ = NSApplication.shared
    let checker = NSSpellChecker.shared
    if checker.language().hasPrefix("en") {
      for prefix in ["accel", "momen", "infor"] {
        guard let match = BlockTextView.completePartialWord("My " + prefix) else { fatalError("Missing partial " + prefix) }
        precondition(!match.insertion.isEmpty)
      }
      for keep in ["does", "the", "colour", "apple", "[[tempe", "/accel", "foo@accel", "https://hello.world/infor"] {
        precondition(BlockTextView.completePartialWord(keep) == nil, keep)
      }
      for (word, corrected) in [("teh", "the"), ("recieve", "receive"), ("presure", "pressure")] {
        let value = "The 📝 " + word
        guard let edit = BlockTextView.correction(atEndOf: value) else { fatalError("Missing correction for " + word) }
        precondition((value as NSString).substring(with: edit.range) == word && edit.word == corrected)
      }
    }
    for keep in ["colours", "colour", "aluminium", "modelling", "colors", "Nmm", "mA", "https://note.de/teh",
                 "The [link](notes.md) teh", "hello@work.teh", "[[teh", "/teh", "teh ", "x2", "read _teh", "a \u{60}teh"] {
      precondition(BlockTextView.correction(atEndOf: keep) == nil, keep)
    }
    let editor = BlockTextView(usingTextLayoutManager: true)
    editor.isRichText = false
    editor.allowsUndo = true
    editor.isAutomaticSpellingCorrectionEnabled = false
    editor.string = "Here is accel"
    editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    editor.insertText("eration", replacementRange: editor.selectedRange())
    editor.breakUndoCoalescing()
    precondition(editor.string == "Here is acceleration")
    precondition(editor.replayEdit(redo: false) && editor.string == "Here is accel")
    precondition(editor.replayEdit(redo: true) && editor.string == "Here is acceleration")
    print("Spelling checked with the Mac dictionary. English variants, Markdown links, URLs, mixed case, units, commands and trailing spaces preserved.")
  }
}
