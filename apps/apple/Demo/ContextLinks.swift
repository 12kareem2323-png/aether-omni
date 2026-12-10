import Foundation

/// Pick from existing notes only. The model cannot supply a path or edit a paragraph.
struct ContextLinkChoice: Sendable {
  let target: NoteFile
  let passage: MarkdownBlock
  let exact: Bool
  let score: Int

  static func shortlist(source: String, current: URL, vault: URL, candidates: [NoteFile], index: WikiLinkIndex) -> [Self] {
    let blocks = MarkdownBlock.parse(source)
    let existing = Set(blocks.filter { !$0.isCode }.flatMap { WikiLink.references(in: $0.source) }
      .compactMap { index.resolve($0.target, from: current) })
    let prose = blocks.lazy.filter { block in
      let line = block.source.trimmingCharacters(in: .whitespaces)
      return !block.isCode && line.count >= 16 && line.count <= 1500 &&
        !line.hasPrefix("#") && !line.hasPrefix(">") && !line.hasPrefix("|") &&
        !line.contains("](") && !line.contains("[[") && !line.contains("\u{60}")
    }.prefix(100).map { ($0, KnowledgeConnections.words($0.source)) }
    var result = [Self]()
    for page in candidates where page.url != current && !existing.contains(page.url) {
      let titleWords = KnowledgeConnections.words(page.title)
      let terms = titleWords.union(KnowledgeConnections.words(page.summary)).union(page.topics)
      var best: Self?
      for (block, words) in prose {
        let exact = titleWords.count >= 2 && block.source.localizedCaseInsensitiveContains(page.title)
        let overlap = words.intersection(terms)
        guard exact || (overlap.count >= 2 && !words.isDisjoint(with: titleWords.union(page.topics))) else { continue }
        let score = (exact ? 100 : 0) + overlap.count + 2 * words.intersection(titleWords).count
        if score > (best?.score ?? -1) { best = Self(target: page, passage: block, exact: exact, score: score) }
      }
      if let best { result.append(best) }
    }
    return Array(result.sorted { $0.score == $1.score ? $0.target.url.path < $1.target.url.path : $0.score > $1.score }.prefix(3))
  }

  static func pick(_ options: [Self]) async throws -> Self? {
    if let first = options.first, first.exact || (options.count == 1 && first.score >= 6) { return first }
    guard !options.isEmpty else { return nil }
    let examples = options.enumerated().map { i, item in
      "\(i+1). Passage: \(item.passage.source.prefix(115)) | Possible reference: \(item.target.title.prefix(60)). \(item.target.summary.prefix(90))"
    }.joined(separator: "\n")
    guard let number = try await AssistantEngine.shared.pickReference(examples: examples, count: options.count),
          (1...options.count).contains(number) else { return nil }
    return options[number-1]
  }

  func materialize(in source: String, link: String) -> String {
    let ns = source as NSString
    let eol = source.contains("\r\n") ? "\r\n" : "\n"
    let position = NSMaxRange(passage.range)
    let start = (position == ns.length && source.hasSuffix(eol)) ? eol : eol + eol
    return ns.replacingCharacters(in: NSRange(location: position, length: 0), with: start + "> See also · " + link + eol)
  }
}
