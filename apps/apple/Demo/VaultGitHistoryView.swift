import SwiftUI

struct VaultGitHistoryView: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @State private var message = ""
  @State private var rows: [VaultGitRevision] = []
  @State private var preview: Preview?
  @State private var confirmRestore = false
  @State private var busy = false
  @State private var status = ""
  @State private var refreshID = 0

  private struct Preview {
    let note: URL
    let revision: VaultGitRevision
    let previous: String
    let expected: Data
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Git history", systemImage: "clock.arrow.circlepath").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      HStack {
        TextField("Snapshot name (optional)", text: $message)
          .textFieldStyle(.roundedBorder).onSubmit { snapshot() }
        Button("Snapshot vault") { snapshot() }
          .disabled(busy || session.vault == nil)
      }
      Text("Snapshots save Markdown notes in this vault to a local Git history on this Mac.")
        .font(.caption).foregroundStyle(.secondary)
      Divider()
      if let preview {
        HStack {
          Button("Back to versions", systemImage: "chevron.left") { self.preview = nil }
          Spacer()
          Button("Restore this version") { confirmRestore = true }
            .disabled(busy || preview.expected == Data(preview.previous.utf8))
        }
        Text(verbatim: preview.revision.message).font(.headline)
        ScrollView { Text(verbatim: preview.previous.isEmpty ? "(Empty note)" : String(preview.previous.prefix(12_000)))
          .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
        if preview.previous.utf8.count > 12_000 && preview.previous.count > 12_000 {
          Text("Preview shows the first 12,000 characters. Restore uses the full version.").font(.caption)
        }
      } else {
        Text(session.note?.lastPathComponent ?? "Vault snapshots").font(.headline)
        if rows.isEmpty && !busy {
          ContentUnavailableView("No snapshots yet", systemImage: "clock",
            description: Text(session.note == nil ? "Save a snapshot to start a local history." :
              "Save a snapshot to keep the current version of this note."))
        } else {
          List(rows) { row in
            HStack {
              VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: row.message)
                Text(row.date.formatted(date: .abbreviated, time: .standard)).font(.caption).foregroundStyle(.secondary)
              }
              Spacer()
              if session.note != nil { Button("Preview") { loadPreview(row) }.disabled(busy) }
            }.padding(.vertical, 3)
          }.listStyle(.plain)
        }
      }
      HStack {
        if busy { ProgressView().controlSize(.small) }
        Text(verbatim: status).font(.callout).textSelection(.enabled)
      }
    }
    .padding(18).frame(minWidth: 480, idealWidth: 570, minHeight: 390, idealHeight: 490)
    .interactiveDismissDisabled(busy)
    .task(id: refreshID) { await refresh() }
    .onChange(of: session.note) { _, _ in preview = nil; refreshID += 1 }
    .alert("Restore this version?", isPresented: $confirmRestore) {
      Button("Cancel", role: .cancel) {}
      Button("Restore version") { if let preview { restore(preview) } }
    } message: {
      Text("Aether will save the current note in Git history before replacing it with the selected version.")
    }
  }

  private func refresh() async {
    guard let vault = session.vault else { return }
    let note = session.note
    do {
      let result = try await Task.detached(priority: .utility) { try VaultGitHistory(vault: vault).revisions(for: note) }.value
      guard !Task.isCancelled, vault == session.vault, note == session.note else { return }
      rows = result
    } catch { if !Task.isCancelled { status = error.localizedDescription } }
  }

  private func snapshot() {
    guard !busy, let vault = session.vault else { return }
    guard session.save() else { status = session.error ?? "Save this note before taking a snapshot."; return }
    busy = true
    preview = nil
    status = "Saving vault snapshot…"
    let subject = message
    Task {
      defer { busy = false }
      do {
        let result = try await Task.detached(priority: .utility) { try VaultGitHistory(vault: vault).snapshot(message: subject) }.value
        message = ""
        status = result.changed ? "Snapshot saved." : "Your notes already match the latest snapshot."
        await refresh()
      } catch { status = error.localizedDescription }
    }
  }

  private func loadPreview(_ revision: VaultGitRevision) {
    guard !busy, let vault = session.vault, let note = session.note else { return }
    guard session.save() else { status = session.error ?? "Save the current note first."; return }
    let expected = Data(session.text.utf8)
    busy = true
    status = ""
    Task {
      defer { busy = false }
      do {
        let previous = try await Task.detached(priority: .utility) {
          try VaultGitHistory(vault: vault).text(at: revision.id, note: note)
        }.value
        guard session.note == note else { return }
        preview = Preview(note: note, revision: revision, previous: previous, expected: expected)
        if Data(previous.utf8) == expected { status = "This version matches the current note." }
      } catch { status = error.localizedDescription }
    }
  }

  private func restore(_ selected: Preview) {
    guard !busy, let vault = session.vault, session.note == selected.note,
          Data(session.text.utf8) == selected.expected else {
      status = "This note changed. Preview the version again before restoring."
      return
    }
    busy = true
    status = "Saving the current note and restoring the selected version…"
    Task {
      defer { busy = false }
      do {
        try await Task.detached(priority: .utility) {
          try VaultGitHistory(vault: vault).restore(note: selected.note, revision: selected.revision.id, expected: selected.expected)
        }.value
        if session.vault == vault, session.note == selected.note { session.refresh() }
        preview = nil
        status = "Version restored. The previous note is in Git history."
        await refresh()
      } catch { status = error.localizedDescription }
    }
  }
}
