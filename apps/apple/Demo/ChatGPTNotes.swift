import Foundation

/// The only information passed across the account boundary is this reviewed
/// string. Neither the ChatGPT connection nor Codex receives a vault URL.
struct StudyPacket: Sendable {
  static let maximumPages = 5
  static let maxBytes = 19_000
  static let maxQuestionBytes = 2_400

  struct Review: Sendable {
    let text: String
    let count: Int
    let shortened: Bool
  }

  enum Issue: LocalizedError {
    case noContent, tooMany, tooLong, incomplete
    var errorDescription: String? {
      switch self {
      case .noContent: "Choose a note with readable text or type a question."
      case .tooMany: "Choose up to five pages for one question."
      case .tooLong: "Shorten the question or use a shorter selection."
      case .incomplete: "A page has unfinished frontmatter. Close its metadata block before including the text."
      }
    }
  }

  static func review(question: String, pages: [NoteFile], in vault: URL) async throws -> Review {
    let ask = question.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !ask.isEmpty else { throw Issue.noContent }
    guard ask.utf8.count <= maxQuestionBytes else { throw Issue.tooLong }
    guard pages.count <= maximumPages, Set(pages.map(\.url)).count == pages.count else { throw Issue.tooMany }
    var result = ask, short = false
    let budget = (maxBytes - ask.utf8.count - 300) / max(1, pages.count)
    for (n, page) in pages.enumerated() {
      try Task.checkCancellation()
      guard page.url.pathExtension.lowercased() == "md", let stamp = page.catalogStamp,
            stamp == CatalogFileStamp(page.url) else { throw NoteFileError.changed }
      let text = try NoteFiles.read(page.url, in: vault).0
      guard CatalogFileStamp(page.url) == stamp else { throw NoteFileError.changed }
      let source = try cleaned(text)
      guard !source.isEmpty else { throw Issue.noContent }
      let excerpt = AssistantContext.prefix(source, bytes: budget)
      short = short || source.utf8.count != excerpt.utf8.count
      result += "\n\n--- Note \(n + 1) ---\n" + excerpt
    }
    try Task.checkCancellation()
    guard result.utf8.count <= maxBytes else { throw Issue.tooLong }
    return Review(text: result, count: pages.count, shortened: short)
  }

  /// Remove frontmatter, HTML comments and embeds without following any
  /// references. Plain text, including visible addresses, remains reviewable.
  static func cleaned(_ text: String) throws -> String {
    let body = NoteFiles.body(text)
    let first = text.prefix(128).split(whereSeparator: \.isNewline).first
    if first?.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{feff}"))) == "---",
       body.utf8.count == text.utf8.count { throw Issue.incomplete }
    var inside = false
    var pieces = [String]()
    var length = 0
    for line in body.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      try Task.checkCancellation()
      // Skip lines too large for a paragraph, such as inline data URLs.
      let excerpt = PluginNoteInsights.excludingComments(String(line), inside: &inside)
      guard !excerpt.isEmpty, excerpt.utf8.count <= 50_000,
            !excerpt.lowercased().contains("data:") else { continue }
      let plain = excerpt.replacingOccurrences(of: #"!\[\[[^\]]*\]\]"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"!?\[([^\]]*)\]\([^\)]*\)"#, with: "$1", options: .regularExpression)
        .replacingOccurrences(of: #"\[\[([^\]\|]*\|)?([^\]]+)\]\]"#, with: "$2", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
      if !plain.isEmpty { pieces.append(plain); length += plain.utf8.count }
      if length > maxBytes { break }
    }
    return pieces.joined(separator: "\n")
  }

  /// Treat an answer as quoted text. Model output never becomes a runnable
  /// query, a hidden comment, an image reference or a new wiki-link.
  static func draft(_ answer: String) -> String {
    let quote = answer.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
      .map { line -> String in
        let escaped = line.reduce(into: "") { output, letter in
          if "\\[]<>!\u{60}".contains(letter) { output.append("\\") }
          if letter != "\0" { output.append(letter) }
        }
        return "> " + escaped
      }.joined(separator: "\n")
    return "# ChatGPT study draft\n\nReview this answer against your sources.\n\n" + quote + "\n"
  }
}
