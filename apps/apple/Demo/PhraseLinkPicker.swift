import SwiftUI

/// Keep a copy of exactly the text the user saw when opening the picker.
/// Revalidate it after the asynchronous search or a filesystem refresh.
struct LinkPhrase: Identifiable {
  let id = UUID()
  let revision: UInt64
  let offset: Int
  let source: String
  let range: NSRange
  let phrase: String

  init?(source: String, selection: NSRange, offset: Int, revision: UInt64) {
    guard selection.length > 0, let span = FormattingSpan(source, selection: selection),
          let selected = Range(span.range, in: source) else { return nil }
    let phrase = String(source[selected])
    let before = source[..<selected.lowerBound]
    guard !phrase.contains(where: { "[]|\u{60}\\".contains($0) || $0.isNewline }),
          before.last != "!", before.last != "\\", !source[selected.upperBound...].hasPrefix("]"),
          !Self.isProtected(before) else { return nil }
    self.revision = revision
    self.offset = offset
    self.source = source
    self.range = span.range
    self.phrase = phrase
  }

  // Do not put a second link inside inline code, another link or a URL.
  private static func isProtected(_ prefix: Substring) -> Bool {
    guard prefix.contains(where: { "[\u{60}:".contains($0) }) else { return false }
    var code: Int?, brackets = 0, address = 0
    var cursor = prefix.startIndex
    var previous: Character?
    while cursor < prefix.endIndex {
      let character = prefix[cursor]
      cursor = prefix.index(after: cursor)
      if character == "\\", code == nil, cursor < prefix.endIndex {
        cursor = prefix.index(after: cursor)
        previous = nil
        continue
      }
      if character == "\u{60}" {
        var ticks = 1
        while cursor < prefix.endIndex && prefix[cursor] == character {
          ticks += 1
          cursor = prefix.index(after: cursor)
        }
        if code == ticks { code = nil } else if code == nil { code = ticks }
      } else if code == nil {
        if character == "[" { brackets += 1 }
        if character == "]" { brackets = max(0, brackets - 1) }
        if character == "(" && (previous == "]" || address > 0) { address += 1 }
        if character == ")" { address = max(0, address - 1) }
      }
      previous = character
    }
    return code != nil || brackets > 0 || address > 0 ||
      String(prefix.reversed().prefix(while: { !$0.isWhitespace }).reversed()).contains("://")
  }

  func linking(to target: NoteFile, from note: URL, in index: WikiLinkIndex,
               current: String, revision: UInt64) -> FormatEdit? {
    guard self.revision == revision, source.utf8.elementsEqual(current.utf8),
          note != target.url, let selected = Range(range, in: source) else { return nil }
    let markup = WikiCompletion.link(to: target, from: note, in: index, label: phrase)
    guard index.resolveGenerated(markup, from: note) == target.url else { return nil }
    let result = source.replacingCharacters(in: selected, with: markup)
    let caret = NSRange(location: range.location + markup.utf16.count, length: 0)
    guard Range(caret, in: result) != nil else { return nil }
    return FormatEdit(source: result, selection: caret)
  }
}

struct PhraseLinkPicker: View {
  @ObservedObject var session: NotesSession
  let note: URL
  let request: LinkPhrase
  let link: (NoteFile) -> Bool
  @State private var query = ""
  @State private var selected = 0
  @State private var changed = false
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let look = session.vaultStyle.look
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Link to a note", systemImage: "link")
          .font(.system(size: 19, weight: .bold, design: look.design))
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Text("“\(request.phrase)”").lineLimit(2).font(.body.weight(.medium))
        .foregroundStyle(look.accent).accessibilityLabel("Selected words, \(request.phrase)")
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Find a note by title or folder", text: $query)
          .textFieldStyle(.plain).focused($focused)
          .onSubmit { session.pickPage.send(.phrase) }
          .onKeyPress(.upArrow) { selected = max(0, selected - 1); return .handled }
          .onKeyPress(.downArrow) { selected += 1; return .handled }
      }.padding(12).modifier(StudioSurface(radius: 14, tint: look.accent))
      if changed || request.revision != session.textRevision {
        Label("This text or its destination has changed. Select the words again.", systemImage: "arrow.triangle.2.circlepath")
          .font(.callout).fixedSize(horizontal: false, vertical: true)
      } else {
        PageFinder(session: session, query: query, compact: true, selected: $selected, excluding: note) { page in
          if link(page) { dismiss() } else { changed = true }
        }
      }
      Spacer(minLength: 0)
      Text("The words stay in your sentence. The link also appears in the Vault Map.")
        .foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
    }.padding(20).frame(width: 414, height: 435)
      .background { WorkspaceBackdrop() }
      .onAppear { focused = true }
  }
}
