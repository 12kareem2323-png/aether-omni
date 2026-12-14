import Foundation

struct IdeaMatch: Sendable {
  let page: NoteFile
  let source: String
  let evidence: String
  let similarity: Float
  var sourceClass: ClassPassage? = nil
  var targetClass: ClassPassage? = nil

  // Cosine similarity on this specific normalized MiniLM model. No percentage of certainty is implied.
  static let previewThreshold: Float = 0.48
  static let writeThreshold: Float = 0.65

  var canAutoLink: Bool {
    guard similarity >= Self.writeThreshold, !source.hasSuffix("?"), !evidence.hasSuffix("?") else { return false }
    // Similar sentences can disagree on a sign, value or negation. Leave these for review.
    func qualifiers(_ phrase: String) -> [String] {
      let value = phrase.lowercased().replacingOccurrences(of: "−", with: "-").replacingOccurrences(of: "’", with: "'")
      let words = value.split { !$0.isLetter && $0 != "'" }
      let caution: Set<String> = ["not", "never", "no", "without", "cannot", "increase", "decrease",
        "increases", "decreases", "increased", "decreased", "more", "less", "higher", "lower", "above", "below",
        "minimum", "maximum", "safe", "unsafe", "before", "after", "positive", "negative", "reduce", "raise"]
      let flags = words.filter { caution.contains(String($0)) || $0.hasSuffix("n't") }.map(String.init)
      // Keep signs, units and order. 10 mm, −10 mm and 10 m may share almost every other word.
      // SI prefix case matters. 1 mW and 1 MW differ by a billion.
      let signed = phrase.replacingOccurrences(of: "−", with: "-")
      let numbers = signed.matches(of: /[+-]?(?:[0-9]+(?:[.,][0-9]+)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?(?:[ \t]*(?:°?[A-Za-zµΩω]+(?:\/[A-Za-zµΩω]+)?[²³]?|%))?/)
      return flags + numbers.map { $0.output.filter { !$0.isWhitespace } }
    }
    return qualifiers(source) == qualifiers(evidence)
  }
}

struct RelatedPage: Identifiable, Sendable {
  let page: NoteFile
  let reason: String
  let linked: Bool
  let rank: Double
  var incoming = false
  var savedIdea = false
  var idea: IdeaMatch?
  var isSaved: Bool { linked || incoming }
  var isIdea: Bool { savedIdea || idea != nil }
  var id: URL { page.url }
}

enum KnowledgeConnections {
  private static let stop = Set("""
    about after also before being chapter class could document during each first from have here into lecture
    more next note notes other page should some that their them then there these they this those using what
    when where which will with would your same idea test check record recording exercise section lesson today
    things quick question answers learning review questions action actions observations example explain because
    start experiment experiments practical practicals laboratory lab report research results observation observations
    activity assignment page work project homework study section summary submitted written lesson information
    """.split(whereSeparator: \.isWhitespace).map(String.init))

  static func words(_ value: String) -> Set<String> {
    let tokens = value.prefix(2200).lowercased().split { !$0.isLetter && !$0.isNumber }
    return Set(tokens.filter { $0.count > 3 && $0.count < 36 }.map(String.init)).subtracting(stop)
  }

  /// Use the same bounded text for the map and for background matching.
  /// Dates stay searchable in the full-text index.
  static func queryText(title: String, blocks: [MarkdownBlock]) -> String {
    let scaffold = MarkdownBlock.classScaffold(in: blocks)
    var result = String(title.prefix(2200))
    for block in blocks.prefix(120) where !block.isCode && !scaffold.contains(block.id) &&
      !block.source.isEmpty && block.generatedReference == nil {
      guard result.count < 2200 else { break }
      result += " " + block.source.prefix(2200 - result.count)
    }
    return result
  }

  static func matches(for note: URL, title: String, body: String, in vault: URL, notes: [NoteFile], similar: [String: String] = [:], ideas: [IdeaMatch] = [], dismissed: Set<URL> = [],
                      includeAllSaved: Bool = false) -> [RelatedPage] {
    let index = WikiLinkIndex(vault: vault, notes: notes)
    let blocks = MarkdownBlock.parse(body)
    let outbound = Set(MarkdownBlock.references(in: blocks).compactMap { index.resolve($0.target, from: note) })
    let saved = Set(blocks.filter { $0.source.hasPrefix(MarkdownBlock.semanticMarker) }
      .compactMap { $0.generatedReference.flatMap { index.resolveGenerated($0, from: note) } })
    let concepts = Dictionary(ideas.map { ($0.page.url, $0) }, uniquingKeysWith: { first, _ in first })
    let query = words(queryText(title: title, blocks: blocks))
    let key = words(title)
    let topics = notes.first(where: { $0.url == note })?.topics ?? []
    let folder = note.deletingLastPathComponent()
    var results: [RelatedPage] = []
    for page in notes where page.url != note {
      if Task.isCancelled { return [] }
      let incoming = page.wikiLinks.contains { index.resolve($0.target, from: page.url) == note }
      let outgoing = outbound.contains(page.url)
      guard outgoing || incoming || !dismissed.contains(page.url) else { continue }
      let idea = concepts[page.url]
      let savedIdea = saved.contains(page.url) || page.semanticReferences.contains { index.resolveGenerated($0, from: page.url) == note }
      let names = words(page.title)
      let terms = names.union(words(page.summary))
      let overlap = query.intersection(terms)
      let semantic = terms.filter { similar[$0] != nil }.sorted()
      let sameFolder = page.url.deletingLastPathComponent() == folder
      let shared = topics.intersection(page.topics).sorted()
      let hasTerms = overlap.count >= 2 || !overlap.intersection(names.union(key)).isEmpty
      guard outgoing || incoming || idea != nil || !shared.isEmpty || hasTerms || !semantic.isEmpty else { continue }
      var score = Double(overlap.count) / sqrt(Double(max(1, terms.count)))
      score += Double(key.intersection(names).count) * 0.7
      score = min(8, score)
      if outgoing { score += 40 }
      if incoming { score += 30 }
      if !shared.isEmpty { score += 12 + Double(min(3, shared.count)) }
      if sameFolder { score += 0.15 }
      score += Double(min(3, semantic.count)) * 0.18
      if let idea { score += 22 + 12 * Double(idea.similarity) }
      if savedIdea { score += 40 }
      let reason: String
      if savedIdea { reason = "Same idea · saved" }
      else if let idea, !outgoing && !incoming { reason = idea.canAutoLink ? "Same idea" : "Similar meaning" }
      else if outgoing && incoming { reason = "Linked both ways" }
      else if outgoing { reason = "Linked from this page" }
      else if incoming { reason = "Links to this page" }
      else if !shared.isEmpty { reason = "Shared topic · " + shared.prefix(3).joined(separator: ", ") }
      else if !hasTerms, let term = semantic.first, let source = similar[term] {
        reason = "Related concepts: " + source + " · " + term
      }
      else { reason = "Shared words · " + overlap.sorted().prefix(3).joined(separator: " · ") }
      results.append(RelatedPage(page: page, reason: reason, linked: outgoing, rank: score,
                                 incoming: incoming, savedIdea: savedIdea, idea: idea))
    }
    let sorted = results.sorted { $0.rank == $1.rank ? $0.id.path < $1.id.path : $0.rank > $1.rank }
    // Keep previews small. The paginated map must also be able to explain an
    // older or lower-scoring reference selected directly from the page.
    if includeAllSaved {
      return sorted.enumerated().compactMap { rank, match in rank < 12 || match.isSaved ? match : nil }
    }
    return Array(sorted.prefix(12))
  }
}
