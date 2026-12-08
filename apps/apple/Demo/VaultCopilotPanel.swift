import SwiftUI

struct VaultCopilotPanel: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @FocusState private var focused: Bool
  @State private var question = ""
  @State private var asked: String?
  @State private var matches = VaultCopilotMatches()
  @State private var answers: [VaultCopilotPassage] = []
  @State private var work: Task<Void, Never>?
  @State private var activity = ""
  @State private var notice: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Vault Copilot", systemImage: "sparkles").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      HStack {
        TextField("Ask about your notes", text: $question)
          .textFieldStyle(.roundedBorder).focused($focused).onSubmit { ask() }
        if work == nil {
          Button("Ask") { ask() }.disabled(!canAsk)
        } else {
          Button("Stop") { cancel() }
        }
      }
      if work != nil {
        HStack { ProgressView().controlSize(.small); Text(activity).font(.callout) }
      }
      if let notice { Text(notice).font(.callout).foregroundStyle(.secondary) }
      if matches.unreadable > 0 {
        Text("Couldn’t read \(matches.unreadable) vault file(s).").font(.caption).foregroundStyle(.secondary)
      }
      if asked == nil && work == nil {
        Text("Ask which note mentions a topic, or look up a fact from class. Answers quote the matching pages on this Mac.")
          .foregroundStyle(.secondary)
      }
      if let asked {
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: asked).font(.headline)
            if !answers.isEmpty {
              Text("Answer from your notes").font(.subheadline.bold())
              ForEach(answers) { citation in passage(citation) }
            }
            let others = matches.passages.filter { !answers.contains($0) }
            if !others.isEmpty {
              Text(answers.isEmpty ? "Matching passages" : "Other matching passages").font(.subheadline.bold())
              ForEach(others) { citation in passage(citation) }
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      Spacer(minLength: 0)
    }
    .padding(20).frame(minWidth: 440, idealWidth: 560, minHeight: 330, idealHeight: 460)
    .onAppear { focused = true }
    .onDisappear { cancel() }
    .onChange(of: session.vault) { _, _ in cancel(); dismiss() }
  }

  private var canAsk: Bool {
    session.vault != nil && work == nil && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func passage(_ citation: VaultCopilotPassage) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(verbatim: citation.quote).textSelection(.enabled)
      Button {
        dismiss()
        session.openLinkedPage(citation.id.url)
        if session.note == citation.id.url { session.anchor = citation.heading }
      } label: {
        Label("\(citation.path) · line \(citation.id.line)", systemImage: "doc.text")
      }
      .buttonStyle(.link).font(.caption)
    }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 4)
  }

  private func cancel() {
    work?.cancel()
    work = nil
    activity = ""
  }

  private func ask() {
    guard canAsk, let vault = session.vault else { return }
    let input = String(question.trimmingCharacters(in: .whitespacesAndNewlines).prefix(150))
    let pages = session.catalog.notes, current = session.note, draft = session.text
    asked = input
    answers = []
    matches = VaultCopilotMatches()
    notice = nil
    activity = "Searching this vault…"
    work = Task {
      defer { if !Task.isCancelled { work = nil } }
      let worker = Task.detached(priority: .utility) {
        try VaultCopilot.search(question: input, vault: vault, notes: pages, current: current, draft: draft)
      }
      do {
        let found = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
        try Task.checkCancellation()
        matches = found
        guard !found.passages.isEmpty else {
          notice = "No matching passages found. Try a term you used in the note."
          return
        }
        activity = "Selecting an answer on this Mac…"
        let selected = try await VaultCopilot.answer(input, from: found.passages)
        try Task.checkCancellation()
        answers = selected
        if selected.isEmpty { notice = "The local model couldn’t select a supporting answer." }
      } catch {
        if !Task.isCancelled { notice = error.localizedDescription }
      }
    }
  }
}
