import SwiftUI

struct AssistantPanel: View {
  let text: String
  var showsTitle = true
  @State private var question = ""
  @State private var request: Task<Void, Never>?
  @State private var response = ""
  @State private var sources = ""
  @State private var excerpt = false
  @State private var issue: String?
  @State private var runID = UUID()

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      if showsTitle { Label("Note Assistant", systemImage: "sparkles").font(.headline) }
      TextField("Ask about this note", text: $question, axis: .vertical)
        .textFieldStyle(.roundedBorder).lineLimit(1...4)
        .onSubmit { if !question.isEmpty { run(question) } }
      HStack {
        if request != nil {
          ProgressView().controlSize(.small)
          Button("Stop") { stop() }
        } else {
          Button("Summarize") { run("") }.disabled(text.isEmpty)
          Button("Ask") { run(question) }
            .disabled(text.isEmpty || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
      if let issue { Text(issue).font(.callout).foregroundStyle(.secondary) }
      if !response.isEmpty { Text(verbatim: response).textSelection(.enabled) }
      if !sources.isEmpty {
        DisclosureGroup(excerpt ? "Selected source passages" : "Source text") {
          Text(verbatim: sources).font(.callout).textSelection(.enabled)
        }
      }
      Text("Qwen3 0.6B · On this Mac").font(.caption).foregroundStyle(.secondary)
    }
    .onDisappear { stop() }
    .onChange(of: text) { _, _ in
      if !sources.isEmpty || request != nil { stop(); response = ""; sources = ""; issue = nil }
    }
  }

  private func stop() {
    runID = UUID()
    request?.cancel()
    request = nil
  }

  private func run(_ input: String) {
    guard request == nil else { return }
    response = ""
    issue = nil
    let id = UUID()
    runID = id
    let snapshot = text
    request = Task {
      let context = await Task.detached(priority: .utility) {
        AssistantContext(note: snapshot, question: input)
      }.value
      guard !Task.isCancelled, runID == id else { return }
      sources = context.passages
      excerpt = context.isExcerpt
      do {
        let reply = try await AssistantEngine.shared.answer(context)
        if !Task.isCancelled, runID == id { response = reply.text }
      } catch {
        if !Task.isCancelled, runID == id { issue = error.localizedDescription }
      }
      if runID == id { request = nil }
    }
  }
}
