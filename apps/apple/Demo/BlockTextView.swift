import AppKit
import SwiftUI

/// A selection request is consumed once. Re-rendering a toolbar or receiving a
/// prediction must never move the insertion point or steal focus from another control.
struct ParagraphCaret: Equatable {
  var id = UUID()
  var range = NSRange(location: 0, length: 0)
  var point: NSPoint?
}

enum ParagraphKey {
  case accept, escape, enter, finishWriting, explain, previous, next, up, down, backspace, delete, bold, italic, undoStructure, redoStructure
}

@MainActor final class BlockTextView: NSTextView {
  var command: ((ParagraphKey, NSRange) -> Bool)?
  var focusChanged: ((Bool) -> Void)?
  // A lazy stack can create a paragraph before AppKit attaches it. Wait for
  // that event rather than guessing how many run-loop turns layout will take.
  fileprivate var onAttachment: ((BlockTextView, NSWindow) -> Void)?
  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    deliverWhenAttached()
  }

  fileprivate func deliverWhenAttached() {
    guard window != nil, onAttachment != nil else { return }
    // Never change first responder inside a SwiftUI layout pass. If the view
    // was detached meanwhile, its next attachment will schedule delivery.
    DispatchQueue.main.async { [weak self] in
      guard let self, let window, let callback = onAttachment else { return }
      onAttachment = nil
      callback(self, window)
    }
  }
  var correctWhileTyping = true
  var placeholder = ""
  var suffix = "" { didSet { if oldValue != suffix { needsDisplay = true } } }
  private let typingUndo = UndoManager()
  weak var documentEdits: PageEdits?
  override var undoManager: UndoManager? { documentEdits?.manager ?? typingUndo }
  private(set) var correcting = false

  override func becomeFirstResponder() -> Bool {
    let result = super.becomeFirstResponder()
    if result { focusChanged?(true) }
    return result
  }
  override func resignFirstResponder() -> Bool {
    let result = super.resignFirstResponder()
    if result { focusChanged?(false) }
    return result
  }

  // Check the word just completed. Use the Mac dictionary, never an LLM rewrite.
  // Limit replacements to an isolated lowercase word so symbols, links, units,
  // code, marked language input and pasted text retain their exact spelling.
  override func insertText(_ string: Any, replacementRange: NSRange) {
    let typed = (string as? NSAttributedString)?.string ?? (string as? String)
    if correctWhileTyping, !hasMarkedText(),
       let typed, typed.count == 1, " .,!?;:".contains(typed), selectedRange().length == 0,
       (replacementRange.location == NSNotFound || replacementRange == selectedRange()),
       let insertion = Range(selectedRange(), in: self.string),
       insertion.lowerBound == self.string.endIndex || !self.string[insertion.lowerBound].isLetter,
       let correction = Self.correction(atEndOf: String(self.string[..<insertion.lowerBound])) {
      breakUndoCoalescing()
      correcting = true
      super.insertText(correction.word + typed, replacementRange: correction.range)
      correcting = false
      breakUndoCoalescing()
      return
    }
    super.insertText(string, replacementRange: replacementRange)
  }

  static func correction(atEndOf text: String, dictionary: NotebookDictionary? = nil) -> (range: NSRange, word: String)? {
    guard text.last?.isLetter == true, let token = text.suffix(120).split(whereSeparator: \.isWhitespace).last,
          (3...32).contains(token.count), token.allSatisfy({ $0.isLetter && $0.isLowercase }),
          !text.hasPrefix("/"), !text.contains("[["), !text.contains("]("),
          !text.contains("\u{60}"), !text.contains("://"), !text.contains("@") else { return nil }
    let word = String(token)
    guard let corrected = (dictionary ?? .mac).correction(word) else { return nil }
    return (NSRange(location: text.utf16.count - word.utf16.count, length: word.utf16.count), corrected)
  }

  /// Try this Mac's suggestions and a small offline study vocabulary when
  /// the writer's own notes have no matching phrase.
  static func completePartialWord(_ text: String, dictionary: NotebookDictionary? = nil) -> WritingSuggestion? {
    guard let last = text.suffix(100).split(whereSeparator: \.isWhitespace).last, text.last?.isLetter == true,
          (4...32).contains(last.count), last.allSatisfy({ $0.isLetter && $0.isLowercase }),
          !text.hasPrefix("/"), !text.contains("://"), !text.contains("[["), !text.contains("]("),
          !text.contains("\u{60}"), !text.contains("@"),
          let match = (dictionary ?? .mac).completion(String(last)),
          match.hasPrefix(last), match.count > last.count else { return nil }
    return WritingSuggestion(source: text, removing: "", insertion: String(match.dropFirst(last.count)))
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    let menu = super.menu(for: event)
    guard let menu, !hasMarkedText(), selectedRange().length > 0,
          menu.indexOfItem(withTarget: self, andAction: #selector(explainSelection)) < 0 else { return menu }
    let item = NSMenuItem(title: "Explain Selection", action: #selector(explainSelection), keyEquivalent: "")
    item.target = self
    item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
    menu.insertItem(.separator(), at: 0)
    menu.insertItem(item, at: 0)
    return menu
  }

  @objc private func explainSelection() {
    guard !hasMarkedText(), selectedRange().length > 0 else { return }
    _ = command?(.explain, selectedRange())
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
    if window?.firstResponder === self, event.type == .keyDown, modifiers == .command,
       event.keyCode == 36 || event.keyCode == 76, !hasMarkedText() {
      return command?(.finishWriting, selectedRange()) == true
    }
    if event.charactersIgnoringModifiers?.lowercased() == "z", window?.firstResponder === self, !hasMarkedText() {
      if modifiers == .command { return replayEdit(redo: false) }
      if modifiers == [.command, .shift] { return replayEdit(redo: true) }
    }

    if window?.firstResponder === self, !hasMarkedText(),
       event.modifierFlags.intersection([.command, .option, .shift, .control]) == .command,
       let ch = event.charactersIgnoringModifiers?.lowercased(), ch == "b" || ch == "i" {
      return command?(ch == "b" ? .bold : .italic, selectedRange()) == true
    }
    return super.performKeyEquivalent(with: event)
  }

  func replayEdit(redo: Bool) -> Bool {
    breakUndoCoalescing()
    if let documentEdits { return documentEdits.replay(redo: redo) }
    if redo && typingUndo.canRedo { typingUndo.redo(); return true }
    if !redo && typingUndo.canUndo { typingUndo.undo(); return true }
    return command?(redo ? .redoStructure : .undoStructure, selectedRange()) == true
  }

  override func keyDown(with event: NSEvent) {
    let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
    if modifiers == .command, event.keyCode == 36 || event.keyCode == 76, !hasMarkedText(),
       command?(.finishWriting, selectedRange()) == true { return }
    if !hasMarkedText(), event.charactersIgnoringModifiers?.lowercased() == "z",
      modifiers == .command || modifiers == [.command, .shift],
      replayEdit(redo: modifiers.contains(.shift)) { return }

    guard !hasMarkedText(), event.modifierFlags.intersection([.shift, .command, .control, .option]).isEmpty else {
      super.keyDown(with: event); return
    }
    let caret = selectedRange()
    let key: ParagraphKey?
    switch event.keyCode {
    case 48: key = .accept
    case 53: key = .escape
    case 36, 76: key = .enter
    case 123 where caret == NSRange(location: 0, length: 0): key = .previous
    case 124 where caret == NSRange(location: textStorage?.length ?? string.utf16.count, length: 0): key = .next
    case 51 where caret == NSRange(location: 0, length: 0): key = .backspace
    case 117 where caret == NSRange(location: textStorage?.length ?? string.utf16.count, length: 0): key = .delete
    case 125: key = .down
    case 126: key = .up
    default: key = nil
    }
    if let key, command?(key, caret) == true { return }
    super.keyDown(with: event)
  }

  override func draw(_ dirtyRect: NSRect) {
    super.draw(dirtyRect)
    guard !hasMarkedText(), let font else { return }
    let hint = string.isEmpty ? placeholder : suffix
    guard !hint.isEmpty else { return }
    var origin = textContainerOrigin
    if !string.isEmpty {
      guard let window, window.firstResponder === self, selectedRange() == NSRange(location: string.utf16.count, length: 0) else { return }
      let rect = firstRect(forCharacterRange: selectedRange(), actualRange: nil)
      guard !rect.isEmpty || rect.height > 0 else { return }
      origin = convert(window.convertFromScreen(rect), from: nil).origin
      origin.x += 2
    }
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: (textColor ?? .labelColor).withAlphaComponent(0.48)]
    let text = hint as NSString
    guard text.size(withAttributes: attrs).width <= bounds.width - origin.x else { return }
    text.draw(at: origin, withAttributes: attrs)
  }
}

