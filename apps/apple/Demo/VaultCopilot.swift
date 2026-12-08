import Foundation

struct VaultCopilotPassage: Identifiable, Equatable, Sendable {
  struct ID: Hashable, Sendable { let url: URL; let line: Int }
  let id: ID
  let path: String
  let quote: String
  let heading: String?
  let score: Int
}

struct VaultCopilotMatches: Sendable {
  var passages: [VaultCopilotPassage] = []
  var unreadable = 0
}

enum VaultCopilot {
  private static let stopWords: Set<String> = Set("""
    a about an and any are as at be by can class contain containing contains could did do does
    explain file files find for from give had has have how i in is it me mention mentioned mentions my
    note notes of on or our page pages please say says show some tell that the their there this to
    vault was were what when where which who why will with would you
    """.split(whereSeparator: \.isWhitespace).map(String.init))

  private static func words(_ text: String) -> Set<String> {
    let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    return Set(folded.split { !$0.isLetter && !$0.isNumber }.map(String.init)).subtracting(stopWords)
  }

  static func search(question: String, vault: URL, notes: [NoteFile], current: URL?, draft: String) throws -> VaultCopilotMatches {
    let terms = words(String(question.prefix(180)))
    var result = VaultCopilotMatches()
    guard !terms.isEmpty else { return result }
    for note in notes {
      try Task.checkCancellation()
      try autoreleasepool {
        let source: String
        if note.url == current { source = draft }
        else {
          do { source = try NoteFiles.read(note.url, in: vault).0 }
          catch { result.unreadable += 1; return }
        }
        let path = note.url.pathComponents.dropFirst(vault.pathComponents.count).joined(separator: "/")
        let best = try passages(in: source, url: note.url, path: path, terms: terms)
        result.passages = Array((result.passages + best).sorted(by: higher).prefix(5))
      }
    }
    return result
  }

  private static func higher(_ a: VaultCopilotPassage, _ b: VaultCopilotPassage) -> Bool {
    if a.score != b.score { return a.score > b.score }
    if a.path != b.path { return a.path < b.path }
    return a.id.line < b.id.line
  }

  private static func passages(in source: String, url: URL, path: String, terms: Set<String>) throws -> [VaultCopilotPassage] {
    // Most pages have no frontmatter. Avoid splitting the complete file in that case.
    let body = source.hasPrefix("---") || source.hasPrefix("\u{feff}") ? NoteFiles.body(source) : source
    let removed = source.utf8.count - body.utf8.count
    let offset = source.utf8.index(source.utf8.startIndex, offsetBy: removed)
    var lineNumber = source[..<offset].reduce(1) { $1.isNewline ? $0 + 1 : $0 }
    var next = body.startIndex
    var headingTerms = Set<String>()
    var nearestHeading: String?
    var fence: (Character, Int)?
    var best: [VaultCopilotPassage] = []
    while next < body.endIndex {
      try Task.checkCancellation()
      let end = body[next...].firstIndex(where: \.isNewline) ?? body.endIndex
      let raw = body[next..<end]
      defer {
        lineNumber += 1
        next = end == body.endIndex ? end : body.index(after: end)
      }
      let line = raw.trimmingCharacters(in: .whitespaces)
      if let mark = line.first, mark == "`" || mark == "~" {
        let run = line.prefix { $0 == mark }
        if run.count >= 3 {
          if let open = fence {
            if mark == open.0 && run.count >= open.1 && line.dropFirst(run.count).isEmpty { fence = nil }
          } else { fence = (mark, run.count) }
          continue
        }
      }
      guard fence == nil, !line.isEmpty else { continue }
      let hashes = line.prefix { $0 == "#" }
      let heading = (1...6).contains(hashes.count) && line.dropFirst(hashes.count).first?.isWhitespace == true
      if heading {
        nearestHeading = String(line.dropFirst(hashes.count)).trimmingCharacters(in: .whitespaces)
        headingTerms = terms.intersection(words(String(line.prefix(300))))
      }
      // Search bounded, overlapping excerpts so the model sees the matching words
      // even when they occur several thousand characters into a pasted paragraph.
      var start = line.startIndex
      var winning: VaultCopilotPassage?
      while start < line.endIndex {
        try Task.checkCancellation()
        let finish = line.index(start, offsetBy: 175, limitedBy: line.endIndex) ?? line.endIndex
        let quote = String(line[start..<finish])
        let matched = terms.intersection(words(quote))
        if !matched.isEmpty {
          let score = 12 * matched.count + 3 * headingTerms.subtracting(matched).count + (heading ? 0 : 2)
          if score > (winning?.score ?? 0) {
            winning = .init(id: .init(url: url, line: lineNumber), path: path, quote: quote, heading: nearestHeading, score: score)
          }
        }
        if finish == line.endIndex { break }
        start = line.index(finish, offsetBy: -40)
      }
      if let winning {
        best.append(winning)
        best = Array(best.sorted(by: higher).prefix(2))
      }
    }
    return best
  }

  // A small local model can misquote a quantity or make up a filename. Let it
  // select passages and render only exact vault text with its real file and line.
  static func answer(_ question: String, from passages: [VaultCopilotPassage], engine: AssistantEngine = .shared) async throws -> [VaultCopilotPassage] {
    guard !passages.isEmpty else { return [] }
    let values = Array(passages.prefix(5))
    let budget = 1030 / values.count
    let choices = values.enumerated().map { index, passage in
      var bytes = passage.quote.utf8.prefix(budget)
      while !bytes.isEmpty && String(bytes: bytes, encoding: .utf8) == nil { bytes = bytes.dropLast() }
      return "[S\(index + 1)] " + String(decoding: bytes, as: UTF8.self)
    }.joined(separator: "\n")
    let instruction = "Question: \(question.prefix(150))\nChoose at most two passages that answer it. Reply only with [S1]-style IDs, or NONE."
    let reply = try await engine.answer(AssistantContext(note: choices, question: instruction))
    return selected(reply.text, from: values)
  }

  static func selected(_ reply: String, from passages: [VaultCopilotPassage]) -> [VaultCopilotPassage] {
    var selected: [VaultCopilotPassage] = []
    for match in reply.matches(of: /\[S([1-5])\]/) {
      guard let n = Int(match.output.1), passages.indices.contains(n - 1) else { continue }
      let passage = passages[n - 1]
      if !selected.contains(passage) { selected.append(passage) }
      if selected.count == 2 { break }
    }
    return selected
  }
}
