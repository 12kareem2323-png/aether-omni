import SwiftUI

struct VaultTaskItem: Identifiable, Sendable {
  struct ID: Hashable, Sendable { let note: URL; let offset: Int }
  let id: ID
  let raw: String
  let title: String
  let path: String
  let checked: Bool

  static func scan(in vault: URL, notes: [NoteFile], current: URL?, draft: String) -> [Self] {
    var results: [Self] = []
    for page in notes {
      if Task.isCancelled { break }
      autoreleasepool {
        guard let source = page.url == current ? draft : (try? NoteFiles.read(page.url, in: vault).0),
              source.contains("[") else { return }
        let path = page.url.pathComponents.dropFirst(vault.pathComponents.count).joined(separator: "/")
        for line in MarkdownBlock.parse(source) where !line.isCode {
          guard let m = line.source.firstMatch(of: /^\s*[-+*]\s+\[([xX ])\]\s+(.+)$/) else { continue }
          results.append(Self(id: ID(note: page.url, offset: line.id), raw: line.source,
            title: String(m.output.2), path: path, checked: m.output.1 != " "))
        }
      }
    }
    return results
  }

  func toggled(in source: String) throws -> String {
    let text = source as NSString
    let range = NSRange(location: id.offset, length: raw.utf16.count)
    guard NSMaxRange(range) <= text.length, text.substring(with: range) == raw,
          let mark = raw.firstMatch(of: /^\s*[-+*]\s+\[([xX ])\]/)?.range,
          let open = raw[mark].lastIndex(of: "[")
    else { throw NoteFileError.changed }
    let index = raw.index(after: open)
    let offset = raw[..<index].utf16.count + id.offset
    return text.replacingCharacters(in: NSRange(location: offset, length: 1), with: checked ? " " : "x")
  }
}

struct VaultTasks: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @State private var rows: [VaultTaskItem] = []
  @State private var query = ""
  @State private var completed = false
  @State private var loading = true
  @State private var generation = 0
  @State private var problem: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Vault tasks", systemImage: "checklist").font(.title2.bold())
        Spacer()
        Button("Refresh", systemImage: "arrow.clockwise") { generation += 1 }
          .labelStyle(.iconOnly)
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      TextField("Search task or note", text: $query).textFieldStyle(.roundedBorder)
      Toggle("Include completed", isOn: $completed)
      if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
      let matches = rows.filter {
        (completed || !$0.checked) && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.path.localizedCaseInsensitiveContains(query))
      }
      if loading { ProgressView("Reading checklists…").frame(maxWidth: .infinity, maxHeight: .infinity) }
      else if matches.isEmpty { ContentUnavailableView("No matching tasks", systemImage: "checklist") }
      else {
        List(matches) { row in
          HStack(spacing: 10) {
            Toggle(row.title, isOn: Binding(get: { row.checked }, set: { _ in toggle(row) }))
              .toggleStyle(.checkbox).labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
              Text(verbatim: row.title).strikethrough(row.checked)
              Text(verbatim: row.path).lineLimit(1).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open note", systemImage: "arrow.up.right") { dismiss(); session.openLinkedPage(row.id.note) }
              .buttonStyle(.borderless).labelStyle(.iconOnly)
          }.padding(.vertical, 3)
        }.listStyle(.plain)
      }
    }.padding(18).frame(minWidth: 460, idealWidth: 580, minHeight: 360, idealHeight: 460)
    .task(id: generation) {
      guard let vault = session.vault else { loading = false; return }
      let pages = session.catalog.notes, current = session.note, draft = session.text
      loading = true
      let worker = Task.detached(priority: .utility) { VaultTaskItem.scan(in: vault, notes: pages, current: current, draft: draft) }
      let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
      guard !Task.isCancelled else { return }
      rows = result
      loading = false
    }
  }

  private func toggle(_ item: VaultTaskItem) {
    guard let vault = session.vault else { return }
    do {
      if item.id.note == session.note {
        let existing = session.text
        let changed = try item.toggled(in: existing)
        guard session.applyArrangement(note: item.id.note, expected: existing, replacement: changed, undo: nil),
              session.save() else { throw NoteFileError.changed }
      } else {
        let (text, base) = try NoteFiles.read(item.id.note, in: vault)
        _ = try NoteFiles.save(item.id.note, in: vault, text: item.toggled(in: text), expected: base)
        session.reload()
      }
      problem = nil
    } catch { problem = error.localizedDescription }
    generation += 1
  }
}

