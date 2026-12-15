import SwiftUI

/// Search a snapshot of the open Markdown body, including edits which
/// have not reached the disk index. Positions are TextKit UTF-16 units.
struct NoteFindQuery: Equatable, Sendable {
  let text: String
  let revision: UInt64
  var matchCase = false
  var wholeWords = false

  struct Match: Equatable, Sendable {
    let block: Int
    let range: NSRange
    let revision: UInt64

    func inPage(_ page: PageSnapshot, revision: UInt64) -> MarkdownBlock? {
      guard revision == self.revision, let row = page.row(at: block),
            Range(range, in: row.source) != nil else { return nil }
      return row
    }
  }

  struct Results: Sendable {
    let query: NoteFindQuery
    var hits: [Match] = []
    var clipped = false

    func stepping(from position: Int, by delta: Int) -> Int {
      let n = hits.count
      guard n != 0 else { return 0 }
      return ((position % n) + (delta % n) + n) % n
    }
  }

  func matches(in rows: [MarkdownBlock], limit: Int = 5000) -> Results {
    var result = Results(query: self)
    guard !text.isEmpty, limit > 0, !text.contains(where: \.isNewline) else { return result }
    let options: String.CompareOptions = matchCase ? [] : [.caseInsensitive, .diacriticInsensitive]
    func word(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
    for row in rows {
      if Task.isCancelled { break }
      guard !row.source.isEmpty else { continue }
      let s = row.source
      var start = s.startIndex
      while start < s.endIndex, let match = s.range(of: text, options: options, range: start..<s.endIndex) {
        if Task.isCancelled || match.isEmpty { break }
        start = match.upperBound
        let offsets = NSRange(match, in: s)
        // Folded matches can fall in the middle of an emoji or a composed letter.
        guard Range(offsets, in: s) != nil else { continue }
        if wholeWords {
          if match.lowerBound > s.startIndex && word(s[s.index(before: match.lowerBound)]) { continue }
          if match.upperBound < s.endIndex && word(s[match.upperBound]) { continue }
        }
        if result.hits.count == limit { result.clipped = true; return result }
        result.hits.append(Match(block: row.id, range: offsets, revision: revision))
      }
    }
    return result
  }
}

struct NoteFindStrip: View {
  @ObservedObject var session: NotesSession
  @Binding var query: String
  let request: UUID
  @Binding var hit: NoteFindQuery.Match?
  let select: (NoteFindQuery.Match) -> Void
  let close: () -> Void
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @State private var matchCase = false
  @State private var wholeWords = false
  @State private var position = 0
  @State private var results: NoteFindQuery.Results?
  @FocusState private var focused: Bool

  private var key: NoteFindQuery {
    .init(text: query, revision: session.textRevision, matchCase: matchCase, wholeWords: wholeWords)
  }
  private var valid: NoteFindQuery.Results? { results?.query == key ? results : nil }
  private var current: NoteFindQuery.Match? {
    guard let valid, valid.hits.indices.contains(position) else { return nil }
    return valid.hits[position]
  }
  private var counter: String {
    if query.isEmpty { return "" }
    guard let valid else { return "…" }
    if valid.hits.isEmpty { return "0" }
    return "\(position + 1)/\(valid.hits.count)" + (valid.clipped ? "+" : "")
  }

  var body: some View {
    VStack(spacing: 6) {
      HStack(spacing: 5) {
        Menu {
          Toggle("Match case", isOn: $matchCase)
          Toggle("Whole words", isOn: $wholeWords)
        } label: {
          Image(systemName: matchCase || wholeWords ? "line.3.horizontal.decrease.circle.fill" : "magnifyingglass")
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
          .accessibilityLabel("Find options").help("Match case or whole words")
        TextField("Find in note", text: $query)
          .textFieldStyle(.plain).font(.body).focused($focused)
          .onSubmit { step(1) }
          .onKeyPress(keys: [.return]) { press in
            if press.modifiers.contains(.shift) { step(-1); return .handled }
            return .ignored
          }
        Text(counter)
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary).fixedSize()
          .accessibilityLabel(counter == "0" ? "No matches" : counter)
          .help(results?.clipped == true ? "Showing the first 5,000 matches" : "Current match")
        Button("Previous match", systemImage: "chevron.up") { step(-1) }
          .keyboardShortcut("g", modifiers: [.shift, .command])
          .help("Previous match (⇧⌘G)").disabled(current == nil)
        Button("Next match", systemImage: "chevron.down") { step(1) }
          .keyboardShortcut("g").help("Next match (⌘G)").disabled(current == nil)
        Button("Close find", systemImage: "xmark.circle.fill", action: close)
          .help("Close (Esc)").foregroundStyle(.secondary)
      }
      .labelStyle(.iconOnly).buttonStyle(.borderless).controlSize(.small)
      .frame(minHeight: 25)
      if let match = current, let block = match.inPage(session.pageSnapshot, revision: session.textRevision),
         let range = Range(match.range, in: block.source) {
        HStack(spacing: 5) {
          excerpt(block.source, range: range)
            .font(.callout).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
          if !block.isCode && block.generatedReference == nil && !block.source.hasPrefix("![") &&
             match.range.location >= WritingLine(block.source).prefix.utf16.count {
            Button("Select", systemImage: "text.cursor") {
              // A registered key equivalent can outlive its visual label.
              // Read the binding at activation, not the row captured at construction.
              if let hit, hit.revision == session.textRevision { select(hit) }
            }
              .font(.callout).buttonStyle(.borderless).fixedSize()
              .keyboardShortcut(.return, modifiers: .command)
              .help("Select this match in the editor (⌘Return)")
          }
        }.transition(reduceMotion ? .identity : .opacity)
      } else if !query.isEmpty, valid?.hits.isEmpty == true {
        Text("No matches in this note").font(.callout).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .task(id: request) {
      // The toolbar is mounted in a scroll view inset. Wait until it is in
      // the focus chain before asking AppKit to leave the insert palette.
      await Task.yield()
      guard !Task.isCancelled else { return }
      focused = true
    }
    .onExitCommand(perform: close)
    .task(id: key) {
      let search = key
      hit = nil
      position = 0
      guard !search.text.isEmpty else { results = nil; return }
      do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
      let rows = session.pageSnapshot.rows
      let worker = Task.detached(priority: .userInitiated) { search.matches(in: rows) }
      let next = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
      guard !Task.isCancelled, key == search else { return }
      results = next
      hit = next.hits.first
    }
  }

  private func step(_ amount: Int) {
    guard let valid, !valid.hits.isEmpty else { return }
    position = valid.stepping(from: position, by: amount)
    hit = valid.hits[position]
  }

  private func excerpt(_ line: String, range: Range<String.Index>) -> Text {
    let left = line[..<range.lowerBound].suffix(10)
    let right = line[range.upperBound...].prefix(60)
    var found = AttributedString(line[range].prefix(64))
    found.backgroundColor = session.vaultStyle.effectiveAccent.opacity(0.32)
    found.font = .callout.bold()
    let prefix = left.startIndex == line.startIndex ? "" : "…"
    return Text(AttributedString(prefix + left) + found + AttributedString(right))
  }
}
