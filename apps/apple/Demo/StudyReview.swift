import CryptoKit
import Foundation
import NaturalLanguage

/// A practice question is constructed from a student's own material or the
/// checked physics examples. No free-form model output is treated as a mark.
struct ReviewCard: Identifiable, Sendable, Equatable {
  enum Source: String, Sendable { case note = "Note", script = "Script", audio = "Recording", card = "Flashcard", application = "Practice" }
  let source: Source
  let label: String
  let prompt: String
  let answer: String
  let context: String
  var hint: String?
  var choices: [String] = []
  var id: String { Self.hash([prompt, answer, context].joined(separator: "\u{0}")) }
  var isGap: Bool { choices.isEmpty && source != .card }

  static func hash(_ text: String) -> String {
    Data(SHA256.hash(data: Data(text.utf8))).base64EncodedString()
  }

  func matches(_ attempt: String) -> Bool {
    let typed = attempt.trimmingCharacters(in: .whitespacesAndNewlines)
    if !isGap || answer.first?.isNumber == true || answer.first == "-" || answer.first == "+" || answer.first == "−" {
      return typed.replacingOccurrences(of: "−", with: "-") == answer.replacingOccurrences(of: "−", with: "-")
    }
    return typed.caseInsensitiveCompare(answer) == .orderedSame
  }

  /// Use the calculator's vocabulary to favour an idea the student can
  /// apply. A verb like "accelerates" can matter more than the object noun.
  private static let concepts: Set<String> = {
    var terms = Set(LessonCalculation.Quantity.allCases.flatMap { $0.spokenNames }
      .flatMap { $0.split(whereSeparator: \.isWhitespace).map(String.init) })
    terms.formUnion(["accelerate", "accelerates", "accelerated", "accelerating", "velocity", "temperature"])
    // Spoken aliases can identify a problem but make weak quiz answers.
    return terms.subtracting(["push", "rise", "field", "difference"])
  }()

  /// Prefer a measurement including its sign, otherwise a single noun that
  /// occurs once. Never split a decimal, scientific exponent or a unit.
  static func gap(_ sentence: String, source: Source, label: String, avoiding: Set<String> = []) -> Self? {
    let original = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (24...320).contains(original.count), !original.hasSuffix("?"),
          !original.contains("::"), !original.contains("<!--"), !original.contains("____"),
          !original.contains("://"), !original.contains("[["), !original.contains("]("),
          !original.contains("<details>"), !original.contains("\u{60}"),
          original.split(whereSeparator: \.isWhitespace).count >= 5 else { return nil }

    // A provenance label belongs beside a source, not in a recall exercise.
    let terms = KnowledgeConnections.words(original)
    if !terms.isDisjoint(with: ["sample", "practice", "demo", "example"]),
       !terms.isDisjoint(with: ["speech", "audio", "recording", "transcript"]),
       !terms.isDisjoint(with: ["synthetic", "simulated", "fictional", "generated"]) { return nil }
    let measurement = original.firstMatch(of: /(?:^|[\s(=])([+−-]?[0-9]+(?:[.,][0-9]+)?(?:[eE][+−-]?[0-9]+)?)\s*(?:degrees|°[CF]|rpm|rad\/s|m\/s²|m\/s|mm|cm|km|kg|g|N|kN|m|Hz|J|kJ|W|kW|s|ms|V|A|Ω|%)(?:\b|[., ]|$)/)
    // A label stays visible while the learner types. It must not supply
    // the missing word. Also skip numbers that repeat within the sentence.
    let visible = KnowledgeConnections.words(label)
    var target: Range<String.Index>?
    if let measurement, !avoiding.contains(String(measurement.output.1).lowercased()),
       !(source == .note && label.contains(measurement.output.1)),
       !original[..<measurement.output.1.startIndex].contains(measurement.output.1),
       !original[measurement.output.1.endIndex...].contains(measurement.output.1) {
      let numeric = measurement.output.1
      target = numeric.startIndex..<numeric.endIndex
    } else {
      let candidates = terms.subtracting(avoiding).subtracting(visible)
        .subtracting(["class", "example", "explain", "today", "session", "teacher", "something", "another",
                      "experiment", "recording", "practice", "question", "answer", "measured", "recorded", "synthetic"])
      var nouns = Set<String>()
      let tagger = NLTagger(tagSchemes: [.lexicalClass])
      tagger.string = original
      tagger.enumerateTags(in: original.startIndex..<original.endIndex, unit: .word, scheme: .lexicalClass,
                           options: [.omitWhitespace, .omitPunctuation]) { tag, range in
        if tag == .noun { nouns.insert(original[range].lowercased()) }
        return true
      }
      let words = original.matches(of: /\b\p{L}{4,32}\b/)
      let frequency = Dictionary(grouping: words) { $0.output.lowercased() }
      let eligible = words.filter {
        let key = $0.output.lowercased()
        return candidates.contains(key) && frequency[key]?.count == 1
      }
      // Stable ties favour a term later in the sentence, after its context.
      func score(_ term: Substring) -> Int {
        let word = term.lowercased()
        return (concepts.contains(word) ? 22 : 0) + (nouns.contains(word) ? 10 : 0) + min(10, term.count)
      }
      target = eligible.reversed().max { score($0.output) < score($1.output) }?.range
    }
    guard let target else { return nil }
    let token = String(original[target])
    let masked = original.replacingCharacters(in: target, with: "____")
    let hint = token.allSatisfy(\.isLetter) ? "Starts with “\(token.prefix(1))” and has \(token.count) letters." :
      "Look at the units. The number has \(token.filter(\.isNumber).count) digits."
    return Self(source: source, label: label, prompt: masked, answer: token, context: original, hint: hint)
  }
}

/// A comparison has exactly two quoted sources. This value has no vault URL
/// and no access to the rest of either note or its recordings.
struct PassagePair: Sendable {
  let firstTitle, first, secondTitle, second: String
  var context: String { "[\(firstTitle)] \(first)\n[\(secondTitle)] \(second)" }

