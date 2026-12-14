import AppKit

@main struct SpellingCheck {
  @MainActor static func main() {
    _ = NSApplication.shared
    let system = NotebookDictionary.mac
    // Host dictionaries and abbreviations vary between machines. Check a
    // partial dictionary, an empty one and the live macOS service separately.
    let empty = NotebookDictionary(language: "en_GB", learned: { _ in false },
      misspelled: { _, _ in true }, replacement: { _, _ in nil }, completions: { _, _ in [] })
    let partial = NotebookDictionary(language: "en_US", learned: { $0 == "gravi" || $0 == "teh" },
      misspelled: { word, locale in
        !(locale == "en_GB" && ["colour", "accel", "momen"].contains(word)) &&
        !(locale == "en_US" && ["color", "infor"].contains(word))
      }, replacement: { _, _ in "bogus" },
      completions: { word, code in code == "en_US" ? [word, "wrong", word + "-x", word + "tion"] : [] })
    for dictionary in [empty, partial] {
      for (prefix, answer) in [("accel", "acceleration"), ("momen", "momentum"), ("infor", "information"),
                               ("temperat", "temperature"), ("photosy", "photosynthesis")] {
        let input = "My " + prefix
        let match = BlockTextView.completePartialWord(input, dictionary: dictionary)
        precondition(match?.accepting(in: input) == "My " + answer, prefix)
        precondition(match?.accepting(in: input + "x") == nil)
      }
      for keep in ["[[tempe", "/accel", "foo@accel", "https://hello.world/infor", "accel ", "MOMEN"] {
        precondition(BlockTextView.completePartialWord(keep, dictionary: dictionary) == nil, keep)
      }
    }
    for protected in ["colour", "color", "teh"] { precondition(partial.correction(protected) == nil) }
    precondition(partial.completion("gravi") == nil)
    precondition(partial.completion("colour") == nil)
    precondition(partial.completion("revolu") == "revolution")
    let french = NotebookDictionary(language: "fr_FR", learned: { _ in false },
      misspelled: { _, _ in true }, replacement: { _, _ in nil }, completions: { _, _ in [] })
    precondition(french.completion("momen") == nil && french.correction("teh") == nil)

    for (word, corrected) in [("teh", "the"), ("recieve", "receive"), ("presure", "pressure"), ("becuase", "because")] {
      let value = "The 📝 " + word
      guard let edit = BlockTextView.correction(atEndOf: value, dictionary: empty) else { fatalError("Missing correction for " + word) }
      precondition((value as NSString).substring(with: edit.range) == word && edit.word == corrected)
    }
    if system.language.hasPrefix("en") {
      for prefix in ["accel", "momen", "infor"] where !system.learned(prefix) {
        guard let match = BlockTextView.completePartialWord("My " + prefix) else { fatalError("Missing partial " + prefix) }
        precondition(!match.insertion.isEmpty)
      }
      for keep in ["does", "the", "colour", "apple", "[[tempe", "/accel", "foo@accel", "https://hello.world/infor"] {
        precondition(BlockTextView.completePartialWord(keep) == nil, keep)
      }
      for (word, corrected) in [("teh", "the"), ("recieve", "receive"), ("presure", "pressure")] {
        let value = "The 📝 " + word
        let edit = BlockTextView.correction(atEndOf: value)
        if system.learned(word) || !["en_GB", "en_US"].allSatisfy({ system.misspelled(word, $0) }) {
          precondition(edit == nil, "Keep words accepted by a dictionary")
        } else {
          precondition(edit?.word == corrected)
        }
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
    // Exercise the actual editing path, including boundary input, paste and Undo.
    editor.string = "Typed teh"
    editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
    let expected = BlockTextView.correction(atEndOf: editor.string)?.word ?? "teh"
    editor.insertText(" ", replacementRange: editor.selectedRange())
    precondition(editor.string == "Typed " + expected + " ")
    editor.breakUndoCoalescing()
    precondition(editor.replayEdit(redo: false) && editor.string == "Typed teh")
    editor.correctWhileTyping = false
    editor.insertText(".", replacementRange: editor.selectedRange())
    precondition(editor.string == "Typed teh.")
    editor.correctWhileTyping = true
    editor.insertText(" Paste teh ", replacementRange: editor.selectedRange())
    precondition(editor.string == "Typed teh. Paste teh ")
    print("Spelling checked with the Mac dictionary. English variants, Markdown links, URLs, mixed case, units, commands and trailing spaces preserved.")
  }
}