/// The visible paragraph is a real TextKit 2 editor. Markdown markers remain in
/// the source and ghost text is only painted, never entered into undo or saved.
struct NativeParagraph: NSViewRepresentable {
  let text: String
  let font: NSFont
  let color: NSColor
  let placeholder: String
  let label: String
  let caret: ParagraphCaret
  let suffix: String
  let spelling: Bool
  let autocorrect: Bool
  let history: PageEdits
  let edit: (String, NSRange, Bool) -> Void
  let selection: (NSRange, Bool) -> Void
  let focus: (Bool) -> Void
  let command: (ParagraphKey, NSRange) -> Bool

  @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
    var owner: NativeParagraph
    var applying = false
    var pending: UUID?
    var invalidated = false
    var measurement: (width: CGFloat, font: NSFont, source: String, size: CGSize)?
    init(_ owner: NativeParagraph) { self.owner = owner }

    func textDidChange(_ notification: Notification) {
      guard !applying, let view = notification.object as? BlockTextView else { return }
      owner.edit(view.string, view.selectedRange(), view.correcting)
      view.invalidateIntrinsicContentSize()
      view.needsDisplay = true
    }

    func textViewDidChangeSelection(_ notification: Notification) {
      guard !applying, let view = notification.object as? BlockTextView else { return }
      owner.selection(view.selectedRange(), view.hasMarkedText())
      if !view.suffix.isEmpty { view.needsDisplay = true }
    }