  func cards() -> [ReviewCard] {
    let question = "What connects “\(firstTitle)” and “\(secondTitle)”? Explain it in your own words."
    let comparison = ReviewCard(source: .card, label: "Compare the two notes", prompt: question,
                                answer: context, context: context,
                                hint: "Look for one shared idea. Do the two passages agree?")
    var cards = [comparison]
    var used = Set<String>()
    for (title, text) in [(firstTitle, first), (secondTitle, second)] {
      let tokenizer = NLTokenizer(unit: .sentence)
      tokenizer.string = text
      tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
        guard let card = ReviewCard.gap(String(text[range]), source: .note, label: title,
                                        avoiding: used) else { return !Task.isCancelled }
        cards.append(card)
        used.insert(card.answer.lowercased())
        return false
      }
    }
    return cards
  }
}

struct StudyReview: Sendable {
  static func requested(_ text: String) -> Bool {
    let intent = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    return ["quiz", "quiz me", "quick quiz", "test me", "review this note", "quiz me on this note", "practice this note",
            "test me on this note", "quiz me on this class", "test me on this class", "quiz these passages", "quiz me on this link", "quiz me on these notes"].contains(intent)
  }

  static func cards(body: String, points: [LecturePoint]) -> [ReviewCard] {
    let markdown = NoteFiles.body(body)
    let blocks = MarkdownBlock.parse(markdown)
    let content = MarkdownBlock.ideaBlocks(in: blocks, limit: 12).compactMap(\.ideaText)
    var manual = [ReviewCard](), spoken = [ReviewCard](), script = [ReviewCard](), note = [ReviewCard]()
    var application = [ReviewCard]()
    var used = Set<String>()
    var covered = Set<TutorSubject>()

    func personal(_ question: String, _ answer: String) {
      guard !question.isEmpty, !answer.isEmpty, question.count <= 320, answer.count <= 500,
            !(question == "Question" && answer == "Answer") else { return }
      manual.append(ReviewCard(source: .card, label: "Your flashcard", prompt: question,
                               answer: answer, context: question + "\n" + answer))
    }
    for input in PluginNoteInsights(body: markdown).cards.prefix(12) { personal(input.question, input.answer) }
    for item in blocks where !item.isCode && item.source.hasPrefix("<details>") && manual.count < 24 {
      if let block = RecallBlock(item.source) { personal(block.question, block.answer) }
    }

    func makeCards(_ text: String, _ source: ReviewCard.Source, _ label: String) -> [ReviewCard] {
      guard !Task.isCancelled, !text.contains("::") else { return [] }
      if case let .lesson(subject) = TutorRoute.explicit(text), covered.insert(subject).inserted {
        let lesson = subject.lesson
        for challenge in lesson.challenges {
          application.append(ReviewCard(source: .application, label: lesson.title,
            prompt: challenge.prompt, answer: challenge.choices[challenge.answer], context: challenge.working,
            hint: challenge.hint, choices: challenge.choices))
        }
      }
      var cards = [ReviewCard]()
      let tokenizer = NLTokenizer(unit: .sentence)
      tokenizer.string = text
      tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
        if let card = ReviewCard.gap(String(text[range]), source: source, label: label, avoiding: used) {
          cards.append(card)
          used.insert(card.answer.lowercased())
        }
        return cards.count < 2 && !Task.isCancelled
      }
      return cards
    }
    for point in points.prefix(30) where point.topic == .account {
      let evidence = point.source
      if evidence.id.hasPrefix("V") { spoken += makeCards(evidence.body, .audio, evidence.label) }
      if evidence.id.hasPrefix("S") { script += makeCards(evidence.body, .script, evidence.label) }
    }
    for sentence in content { note += makeCards(sentence, .note, "Your note") }
    let groups = [manual, spoken, script, application, note]
    var seen = Set<String>()
    var prompts = Set<String>()
    var cards = [ReviewCard]()
    for i in 0..<(groups.map(\.count).max() ?? 0) {
      for group in groups where group.indices.contains(i) {
        let card = group[i]
        guard seen.insert(card.context.lowercased()).inserted,
              prompts.insert(card.prompt.lowercased()).inserted else { continue }
        cards.append(card)
      }
    }
    return cards
  }

  /// Work from the currently open page and its latest *finished* class. The
  /// class supplied by a brief has priority and cannot silently change.
  static func from(page: URL?, body: String, session: UUID?, vault: URL?) throws -> [ReviewCard] {
    var points = [LecturePoint]()
    if let page, let vault {
      try NoteFiles.validate(page, in: vault)
      let files = LectureFiles(note: page)
      let candidates = session.map { [$0] } ?? Array(((try? files.list()) ?? []).prefix(4))
      for id in candidates {
        try Task.checkCancellation()
        guard let doc = try? files.load(id), doc.transcriptionPending != true, !doc.points.isEmpty else {
          if session != nil { throw NoteFileError.changed }
          continue
        }
        points = doc.points
        break
      }
    }
    return cards(body: body, points: points)
  }

  private(set) var cards: [ReviewCard]
  private(set) var position = 0
  private(set) var retry: [ReviewCard] = []
  var current: ReviewCard? { cards.indices.contains(position) ? cards[position] : nil }
  var learned: Int { position - retry.count }

  init(_ cards: [ReviewCard]) { self.cards = cards }
  mutating func mark(known: Bool) {
    guard let current else { return }
    if !known { retry.append(current) }
    position += 1
  }
  mutating func repeatMissed() {
    if !retry.isEmpty { self = Self(retry) }
  }
}

