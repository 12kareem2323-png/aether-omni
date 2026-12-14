import SwiftUI

/// Text, backlinks and tags render immediately. Semantic evidence arrives independently.
@MainActor final class ConnectionResults: ObservableObject {
  @Published private(set) var pages: [RelatedPage] = []
  @Published private(set) var comparing = false
  @Published private(set) var modelError: String?
  private var ticket = UUID()
  private(set) var current: URL?

  func refresh(_ session: NotesSession, note: URL, includeAllSaved: Bool = false) async {
    guard let vault = session.vault, let page = session.indexedNote(note) else { return }
    let next = UUID()
    ticket = next
    if current != note { pages = []; current = note }
    comparing = true
    modelError = nil
    defer { if ticket == next { comparing = false } }
    let all = session.catalog.notes, excluded = session.dismissedLinks(for: note)
    let draft = session.note == note ? session.text : nil
    let pending = session.note == note && session.isDirty
    do {
      if pending { try await Task.sleep(for: .milliseconds(360)) }
      let text = try await Task.detached(priority: .userInitiated) {
        try draft ?? NoteFiles.read(note, in: vault).0
      }.value
      func ranked(_ ideas: [IdeaMatch]) async -> [RelatedPage] {
        let job = Task.detached(priority: .utility) {
          KnowledgeConnections.matches(for: note, title: page.title, body: text, in: vault,
                                       notes: all, ideas: ideas, dismissed: excluded, includeAllSaved: includeAllSaved)
        }
        return await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
      }
      let basic = await ranked([])
      guard !Task.isCancelled, ticket == next else { return }
      pages = basic
      guard session.semanticSuggestions else { return }
      let ideas = try await session.ideas(for: page, draft: text)
      guard !ideas.isEmpty else { return }
      let result = await ranked(ideas)
      guard !Task.isCancelled, ticket == next else { return }
      pages = result
    } catch is CancellationError { }
    catch { if !Task.isCancelled && ticket == next { modelError = "Couldn’t compare passages. " + error.localizedDescription } }
  }
}

struct KnowledgeMap: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @StateObject private var results = ConnectionResults()
  private var matches: [RelatedPage] { results.pages }
  @State private var chosen = Set<URL>()
  @State private var context: String?
  @State private var problem: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Connections", systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
        Spacer()
        if results.comparing { ProgressView().controlSize(.small) }
      }
      Button { session.showingMindMap = true } label: {
        HStack {
          Label("Mind map", systemImage: "point.3.filled.connected.trianglepath.dotted")
          Spacer()
          Text("\(matches.count)").monospacedDigit()
          Image(systemName: "chevron.right").font(.caption)
        }.padding(10).background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
      }.buttonStyle(.plain).help("Explore connections to this page")
      Toggle("Match by meaning", isOn: $session.semanticSuggestions)
        .toggleStyle(.switch).controlSize(.small)
        .help("Compare English passages locally, even when the wording changes.")
      Toggle("Auto-link notes", isOn: $session.automaticLinks).toggleStyle(.switch).controlSize(.small)
        .help("Link strong matches on save and after class. Remove a link to dismiss it.")
      Button("Connect this page now", systemImage: "link.badge.plus") {
        if session.save() { session.connectTopics(manual: true) }
      }
      if !session.linkStatus.isEmpty { Text(session.linkStatus).font(.caption).foregroundStyle(.secondary) }
      if let error = results.modelError { Text(error).font(.caption).foregroundStyle(.secondary) }
      if !session.dismissedLinks(for: note).isEmpty {
        Button("Restore hidden suggestions") { session.resetConnections(for: note) }.buttonStyle(.link)
      }
      if matches.isEmpty {
        Text(results.comparing ? "Comparing passages…" : "Add a related note or a [[page link]] to get started.")
          .font(.callout).foregroundStyle(.secondary)
      } else {
        Text("Select up to four pages for a local answer.").font(.caption).foregroundStyle(.secondary)
      }
      ForEach(matches) { match in
        HStack(alignment: .center, spacing: 5) {
          Toggle("Use \(match.page.title)", isOn: Binding(get: { chosen.contains(match.id) }, set: {
            if $0 { chosen.insert(match.id) } else { chosen.remove(match.id) }
          })).toggleStyle(.checkbox).labelsHidden()
            .disabled(!chosen.contains(match.id) && chosen.count >= 4)
          VStack(alignment: .leading, spacing: 2) {
            Button(match.page.title) { session.openLinkedPage(match.id) }.buttonStyle(.link).lineLimit(2)
            Text(match.reason).font(.caption).foregroundStyle(.secondary)
          }
          Spacer()
          if !match.linked {
            Button("Link \(match.page.title)", systemImage: "link.badge.plus") {
              if match.idea != nil {
                if session.save() { session.connectTopics(manual: true, accepting: match.id) }
                return
              }
              guard let vault = session.vault else { return }
              let link = WikiCompletion.link(to: match.page, from: note, in: WikiLinkIndex(vault: vault, notes: session.catalog.notes))
              session.pageCommands.send(.markup(link))
            }.buttonStyle(.borderless).labelStyle(.iconOnly)
          }
        }
      }
      if !matches.isEmpty {
        Button("Ask selected pages", systemImage: "sparkles") { prepare() }.disabled(chosen.isEmpty)
      }
      if let problem { Text(problem).font(.caption).foregroundStyle(.secondary) }
    }
    .task(id: "\(note.path):\(session.catalogRevision):\(session.semanticSuggestions)") {
      await results.refresh(session, note: note)
      if !Task.isCancelled { chosen.formIntersection(Set(matches.map(\.id))) }
    }
    .sheet(isPresented: Binding(get: { context != nil }, set: { if !$0 { context = nil } })) {
      VStack(alignment: .trailing) {
        Button("Done") { context = nil }.keyboardShortcut(.cancelAction)
        ScrollView { AssistantPanel(text: context ?? "") }
      }.padding(18).frame(minWidth: 450, minHeight: 380)
    }
  }

  private func prepare() {
    guard let vault = session.vault else { return }
    do {
      var excerpts = [("Current page · " + session.title, NoteFiles.body(session.text))]
      for result in matches where chosen.contains(result.id) {
        let data = try NoteFiles.read(result.id, in: vault).0
        excerpts.append((session.relativePath(result.page), NoteFiles.body(data)))
      }
      // Interleave attributed sentences so a long primary note cannot crowd all other sources out.
      let lines = excerpts.map { name, text in
        text.prefix(16000).split(whereSeparator: \.isNewline).prefix(45).map { "[\(name)] \($0.prefix(280))" }
      }
      context = (0..<(lines.map(\.count).max() ?? 0)).flatMap { i in lines.compactMap { $0.indices.contains(i) ? $0[i] : nil } }.joined(separator: "\n")
      problem = nil
    } catch { problem = error.localizedDescription }
  }
}
