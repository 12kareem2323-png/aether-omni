import CryptoKit
import SwiftUI

struct VaultTaskItem: Identifiable, Sendable {
  struct ID: Hashable, Sendable { let note: URL; let offset: Int }
  let id: ID
  let raw: String
  let title: String
  let path: String
  let checked: Bool
  let due: String?
  let checkDate: Bool
  private let mark: Int
  private let digest: [UInt8]

  enum Schedule: String, CaseIterable {
    case all = "All", today = "Due by today", dated = "Scheduled"
  }

  func matches(_ filter: Schedule, today: String) -> Bool {
    switch filter {
    case .all: true
    case .today: due.map { $0 <= today } ?? false
    case .dated: due != nil
    }
  }

  func dueLabel(today: String) -> String? {
    if checkDate { return "Check date" }
    guard let due else { return nil }
    if checked { return due }
    if due == today { return "Due today" }
    return due < today ? "Overdue · " + due : "Due " + due
  }

  private static func fingerprint(_ source: String) -> [UInt8] {
    Array(SHA256.hash(data: Data(source.utf8)))
  }

  func validate(_ source: String) throws {
    // An insertion can leave an identical task at the old offset. Check the
    // snapshot before mutating so a stale row never ticks the wrong line.
    guard Self.fingerprint(source) == digest else { throw NoteFileError.changed }
  }

  static func scan(in vault: URL, notes: [NoteFile], current: URL?, draft: String) -> [Self] {
    var results: [Self] = []
    for page in notes {
      if Task.isCancelled { break }
      autoreleasepool {
        guard let source = page.url == current ? draft : (try? NoteFiles.read(page.url, in: vault).0),
              source.contains("[") else { return }
        let path = page.url.pathComponents.dropFirst(vault.pathComponents.count).joined(separator: "/")
        let entries = checklistEntries(source: source)
        guard !entries.isEmpty else { return }
        let digest = fingerprint(source)
        for entry in entries {
          if Task.isCancelled { return }
          results.append(Self(id: ID(note: page.url, offset: Int(entry.lineUtf16)), raw: entry.raw,
            title: entry.title, path: path, checked: entry.checked,
            due: entry.dueIso, checkDate: entry.checkDate, mark: Int(entry.markUtf16), digest: digest))
        }
      }
    }
    return results
  }

  func toggled(in source: String) throws -> String {
    try validate(source)
    let text = source as NSString
    let range = NSRange(location: id.offset, length: raw.utf16.count)
    guard NSMaxRange(range) <= text.length, text.substring(with: range).utf8.elementsEqual(raw.utf8),
          range.contains(mark), checked ? [88, 120].contains(text.character(at: mark)) : text.character(at: mark) == 32
    else { throw NoteFileError.changed }
    return text.replacingCharacters(in: NSRange(location: mark, length: 1), with: checked ? " " : "x")
  }
}

struct VaultTasks: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @State private var rows: [VaultTaskItem] = []
  @State private var query = ""
  @State private var completed = false
  @State private var schedule = VaultTaskItem.Schedule.all
  @State private var today = TaskNoteRecord.day(.now)
  @Environment(\.noteTheme) private var theme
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
      HStack {
        Picker("Deadline", selection: $schedule) {
          ForEach(VaultTaskItem.Schedule.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 305)
        Spacer()
        Toggle("Include completed", isOn: $completed)
      }
      .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
        today = TaskNoteRecord.day(.now)
      }
      if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
      let matches = rows.filter {
        (completed || !$0.checked) && $0.matches(schedule, today: today) &&
          (query.isEmpty || $0.raw.localizedCaseInsensitiveContains(query) || $0.path.localizedCaseInsensitiveContains(query))
      }
      if loading { ProgressView("Reading checklists…").frame(maxWidth: .infinity, maxHeight: .infinity) }
      else if matches.isEmpty {
        ContentUnavailableView(schedule == .today ? "Nothing due" : "No matching tasks", systemImage: "checklist",
                               description: Text("Change the filter or add a checklist in a note."))
      }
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
            if let label = row.dueLabel(today: today) {
              let warning = row.checkDate || (!row.checked && (row.due ?? today) < today)
              Label(label, systemImage: row.checkDate ? "exclamationmark.triangle" : "calendar")
                .font(.caption.weight(.medium)).monospacedDigit()
                .foregroundStyle(warning ? Color.orange : StudioLook(preset: theme).accent)
                .help(row.checkDate ? "Use one final date like [due:: 2027-04-20]." : (row.due ?? label))
            }
            Button("Open task in note", systemImage: "arrow.up.right") { open(row) }
              .buttonStyle(.borderless).labelStyle(.iconOnly)
          }.padding(.vertical, 3)
        }.listStyle(.plain)
      }
      Label("End a task with [due:: YYYY-MM-DD] or 📅 YYYY-MM-DD.", systemImage: "info.circle")
        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
    }.padding(18).frame(minWidth: 510, idealWidth: 630, minHeight: 360, idealHeight: 480)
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

  private func open(_ item: VaultTaskItem) {
    guard session.save() else { problem = session.error; return }
    session.openLinkedPage(item.id.note)
    do {
      guard session.note == item.id.note else { throw NoteFileError.changed }
      try item.validate(session.text)
      session.searchReveal = .init(note: item.id.note, offset: item.id.offset)
      dismiss()
    } catch {
      problem = "This checklist changed. Choose the task again."
      generation += 1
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

