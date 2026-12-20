import Foundation

/// Each result is a passage that can be opened, even when the language
/// model is unavailable. Revalidate both the note and the class checkpoint.
struct StudySource: Identifiable, Sendable {
  let page: URL
  let stamp: CatalogFileStamp
  let title: String
  let path: String
  let excerpt: String
  let offset: Int
  let lesson: ClassMatch?
  let semantic: Bool
  let lookup: String?
  var evidence: StudyEvidence?
  var possibleConnection = false
  var lookupMode: StudyLookup?
  var canExplain: Bool { !possibleConnection && lookupMode == nil && evidence != nil }

  var id: String { path + "|" + (lesson?.id.uuidString ?? String(offset)) }
  var kind: String { lesson?.label ?? (semantic ? "Similar idea" : "Note") }

  func validate(in vault: URL) throws {
    try NoteFiles.validate(page, in: vault)
    guard stamp == CatalogFileStamp(page) else { throw NoteFileError.changed }
    try lesson?.validate(in: vault)
    try evidence?.validate(in: vault)
  }
}

struct StudySearch: Sendable {
  struct Reply: Sendable {
    let sources: [StudySource]
    let answer: String?
    let followUp: String?
    let message: String?
  }

  private static let stop: Set<String> = [
    "is","am","in","it","of","on","to","an","as","or","be","at","do","if","by","we","my","so",
    "has","had","then","they","that","them","those","but","its","who","him","from","get","got",
    "last","their","want","know","learn","saying","happens","happened","happen",
    "how","what","which","that","from","the","why","did","can","will","was","should","could",
    "would","does","where","were","when","for","any","with","and","into","this","about","tell",
    "says","said","find","are","our","you","have","your","more","these","during","there","me",
    "please","notes","note","something","explain","show","give","define","class","mean","according"
  ]
  static func terms(_ question: String) -> [String] {
    let tokens = question.prefix(440).lowercased().split { !$0.isLetter && !$0.isNumber }
    var unique = Set<String>()
    return tokens.map(String.init).filter { $0.count >= 2 && !stop.contains($0) && unique.insert($0).inserted }
      .sorted { $0.count > $1.count }
  }

  let vault: URL
  let notes: [NoteFile]
  let worker: VaultSearchWorker
  let classes: ClassSearch
  let notebook: SemanticNotebook?
  let writing: Bool
  let recordings: Bool

  /// A weak but distinctive result can help someone find an earlier lesson.
  /// Do not create an answer or a link from it. Thresholds are cosine
  /// similarities, not probabilities of a correct answer.
  static func offersConnection(best: Float, next: Float?, termCount: Int) -> Bool {
    termCount >= 3 && best >= 0.40 && best < 0.49 && best >= (next ?? 0.30) + 0.10
  }

