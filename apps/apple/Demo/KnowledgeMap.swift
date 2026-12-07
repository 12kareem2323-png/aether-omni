import SwiftUI
import NaturalLanguage

struct RelatedPage: Identifiable, Sendable {
  let page: NoteFile
  let reason: String
  let linked: Bool
  let rank: Double
  var id: URL { page.url }
}

/// Use the OS English word vectors locally if installed. Expand only a few important
/// words once, then score the whole vault with a bounded dictionary lookup per page.
private actor TopicVocabulary {
  static let shared = TopicVocabulary()
  private lazy var model = NLEmbedding.wordEmbedding(for: .english)
  private var cached: [String: [String]] = [:]

  func related(to candidates: [String]) -> [String: String] {
    guard let model else { return [:] }
    var terms: [String: String] = [:]
    for word in candidates.prefix(10) {
      guard !Task.isCancelled else { return [:] }
      let neighbors: [String]
      if let stored = cached[word] { neighbors = stored }
      else {
        neighbors = model.neighbors(for: word, maximumCount: 4)
          .filter { $0.1 < 0.42 }.map { $0.0.lowercased() }
        if cached.count >= 512 { cached.removeAll(keepingCapacity: true) }
        cached[word] = neighbors
      }
      for value in neighbors where value != word && terms[value] == nil { terms[value] = word }
    }
    return terms
  }
}

enum KnowledgeConnections {
  private static let stop: Set<String> = Set("about after also before being chapter class could document during each first from have here into lecture more next note notes other page should some that their them then there these they this those using what when where which will with would your".split(separator: " ").map(String.init))

  static func words(_ value: String) -> Set<String> {
    let tokens = value.prefix(2200).lowercased().split { !$0.isLetter && !$0.isNumber }
    return Set(tokens.filter { $0.count > 3 && $0.count < 36 }.map(String.init)).subtracting(stop)
  }

  static func matches(for note: URL, title: String, body: String, in vault: URL, notes: [NoteFile], similar: [String: String] = [:]) -> [RelatedPage] {
    let index = WikiLinkIndex(vault: vault, notes: notes)
    let outbound = Set(MarkdownBlock.wikiLinks(in: body).compactMap { index.resolve($0.target, from: note) })
    let query = words(title + " " + body)
    let key = words(title)
    let folder = note.deletingLastPathComponent()
    var results: [RelatedPage] = []
    for page in notes where page.url != note {
      if Task.isCancelled { return [] }
      let incoming = page.wikiLinks.contains { index.resolve($0.target, from: page.url) == note }
      let outgoing = outbound.contains(page.url)
      let names = words(page.title)
      let terms = names.union(words(page.summary))
      let overlap = query.intersection(terms)
      let semantic = terms.filter { similar[$0] != nil }.sorted()
      let sameFolder = page.url.deletingLastPathComponent() == folder
      guard outgoing || incoming || !overlap.isEmpty || !semantic.isEmpty else { continue }
      var score = Double(overlap.count) / sqrt(Double(max(1, terms.count)))
      score += Double(key.intersection(names).count) * 0.7
      if outgoing { score += 5 }
      if incoming { score += 4 }
      if sameFolder { score += 0.15 }
      score += Double(min(3, semantic.count)) * 0.18
      let reason: String
      if outgoing && incoming { reason = "Linked both ways" }
      else if outgoing { reason = "Linked from this page" }
      else if incoming { reason = "Links to this page" }
      else if overlap.isEmpty, let term = semantic.first, let source = similar[term] {
        reason = "Related concepts: " + source + " · " + term
      }
      else { reason = overlap.sorted().prefix(3).joined(separator: " · ") }
      results.append(RelatedPage(page: page, reason: reason, linked: outgoing, rank: score))
    }
    return Array(results.sorted { $0.rank == $1.rank ? $0.id.path < $1.id.path : $0.rank > $1.rank }.prefix(12))
  }
}

struct KnowledgeMap: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @State private var matches: [RelatedPage] = []
  @State private var chosen = Set<URL>()
  @State private var context: String?
  @AppStorage("AetherNotes.semanticSuggestions") private var semanticSuggestions = true
  @State private var mapShown = false
  @State private var loading = false
  @State private var problem: String?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack { Label("Connections", systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
        Spacer()
        if loading { ProgressView().controlSize(.small) }
        Button("Mind map", systemImage: "point.3.filled.connected.trianglepath.dotted") { mapShown = true }
          .labelStyle(.titleAndIcon).buttonStyle(.borderless).help("Explore this page’s mind map")
      }
      if matches.isEmpty && !loading {
        Text("Add a [[page link]] or write about a topic in another note to see connections.")
          .font(.callout).foregroundStyle(.secondary)
      } else {
        Text("Select related pages to include in a local answer.").font(.caption).foregroundStyle(.secondary)
      }
      Toggle("Local topic suggestions", isOn: $semanticSuggestions)
        .toggleStyle(.switch).controlSize(.small)
        .help("Also find related concepts with the English word vectors installed on this Mac.")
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
    .task(id: "\(note.path):\(session.catalogRevision):\(semanticSuggestions)") {
      do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
      guard let vault = session.vault else { return }
      loading = true
      let notes = session.catalog.notes, body = NoteFiles.body(session.text), title = session.title
      let candidates = KnowledgeConnections.words(title).sorted()
        + KnowledgeConnections.words(String(body.prefix(400))).sorted()
      let similar = semanticSuggestions ? await TopicVocabulary.shared.related(to: candidates) : [:]
      guard !Task.isCancelled else { return }
      let job = Task.detached(priority: .utility) { KnowledgeConnections.matches(for: note, title: title, body: body, in: vault, notes: notes, similar: similar) }
      let list = await withTaskCancellationHandler { await job.value } onCancel: { job.cancel() }
      guard !Task.isCancelled else { return }
      matches = list
      chosen.formIntersection(Set(list.map(\.id)))
      loading = false
    }
    .sheet(isPresented: $mapShown) {
      NoteMindMap(session: session, matches: matches) { page in
        mapShown = false
        session.openLinkedPage(page)
      }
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