/// Local ordering only. Each key is derived from the page and the exact
/// question and answer. No note text or student's typed attempts are stored.
struct ReviewProgress: Sendable {
  private struct Rating: Codable, Sendable {
    var last: Date
    var interval: Int
    var due: Date { last.addingTimeInterval(Double(interval) * 86_400) }
  }
  private var ratings = [String: Rating]()
  private let pageKey: String
  private var storage: String
  private static func key(_ vault: URL) -> String { "AetherNotes.quiz." + ReviewCard.hash(vault.standardizedFileURL.path) }
  private func key(_ card: ReviewCard) -> String { ReviewCard.hash(pageKey + card.id) }
  init(vault: URL, page: URL, data: Data? = nil) {
    pageKey = ReviewCard.hash(page.standardizedFileURL.path)
    storage = Self.key(vault)
    if let data, let history = try? JSONDecoder().decode([String: Rating].self, from: data) {
      ratings = history.filter { (0...21).contains($0.value.interval) }
    }
  }
  var encoded: Data? { try? JSONEncoder().encode(ratings) }

  @MainActor static func read(vault: URL, page: URL) -> Self {
    Self(vault: vault, page: page, data: UserDefaults.standard.data(forKey: key(vault)))
  }
  @MainActor static func forget(_ vault: URL) { UserDefaults.standard.removeObject(forKey: key(vault)) }
  @MainActor func save() {
    if let encoded { UserDefaults.standard.set(encoded, forKey: storage) }
  }
  mutating func mark(_ card: ReviewCard, known: Bool, at date: Date = .now) {
    let token = key(card)
    let previous = ratings[token]
    // Repeating a card several times in one sitting cannot earn weeks of spacing.
    let days = (previous?.due ?? .distantPast) <= date ? (previous?.interval ?? 0) : 0
    let interval = known ? (days == 0 ? max(previous?.interval ?? 0, 1) : min(21, days * 2)) : 0
    ratings[token] = Rating(last: date, interval: interval)
    if ratings.count > 512 {
      ratings = Dictionary(uniqueKeysWithValues: ratings.sorted { $0.value.last > $1.value.last }.prefix(512).map { ($0.key, $0.value) })
    }
  }
  func ordered(_ cards: [ReviewCard], at date: Date = .now) -> [ReviewCard] {
    // Prioritise cards marked "Again", then due cards, new cards and finally
    // recent successes. An explicit review is always available.
    func priority(_ card: ReviewCard) -> (Int, Date) {
      guard let rating = ratings[key(card)] else { return (2, .distantPast) }
      return (rating.interval == 0 ? 0 : rating.due <= date ? 1 : 3, rating.due)
    }
    return cards.sorted { priority($0) < priority($1) }
  }
}