  func retrieve(_ query: String) async throws -> [StudySource] {
    let text = AssistantContext.prefix(String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(440)), bytes: 1800)
    let intent = StudyIntent(text)
    let lookupMode = StudyLookup(text)
    let words = intent.terms
    guard !text.isEmpty, !words.isEmpty || text.count < 5 else { return [] }
    var candidates = [(score: Double, source: StudySource)]()
    let root = vault.path.hasSuffix("/") ? vault.path : vault.path + "/"
    func add(_ page: URL, title: String, passage: String, offset: Int = 0, lesson: ClassMatch? = nil,
             meaning: Float? = nil, exact: Bool = false, lookup: String? = nil, lead: Bool = false) {
      guard page.path.hasPrefix(root), !passage.isEmpty,
            let stamp = CatalogFileStamp(page) else { return }
      let visible = String(passage.prefix(500))
      let overlap = Double(words.filter { visible.localizedCaseInsensitiveContains($0) }.count)
        / Double(max(1, words.count))
      let strong = exact || (meaning ?? 0) >= 0.49 ||
        (overlap >= 0.32 && (meaning ?? 1) >= IdeaMatch.previewThreshold)
      guard strong || lead else { return }
      var source = StudySource(page: page, stamp: stamp, title: title,
        path: String(page.path.dropFirst(root.count)), excerpt: visible, offset: offset, lesson: lesson,
        semantic: meaning != nil, lookup: lookup)
      source.possibleConnection = !strong
      source.lookupMode = lookupMode
      // A very similar revision question rarely explains the answer. Keep it
      // reachable, below passages with a statement or a worked example.
      let questionOnly = visible.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
      let score = (exact ? 2.0 : 0) + overlap * 0.85 + Double(meaning ?? 0)
        + intent.relevance(visible) - (questionOnly ? 1.8 : 0)
      candidates.append((score, source))
    }
    var tried = Set<String>()
    for term in [text] + Array(words.prefix(4)) where tried.insert(term.lowercased()).inserted {
      try Task.checkCancellation()
      if writing {
        let hits = try await worker.search(vault, query: term)
        for hit in hits.prefix(16) {
          let page = vault.appendingPathComponent(hit.relativePath)
          guard let index = Int(exactly: hit.paragraphUtf16Offset) else { continue }
          add(page, title: hit.title, passage: hit.excerpt, offset: index, exact: term == text, lookup: term)
        }
      }
      if recordings {
        for item in try await classes.find(term, in: vault, limit: 8) {
          add(item.page, title: item.title, passage: item.excerpt, lesson: item, exact: term == text)
        }
      }
    }
    try Task.checkCancellation()
    if let notebook {
      let considerLead = candidates.isEmpty && words.count >= 3
      let hits = (try? await notebook.matches(passages: [text], current: vault,
        pages: notes, privateQuery: true, includeWriting: writing, includeClasses: recordings,
        limit: 12, includeSearchLeads: considerLead)) ?? []
      try Task.checkCancellation()
      for (index, hit) in hits.enumerated() {
        let lead = considerLead && index == 0 && Self.offersConnection(
          best: hit.similarity, next: hits.dropFirst().first?.similarity, termCount: words.count)
        guard lead || hit.similarity >= IdeaMatch.previewThreshold else { break }
        let page = hit.page
        guard let stamp = page.catalogStamp, CatalogFileStamp(page.url) == stamp else { continue }
        if let point = hit.targetClass {
          if let mark = try? point.destination(page: page.url, title: page.title, vault: vault) {
            add(page.url, title: page.title, passage: hit.evidence, lesson: mark, meaning: hit.similarity, lead: lead)
          }
        } else if let file = try? NoteFiles.read(page.url, in: vault),
                  let range = file.0.range(of: hit.evidence, options: .literal) {
          add(page.url, title: page.title, passage: hit.evidence,
              offset: range.lowerBound.utf16Offset(in: file.0), meaning: hit.similarity, lead: lead)
        }
      }
    }
    var seen = Set<String>(), pages = [URL: Int](), excerpts = Set<String>()
    var result = [StudySource]()
    for (_, item) in candidates.sorted(by: {
      $0.score == $1.score ? $0.source.path < $1.source.path : $0.score > $1.score
    }) {
      try Task.checkCancellation()
      let identity = item.path + "|" + (item.lesson.map { $0.lecture.uuidString + "/" + $0.label } ?? String(item.offset))
      let textKey = item.excerpt.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
      guard !seen.contains(identity), !excerpts.contains(textKey), pages[item.page, default: 0] < 2,
            (try? item.validate(in: vault)) != nil else { continue }
      var verified = item
      if let lookup = item.lookup {
        // Index text is plain text (even for bold, links, tables and wrapped
        // lines). Resolve using the same parser against a stable read of the
        // original note. A stale snippet must never reach the tutor.
        guard let checked = try? await worker.resolve(vault, path: item.path, query: lookup),
              checked.hit.paragraphUtf16Offset == item.offset,
              checked.hit.excerpt == item.excerpt,
              checked.hit.title == item.title,
              CatalogFileStamp(item.page) == item.stamp else { continue }
        verified.evidence = try? StudyEvidence.note(item, text: checked.text, in: vault)
      } else if let lesson = item.lesson {
        verified.evidence = try? StudyEvidence.lecture(lesson, in: vault)
      } else if let content = try? NoteFiles.read(item.page, in: vault) {
        verified.evidence = try? StudyEvidence.note(item, text: content.0, in: vault)
      }
      try Task.checkCancellation()
      guard !verified.possibleConnection || verified.evidence != nil,
            (try? verified.validate(in: vault)) != nil else { continue }
      seen.insert(identity)
      excerpts.insert(textKey)
      result.append(verified)
      pages[item.page, default: 0] += 1
      if result.count >= 5 { break }
    }
    return result
  }

  func answer(_ query: String, using sources: [StudySource], engine: AssistantEngine = .shared) async throws -> Reply {
    guard !sources.isEmpty else { return Reply(sources: [], answer: nil, followUp: nil, message: nil) }
    try sources.forEach { try $0.validate(in: vault) }
    // Direct requests for figures and verbatim wording never enter the generative path,
    // including callers that retain sources while the user edits the question.
    if let mode = StudyLookup(query) ?? sources.first?.lookupMode {
      return Reply(sources: sources, answer: nil, followUp: nil,
                   message: mode.guidance(passages: sources.compactMap { $0.evidence?.text }))
    }
    let match = sources.prefix(3).filter { $0.canExplain }
    if match.isEmpty && sources.contains(where: { $0.possibleConnection }) {
      return Reply(sources: sources, answer: nil, followUp: nil,
                   message: "This page might be related. Check the passage before using it.")
    }
    guard !match.isEmpty else {
      return Reply(sources: sources, answer: nil, followUp: nil,
                   message: "I couldn’t trace a full passage to its source. Open the matches to check them.")
    }
    guard match.contains(where: { !$0.excerpt.hasSuffix("?") }) else {
      return Reply(sources: sources, answer: nil, followUp: nil,
                   message: "I found other questions, but no explanation. Ask the tutor or try a web search.")
    }
    let context = match.compactMap { $0.evidence?.text }
      .map { StudyClaimCheck.passage($0, budget: 330) }
      .filter { !$0.isEmpty }.joined(separator: "\n")
    guard !context.isEmpty else {
      return Reply(sources: sources, answer: nil, followUp: nil, message: "Open the original to read the full passage.")
    }
    do {
      let answer = try await TutorTurn.make(question: query, context: context, previous: nil, grounded: true, engine: engine)
      try Task.checkCancellation()
      try sources.forEach { try $0.validate(in: vault) }
      guard StudyClaimCheck.accepts(answer.answer, context: answer.excerpts) else {
        return Reply(sources: sources, answer: nil, followUp: nil,
                     message: "I couldn’t verify the wording or quantities in the answer. Check the passages below.")
      }
      let check = StudyClaimCheck.accepts(answer.check, context: answer.excerpts)
        ? answer.check : "How would you explain this in your own words?"
      return Reply(sources: sources, answer: answer.answer, followUp: check, message: nil)
    } catch let error as AssistantFailure {
      return Reply(sources: sources, answer: nil, followUp: nil, message: error.localizedDescription)
    }
  }
}
