import Foundation
import NaturalLanguage

/// Study aids stay derived. The model can choose among numbered passages,
/// but cannot write a claim, change a date or silently schedule a task.
struct NoteRecap: Sendable {
  struct Point: Sendable, Identifiable, Equatable {
    let id: Int
    let passage: String
    let section: String
    let taskLine: String?

    var asTask: String? {
      guard let line = taskLine, !line.isEmpty else { return nil }
      if let bullet = line.firstMatch(of: /^((?:[-+*]|\d+[.)])\s+)/) {
        return String(bullet.1) + "[ ] " + line[bullet.range.upperBound...]
      }
      return "- [ ] " + line
    }
  }
  let ideas: [Point]
  let next: [Point]
  let questions: [Point]
  let modelPicked: Bool
  let limited: Bool
  var isEmpty: Bool { ideas.isEmpty && next.isEmpty && questions.isEmpty }

  var markdown: String {
    [("Key ideas", ideas), ("Next steps and deadlines", next), ("Open questions", questions)]
      .filter { !$0.1.isEmpty }.map { title, passages in
        "## " + title + "\n" + passages.map { "- " + $0.passage }.joined(separator: "\n")
      }.joined(separator: "\n\n")
  }

  /// Limit inference input independently of page length. Prefer a spread of
  /// sections to sending the first screenful of a long lesson every time.
  static func prepare(_ rows: [MarkdownBlock], engine: AssistantEngine? = .shared) async throws -> Self {
    try Task.checkCancellation()
    let scan = Array(rows.prefix(12_000))
    let scaffold = MarkdownBlock.classScaffold(in: scan)
    var insideComment = false, limited = scan.count != rows.count
    var ideas = [(point: Point, score: Int)]()
    var questions = [Point](), actions = [Point]()
    var seen = Set<String>()
    var heading = "", chars = 0
    let tokenizer = NLTokenizer(unit: .sentence)
    for row in scan {
      try Task.checkCancellation()
      chars += row.length
      guard chars <= 240_000 else { limited = true; break }
      guard !row.isCode, !scaffold.contains(row.id) else { continue }
      let line = PluginNoteInsights.excludingComments(row.source, inside: &insideComment)
      guard let first = line.first, !"!|><".contains(first), !line.hasPrefix("<!--"),
            !row.source.hasPrefix("    "), !row.source.hasPrefix("\t"),
            !line.contains("://"), !line.contains("[["), !line.contains("]("),
            !line.contains("\u{60}"), !line.contains("::"), line.count <= 4_000 else { continue }
      if let title = line.firstMatch(of: /^#{1,6}\s+(.+)$/) {
        heading = String(title.1.prefix(80))
        continue
      }
      let check = line.firstMatch(of: /^(?:[-+*]|\d+[.)])\s+\[([^\]])\]\s*(.*)$/)
      if let check, check.1 != " " { continue }
      let original = (check.map { String($0.2) } ?? line)
        .replacingOccurrences(of: #"^(?:[-+*]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespaces)
      guard original.count >= 3, original.contains(where: \.isLetter) else { continue }
      let kind = LectureTopic.classify(line)
      tokenizer.string = original
      let sentences = tokenizer.tokens(for: original.startIndex..<original.endIndex)
      for (index, range) in sentences.enumerated() {
        let words = original[range].trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.count >= 3, words.count <= 460, seen.insert(words.lowercased()).inserted else { continue }
        let label = index == 0 ? kind : LectureTopic.classify(words)
        let question = words.hasSuffix("?") || words.hasSuffix("？") || words.hasSuffix("؟")
        let eligible = !question && label == .action && check == nil && line == row.source
          && sentences.count == 1 && !line.hasPrefix("#")
        let point = Point(id: row.id, passage: words, section: heading, taskLine: eligible ? line : nil)
        if question {
          if questions.count < 3 { questions.append(point) }
        } else if label != .account {
          if actions.count < 5 { actions.append(point) }
        } else if words.count >= 22 {
          let score = (words.count <= 200 ? 2 : 0) + (index == 0 ? 1 : 0)
            + (words.firstMatch(of: /\s(?:is|are|means|because|therefore|=|explains|describes)\s/) != nil ? 2 : 0)
          ideas.append((point, score))
        }
      }
    }
    // Take only one candidate per distinct paragraph. Keep the rest of the
    // recap compact, even when a note contains hundreds of open tasks.
    var candidates = [Point](), offsets = Set<Int>()
    let ordered = ideas.sorted { a, b in a.score == b.score ? a.point.id < b.point.id : a.score > b.score }
    var headings = Set<String>()
    for (point, _) in ordered where candidates.count < 6 && !point.section.isEmpty {
      if headings.insert(point.section).inserted && offsets.insert(point.id).inserted { candidates.append(point) }
    }
    for (point, _) in ordered where candidates.count < 6 && offsets.insert(point.id).inserted {
      candidates.append(point)
    }
    var picked = false
    if candidates.count > 1, let engine {
      let budget = 1050 / candidates.count
      let options = candidates.map { AssistantContext.prefix($0.passage, bytes: budget) }
      do {
        let best = try await engine.preferredExcerpt(options,
          question: "Which sentence best explains the main idea of this page?", background: true)
        try Task.checkCancellation()
        candidates.insert(candidates.remove(at: best), at: 0)
        picked = true
      } catch is CancellationError { throw CancellationError() }
      catch { /* The quoted passages remain useful without the optional model. */ }
    }
    try Task.checkCancellation()
    return Self(ideas: Array(candidates.prefix(2)), next: actions, questions: questions,
                modelPicked: picked, limited: limited)
  }
}
