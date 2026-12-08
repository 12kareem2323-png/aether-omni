import Foundation

struct RelatedPage: Identifiable, Sendable {
  let page: NoteFile
  let reason: String
  let linked: Bool
  let rank: Double
  var id: URL { page.url }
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
    let topics = notes.first(where: { $0.url == note })?.topics ?? []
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
      let shared = topics.intersection(page.topics).sorted()
      let hasTerms = overlap.count >= 2 || !overlap.intersection(names.union(key)).isEmpty
      guard outgoing || incoming || !shared.isEmpty || hasTerms || !semantic.isEmpty else { continue }
      var score = Double(overlap.count) / sqrt(Double(max(1, terms.count)))
      score += Double(key.intersection(names).count) * 0.7
      score = min(8, score)
      if outgoing { score += 40 }
      if incoming { score += 30 }
      if !shared.isEmpty { score += 12 + Double(min(3, shared.count)) }
      if sameFolder { score += 0.15 }
      score += Double(min(3, semantic.count)) * 0.18
      let reason: String
      if outgoing && incoming { reason = "Linked both ways" }
      else if outgoing { reason = "Linked from this page" }
      else if incoming { reason = "Links to this page" }
      else if !shared.isEmpty { reason = "Shared topic · " + shared.prefix(3).joined(separator: ", ") }
      else if !hasTerms, let term = semantic.first, let source = similar[term] {
        reason = "Related concepts: " + source + " · " + term
      }
      else { reason = "Shared words · " + overlap.sorted().prefix(3).joined(separator: " · ") }
      results.append(RelatedPage(page: page, reason: reason, linked: outgoing, rank: score))
    }
    return Array(results.sorted { $0.rank == $1.rank ? $0.id.path < $1.id.path : $0.rank > $1.rank }.prefix(12))
  }
}
