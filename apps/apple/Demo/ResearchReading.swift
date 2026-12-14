import Foundation
import NaturalLanguage

/// A web result can only ever be a passage from the open page. There is no
/// vault search, network client or tool call in this path. The model can
/// reorder already-matched excerpts by number, never invent a link or a fact.
struct ResearchReading: Sendable {
  struct Input: Sendable {
    let url: URL
    let title: String
    let text: String
    let selection: Bool
    let limited: Bool
  }

  let url: URL
  let title: String
  let quotes: [String]
  let selection: Bool
  let limited: Bool
  let modelRanked: Bool

  /// Quote untrusted page content as Markdown text. A citation must not turn
  /// into a whiteboard, checklist, comment, note link or another active block.
  static func citation(title: String, url: URL, passage: String) -> String? {
    guard ResearchEngine.navigable(url) else { return nil }
    func escape(_ string: String) -> String {
      let reserved = CharacterSet(charactersIn: "\\\u{60}*_[]<>!|#~^$")
      var out = ""
      for scalar in string.unicodeScalars {
        if CharacterSet.controlCharacters.contains(scalar) ||
           (0x202a...0x202e).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value) { continue }
        if reserved.contains(scalar) { out.append("\\") }
        out.unicodeScalars.append(scalar)
      }
      return out
    }
    let label = escape(title.prefix(180).split(whereSeparator: \.isWhitespace).joined(separator: " "))
    let link = "[\(label.isEmpty ? escape(url.host ?? "Website") : label)](<\(url.absoluteString)>)"
    let plain = passage.prefix(900).split(whereSeparator: \.isNewline)
      .map { escape($0.split(whereSeparator: \.isWhitespace).joined(separator: " ")) }
      .filter { !$0.isEmpty }
    return plain.isEmpty ? link : plain.map { "> " + $0 }.joined(separator: "\n") + "\n\n" + link
  }

  static func read(_ source: Input, question: String, notebook: SemanticNotebook?,
                   engine: AssistantEngine? = .shared) async throws -> ResearchReading {
    try Task.checkCancellation()
    let slice = AssistantContext.prefix(source.text, bytes: 90_000)
    let query = AssistantContext.prefix(question.trimmingCharacters(in: .whitespacesAndNewlines), bytes: 320)
    var limited = source.limited || slice.utf8.count < source.text.utf8.count
    let tokenizer = NLTokenizer(unit: .sentence)
    let intent = StudyIntent(query)
    let terms = Array(intent.terms.prefix(10))
    let summary = query.isEmpty
    var words = Set<String>()
    struct Excerpt {
      let text: String
      let index: Int
      let coverage: Double
      let relevance: Double
      var similarity: Double = 0
      var score: Double {
        coverage * 1.4 + similarity + relevance + (text.hasSuffix("?") ? -0.45 : 0)
          + (text.count < 55 ? -0.1 : 0) + 0.04 / Double(index + 1)
      }
    }
    var candidates = [Excerpt]()
    outer: for line in slice.split(whereSeparator: \.isNewline) {
      try Task.checkCancellation()
      let paragraph = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
      tokenizer.string = paragraph
      for range in tokenizer.tokens(for: paragraph.startIndex..<paragraph.endIndex) {
        let excerpt = paragraph[range].trimmingCharacters(in: .whitespacesAndNewlines)
        guard excerpt.count >= (source.selection ? 5 : 24), excerpt.contains(where: \.isLetter),
              words.insert(excerpt.lowercased()).inserted else { continue }
        guard excerpt.count <= 600 else { limited = true; continue }
        let lexemes = Set(excerpt.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let overlap = terms.filter { lexemes.contains($0) }.count
        let coverage = Double(overlap) / Double(max(1, terms.count))
        candidates.append(Excerpt(text: excerpt, index: candidates.count, coverage: coverage, relevance: intent.relevance(excerpt)))
        if candidates.count >= 320 { limited = true; break outer }
      }
    }
    candidates.sort { $0.score > $1.score }
    var shortlist = Array(candidates.prefix(24))
    if !summary, let notebook, !shortlist.isEmpty {
      // No persistent embeddings for web pages, even when the normal notebook
      // index is enabled. A missing model leaves keyword matches usable.
      if let ranked = try? await notebook.closest(to: query, among: shortlist.map(\.text), transient: true) {
        for (i, score) in ranked { shortlist[i].similarity = Double(score) }
      }
      try Task.checkCancellation()
    }
    if !summary {
      shortlist.removeAll { $0.coverage < 0.30 && $0.similarity < 0.48 }
      shortlist.sort { $0.score > $1.score }
    }
    var quotes = Array(shortlist.prefix(5).map(\.text))
    var ranked = false
    if quotes.count >= 2, let engine {
      // Give the local model a bounded choice. Don't let a weak lexical
      // overlap displace a strong exact match in a specific question.
      let n = shortlist.prefix(5).prefix { summary || $0.score + 0.42 >= shortlist[0].score }.count
      if n >= 2 {
        let choices = quotes.prefix(n).map { AssistantContext.prefix($0, bytes: 1120 / n) }
        let request = summary ? "Which sentence best explains the main point of this text?" : query
        do {
          let first = try await engine.preferredExcerpt(choices, question: request)
          quotes.insert(quotes.remove(at: first), at: 0)
          ranked = true
        } catch is CancellationError { throw CancellationError() }
        catch { /* Keep the original passages when inference is busy. */ }
      }
    }
    try Task.checkCancellation()
    return Self(url: source.url, title: source.title, quotes: Array(quotes.prefix(3)),
                selection: source.selection, limited: limited || (!summary && candidates.count > 24 && notebook != nil),
                modelRanked: ranked)
  }
}