    func position(_ request: ParagraphCaret, in view: BlockTextView) {
      guard !invalidated, pending != request.id else { return }
      pending = request.id
      view.onAttachment = { [weak self] view, window in
        guard let self, !invalidated, pending == request.id, !view.hasMarkedText(),
              view.string.utf8.elementsEqual(owner.text.utf8),
              window.firstResponder === view || window.makeFirstResponder(view) else { return }
        let length = view.string.utf16.count
        var range = request.range
        if let point = request.point {
          let local = view.convert(window.convertPoint(fromScreen: point), from: nil)
          range = NSRange(location: min(view.characterIndexForInsertion(at: local), length), length: 0)
        }
        if NSMaxRange(range) > length { range = NSRange(location: length, length: 0) }
        view.setSelectedRange(range)
        owner.selection(range, false)
      }
      view.deliverWhenAttached()
    }
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeNSView(context: Context) -> BlockTextView {
    let view = BlockTextView(usingTextLayoutManager: true)
    view.isEditable = true
    view.isSelectable = true
    view.isRichText = false
    view.importsGraphics = false
    view.drawsBackground = false
    // The document registers an undo delta after the NSTextView delegate
    // delivers a committed change, including changes from macOS text services.
    view.documentEdits = history
    view.allowsUndo = false
    view.usesFontPanel = false
    view.isAutomaticDashSubstitutionEnabled = false
    view.isAutomaticQuoteSubstitutionEnabled = false
    view.isAutomaticTextReplacementEnabled = false
    view.isAutomaticLinkDetectionEnabled = false
    view.inlinePredictionType = .no
    view.isAutomaticTextCompletionEnabled = false
    view.isHorizontallyResizable = false
    view.isVerticallyResizable = false
    view.textContainerInset = .zero
    view.textContainer?.lineFragmentPadding = 0
    view.textContainer?.widthTracksTextView = true
    view.textContainer?.heightTracksTextView = false
    view.textContainer?.containerSize = NSSize(width: 1, height: CGFloat.greatestFiniteMagnitude)
    view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    view.setContentHuggingPriority(.defaultLow, for: .horizontal)
    view.delegate = context.coordinator
    return view
  }

  func updateNSView(_ view: BlockTextView, context: Context) {
    let c = context.coordinator
    c.owner = self
    c.applying = true
    defer { c.applying = false }
    view.command = command
    view.focusChanged = { [weak c] value in
      Task { @MainActor in if let c, !c.invalidated { c.owner.focus(value) } }
    }
    if view.placeholder != placeholder { view.placeholder = placeholder; view.needsDisplay = true }
    if view.suffix != suffix { view.suffix = suffix }
    if view.accessibilityLabel() != label { view.setAccessibilityLabel(label) }
    if view.font != font { view.font = font }
    if view.textColor != color { view.textColor = color; view.insertionPointColor = color }
    if view.isContinuousSpellCheckingEnabled != spelling { view.isContinuousSpellCheckingEnabled = spelling }
    view.correctWhileTyping = autocorrect
    // Only one owner may replace a token. Running AppKit’s delayed correction
    // as well can overwrite the user's next keystroke or change UK spelling.
    if view.isAutomaticSpellingCorrectionEnabled { view.isAutomaticSpellingCorrectionEnabled = false }
    if !view.hasMarkedText(), !view.string.utf8.elementsEqual(text.utf8) {
      view.string = text
      view.invalidateIntrinsicContentSize()
    }
    c.position(caret, in: view)
  }

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: BlockTextView, context: Context) -> CGSize? {
    guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
    if let cached = context.coordinator.measurement, cached.width == width,
       cached.font == font, cached.source.utf8.elementsEqual(text.utf8) {
      return cached.size
    }
    let lineHeight = ceil(font.ascender - font.descender + font.leading)
    let measurement = (text.isEmpty ? " " : text) as NSString
    let rect = measurement.boundingRect(with: NSSize(width: max(1, width - 1), height: .greatestFiniteMagnitude),
                                        options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font])
    let measured = NSSize(width: width, height: max(lineHeight, ceil(rect.height)) + 3)
    context.coordinator.measurement = (width, font, text, measured)
    return measured
  }

  static func dismantleNSView(_ view: BlockTextView, coordinator: Coordinator) {
    coordinator.invalidated = true
    view.delegate = nil
    view.command = nil
    view.focusChanged = nil
    view.onAttachment = nil
    view.documentEdits = nil
  }
}
