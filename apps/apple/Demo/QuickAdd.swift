import SwiftUI

enum QuickEntry: String, CaseIterable {
  case timestamp = "Log", idea = "Idea", todo = "Task", question = "Question"

  var template: String {
    switch self {
    case .timestamp: "- {{date}} {{time}} · "
    case .idea: "- "
    case .todo: "- [ ] "
    case .question: "> [!question] "
    }
  }

  func render(_ input: String, now: Date = .now) -> String? {
    let sentence = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !sentence.isEmpty, !sentence.contains(where: \.isNewline) else { return nil }
    return VaultTemplate.render(template, title: "", now: now) + sentence
  }

  static func append(_ line: String, to source: String) -> (text: String, offset: Int) {
    let newline = source.first(where: \.isNewline).map(String.init) ?? "\n"
    var output = source
    if !output.isEmpty && output.last?.isNewline != true { output += newline }
    let start = output.utf16.count
    return (output + line + newline, start)
  }
}

extension NotesSession {
  /// Open the destination through the regular save guard. The normal Undo
  /// stack and external edit check apply to captures too.
  func quickAdd(_ line: String, to url: URL, undo: UndoManager?) -> Bool {
    guard !line.isEmpty, !line.contains(where: \.isNewline), indexedNote(url) != nil else { return false }
    openLinkedPage(url)
    guard note == url, !isDirty, externalRevision == nil else { return false }
    let start = text
    let entry = QuickEntry.append(line, to: start)
    guard applyArrangement(note: url, expected: start, replacement: entry.text,
                           undo: undo, actionName: "Quick Add") else { return false }
    // A failed save keeps the pending edit in the editor and presents the
    // normal conflict tools. Do not invite the student to insert it twice.
    searchReveal = SearchReveal(note: url, offset: entry.offset)
    _ = save()
    return true
  }
}

struct QuickAddSheet: View {
  @ObservedObject var session: NotesSession
  let history: UndoManager?
  @Environment(\.dismiss) private var dismiss
  @State private var when = Date()
  @State private var query = ""
  @State private var input = ""
  @State private var resolvedQuery: String?
  @State private var submitted = false
  @State private var results: [NoteFile] = []
  @State private var target: URL?
  @State private var failure: String?
  @AppStorage("AetherNotes.quickKind") private var kind = QuickEntry.timestamp
  @FocusState private var typing: Bool

  // The keyboard equivalent can outlive a particular rendering of the sheet.
  // Resolve both values at invocation, just as for a click, and only commit
  // once the results correspond to what is actually in the search field.
  private func addEntry() {
    guard !submitted, query.isEmpty || resolvedQuery == query,
          let target, session.indexedNote(target) != nil,
          query.isEmpty || results.contains(where: { $0.url == target }),
          let row = kind.render(input, now: when) else { return }
    submitted = true
    if session.quickAdd(row, to: target, undo: history) { dismiss() }
    else {
      submitted = false
      failure = "Couldn’t add this entry. Check the destination."
    }
  }

  var body: some View {
    let look = session.vaultStyle.look
    let waiting = !query.isEmpty && resolvedQuery != query
    let choice = waiting ? nil : target.flatMap { session.indexedNote($0) }
    let row = kind.render(input, now: when)
    VStack(alignment: .leading, spacing: 13) {
      HStack {
        Label("Quick Add", systemImage: "text.badge.plus").font(.title2.bold())
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Picker("Entry", selection: $kind) {
        ForEach(QuickEntry.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
      }.pickerStyle(.segmented).labelsHidden()
      TextField("What do you want to remember?", text: $input)
        .focused($typing).font(.title3).textFieldStyle(.plain)
        .padding(12).background(look.paper, in: look.tile(12))
      if let row {
        Text(verbatim: row).lineLimit(2).font(.callout).foregroundStyle(.secondary)
      } else if input.contains(where: \.isNewline) {
        Text("Enter one line at a time.").foregroundStyle(.secondary)
      }
      HStack {
        Text("Add to").fontWeight(.semibold)
        Text(waiting ? "Searching…" : choice.map(session.relativePath) ?? "Select a note").lineLimit(1).truncationMode(.middle)
      }
      TextField("Search by note or folder", text: $query)
      ScrollView {
        LazyVStack(spacing: 3) {
          ForEach(results) { item in
            Button { target = item.url; typing = true } label: {
              HStack(spacing: 10) {
                EmblemMark(icon: session.emblems[item.url], fallback: "doc.text", look: look)
                Text(item.title).lineLimit(1)
                Spacer()
                Text(session.relativePath(item)).lineLimit(1).truncationMode(.middle)
                  .font(.caption).foregroundStyle(.secondary)
                if target == item.url { Image(systemName: "checkmark.circle.fill").foregroundStyle(look.accent) }
              }
              .padding(8).contentShape(Rectangle())
              .background(look.accent.opacity(target == item.url ? 0.14 : 0), in: look.tile(9))
            }.buttonStyle(.plain).accessibilityAddTraits(target == item.url ? .isSelected : [])
          }
          if results.isEmpty { Text("No matching notes").foregroundStyle(.secondary).padding() }
        }
      }.frame(minHeight: 80, maxHeight: 144)
      HStack {
        Text(failure ?? "Appends one line at the end of the note.").font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button("Add and open", action: addEntry)
          .keyboardShortcut(.defaultAction).disabled(choice == nil || row == nil || submitted)
      }
    }
    .padding(20).frame(width: 490)
    .onAppear { target = session.note ?? session.recentNotes.first?.url ?? session.catalog.notes.first?.url; typing = true }
    .task(id: query) {
      var options = await session.matchPages(query, limit: 48)
      guard !Task.isCancelled else { return }
      if query.isEmpty {
        let recent = session.recentNotes
        let seen = Set(recent.map(\.url))
        options = recent + options.filter { !seen.contains($0.url) }
      }
      if !query.isEmpty && !options.contains(where: { $0.url == target }) {
        target = options.first?.url
      }
      results = options
      resolvedQuery = query
    }
  }
}
