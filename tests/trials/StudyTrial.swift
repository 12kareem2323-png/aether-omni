import Foundation

/// Run against the same built modules as the desktop client. All writes stay
/// in a disposable vault. No personal index, clipboard or network is accessed.
@main struct StudyTrial {
  struct Exercise: Codable {
    struct Note: Codable { let id, text: String }
    struct Query: Codable { let type, text, target: String }
    let documents: [Note]
    let queries: [Query]
  }

  struct Row: Codable {
    let rank: Int?
    let group: String
    let duration: Double
    let hits: [String]
    let verified, literal, exactLocation: Int
    let leads: [String]
    let allowsGeneration: Bool
    let sourceOnly: Bool
  }

  struct Candidate: Codable {
    let source, output, request: String
  }

  static func main() async throws {
    let args = CommandLine.arguments
    if args[1] == "audit" || args[1] == "source-only" {
      let results = try JSONDecoder().decode([Candidate].self, from: Data(contentsOf: URL(fileURLWithPath: args[2])))
      let mask = results.map { args[1] == "source-only" ? StudyLookup($0.request) != nil
        : StudyClaimCheck.accepts($0.output, context: $0.source) }
      print(String(decoding: try JSONEncoder().encode(mask), as: UTF8.self))
      return
    }
    let fm = FileManager.default
    let vault = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: vault, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: vault) }
    let data = try Data(contentsOf: URL(fileURLWithPath: args[2]))
    let set = try JSONDecoder().decode(Exercise.self, from: data)
    guard args[1] == "semantic" || args[1] == "literal" else { fatalError("Choose semantic or literal.") }
    for (n, entry) in set.documents.enumerated() {
      precondition(entry.id.allSatisfy { $0.isLetter })
      let url = vault.appendingPathComponent(entry.id + ".md")
      let body = "# Tutorial \(n + 1) 📘\r\n\r\n" + entry.text + "\n"
      try Data(body.utf8).write(to: url)
    }
    let pages = try NoteFiles.catalog(vault).notes
    let worker = VaultSearchWorker()
    _ = try await worker.refresh(vault, rebuild: true)
    let classes = ClassSearch()
    try await classes.discover(pages, vault: vault)
    let model = args[1] == "semantic" ? SemanticNotebook(vault: vault, resources: URL(fileURLWithPath: args[3]), cacheRoot: nil) : nil
    let search = StudySearch(vault: vault, notes: pages, worker: worker, classes: classes,
                             notebook: model, writing: true, recordings: false)
    var result = [Row]()
    for query in set.queries {
      let before = Date()
      let sources = try await search.retrieve(query.text)
      let elapsed = Date().timeIntervalSince(before)
      var ids = [String]()
      var leads = [String]()
      let allows = sources.prefix(3).contains(where: { $0.canExplain })
      let sourceOnly = sources.first?.lookupMode != nil
      if sourceOnly {
        precondition(!allows)
        let reply = try await search.answer(query.text, using: sources, engine: AssistantEngine(package: nil))
        precondition(reply.answer == nil && reply.message != nil)
      }
      var copied = 0
      var exact = 0
      var location = 0
      for source in sources {
        let id = source.page.deletingPathExtension().lastPathComponent
        if !ids.contains(id) { ids.append(id) }
        if source.possibleConnection {
          precondition(!source.canExplain && source.evidence != nil && sources.count == 1)
          let result = try await search.answer(query.text, using: sources, engine: AssistantEngine(package: nil))
          precondition(result.answer == nil && result.followUp == nil && result.message != nil)
          leads.append(id)
        }
        if let evidence = source.evidence {
          let text = try source.citation(in: vault)
          copied += 1
          if let ref = set.documents.first(where: { $0.id == id }),
             evidence.text.utf8.elementsEqual(ref.text.utf8), text.hasPrefix(ref.text + "\n\n— ") {
            exact += 1
            if text.hasSuffix(id + ".md · Line 3") { location += 1 }
          }
        }
      }
      result.append(Row(rank: ids.firstIndex(of: query.target).map { $0 + 1 },
                        group: query.type, duration: elapsed, hits: ids,
                        verified: copied, literal: exact, exactLocation: location, leads: leads,
                        allowsGeneration: allows, sourceOnly: sourceOnly))
    }
    print(String(decoding: try JSONEncoder().encode(result), as: UTF8.self))
  }
}
