import SwiftUI

struct TaskNotesView: View {
  struct Row: Identifiable {
    let id: URL
    let title: String
    let due: String
    let running: Bool
    let canTrack: Bool
    let sampledAt: Date
    let seconds: TimeInterval
    let revision: Int
  }
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @State private var day = Date.now
  @State private var name = ""
  @State private var rows: [Row] = []
  @State private var allDates = false
  @State private var loading = true
  @State private var problem: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("TaskNotes", systemImage: "timer").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      DatePicker("Due date", selection: $day, displayedComponents: .date)
      HStack {
        TextField("New task name", text: $name).onSubmit(create)
        Button("Create task", action: create).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
      }
      Toggle("Show all dates", isOn: $allDates)
      if let problem { Text(problem).font(.callout).foregroundStyle(.secondary) }
      let selectedDate = TaskNoteRecord.day(day)
      let visible = rows.filter { allDates || $0.due == selectedDate }
      if loading { ProgressView("Reading task notes…") }
      else if visible.isEmpty {
        ContentUnavailableView("No tasks due", systemImage: "checklist", description: Text("Create a task above or choose another day."))
      } else {
        List(visible) { row in
          HStack {
            VStack(alignment: .leading) {
              Button(row.title) { dismiss(); session.openLinkedPage(row.id) }.buttonStyle(.link)
              Text(row.due.isEmpty ? "No due date" : row.due).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: row.running ? 1 : 3600)) { clock in
              let elapsed = row.seconds + (row.running ? max(0, clock.date.timeIntervalSince(row.sampledAt)) : 0)
              Text(Duration.seconds(Int64(elapsed)).formatted(.time(pattern: .hourMinuteSecond)))
                .monospacedDigit().accessibilityLabel("Tracked time")
            }
            Button(row.running ? "Stop timer" : "Start timer") { toggle(row) }.disabled(!row.canTrack)
          }
        }
      }
      Spacer(minLength: 0)
    }.padding(20).frame(minWidth: 510, idealWidth: 570, minHeight: 350)
    .task(id: session.catalogRevision) {
      guard let vault = session.vault else { return }
      let pages = session.catalog.notes, open = session.note, draft = session.text
      let job = Task.detached(priority: .utility) {
        var found: [Row] = []
        for page in pages {
          if Task.isCancelled { break }
          autoreleasepool {
            guard let text = page.url == open ? draft : (try? NoteFiles.read(page.url, in: vault).0),
                  let task = TaskNoteRecord(text) else { return }
            let sampled = Date.now
            found.append(Row(id: page.url, title: page.title, due: task.due, running: task.running,
                             canTrack: task.canTrack, sampledAt: sampled, seconds: task.elapsed(at: sampled), revision: text.hashValue))
          }
        }
        return found
      }
      let found = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
      guard !Task.isCancelled else { return }
      rows = found; loading = false
    }
  }

  private func create() {
    guard let vault = session.vault else { return }
    do {
      _ = try TaskNoteRecord.create(title: name, due: day, vault: vault)
      name = ""; problem = nil; session.reload()
    } catch { problem = error.localizedDescription }
  }

  private func toggle(_ row: Row) {
    guard let vault = session.vault else { return }
    do {
      if row.id == session.note {
        let draft = session.text
        guard draft.hashValue == row.revision, let record = TaskNoteRecord(draft) else { throw NoteFileError.changed }
        let updated = try record.togglingTimer(in: draft)
        guard session.applyArrangement(note: row.id, expected: draft, replacement: updated, undo: nil), session.save() else {
          throw NoteFileError.changed
        }
      } else {
        let (text, bytes) = try NoteFiles.read(row.id, in: vault)
        guard text.hashValue == row.revision, let record = TaskNoteRecord(text) else { throw NoteFileError.changed }
        _ = try NoteFiles.save(row.id, in: vault, text: record.togglingTimer(in: text), expected: bytes)
      }
      problem = nil; session.reload()
    } catch { problem = error.localizedDescription; session.reload() }
  }
}
