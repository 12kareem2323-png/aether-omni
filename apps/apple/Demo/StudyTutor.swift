import Foundation

struct TutorRequest: Identifiable, Sendable {
  let id = UUID()
  var prompt = ""
  var comparison: PassagePair?
  var selectedPassage: String?
  var reviewSession: UUID?

  static func linked(_ title: String, to idea: IdeaMatch) -> Self {
    Self(prompt: "Which idea connects these two passages?",
         comparison: PassagePair(firstTitle: title, first: idea.source,
                                 secondTitle: idea.page.title, second: idea.evidence))
  }

  /// Take a bounded copy before the tutor sheet changes first responder.
  /// Only visible text is eligible. Hidden Markdown and ghost text are excluded.
  static func selection(_ range: NSRange, in paragraph: String) -> Self? {
    guard range.length > 0, range.location != NSNotFound, let slice = Range(range, in: paragraph) else { return nil }
    let content = paragraph[slice].trimmingCharacters(in: .whitespacesAndNewlines)
    guard !content.isEmpty else { return nil }
    return Self(prompt: "Explain this", selectedPassage: AssistantContext.prefix(content, bytes: 1_100))
  }
}

enum TutorRoute: Sendable, Equatable {
  case chooseOmega, lesson(TutorSubject), writing, ask, review

  static func explicit(_ raw: String) -> Self? {
    if StudyReview.requested(raw) { return .review }
    let question = raw.lowercased().replacingOccurrences(of: "’", with: "'")
    let words = Set(question.split { !$0.isLetter && !$0.isNumber }.map(String.init))
    let formula = question.filter { !$0.isWhitespace && !"·×*".contains($0) }
    func has(_ choices: String...) -> Bool { !words.isDisjoint(with: choices) }
    if has("ohm","ohms","ohmic") || formula.contains("v=ir") || formula.contains("i=v/r") { return .lesson(.resistance) }
    if question.contains("angular velocity") || question.contains("angular speed") || has("rpm","radians") {
      return .lesson(.angular)
    }
    if has("omega","ω") || raw.contains("Ω") {
      if has("resistance","resistor","circuit","voltage") || (raw.contains("Ω") && !raw.contains("ω")) { return .lesson(.resistance) }
      if has("rotation","spinning","wheel","rotate","frequency") || raw.contains("ω") { return .lesson(.angular) }
      return .chooseOmega
    }
    if (has("newton","newtons","newtonian") && has("second","2nd","2","ii")) ||
         formula.contains("f=ma") || has("force") && has("mass","acceleration") { return .lesson(.newton) }
    if has("gpe", "mgh") || question.contains("gravitational potential") ||
         has("energy") && has("height","gravity","gravitational") { return .lesson(.potential) }
    if question.contains("kinetic energy") || question.contains("energy of motion") { return .lesson(.kinetic) }
    if has("torque","torques") || question.contains("turning moment") || question.contains("moment of a force") { return .lesson(.torque) }
    if question.contains("electric power") || question.contains("electrical power") || formula.contains("p=vi") || formula.contains("p=iv") { return .lesson(.power) }
    if has("wavelength","wavelengths") || question.contains("wave speed") || formula.contains("v=fλ") { return .lesson(.waves) }
    if has("current", "resistance", "voltage") && has("resistor", "resistance", "circuit") { return .lesson(.resistance) }
    if has("power", "watts") && has("voltage", "current", "lamp", "dc", "battery") { return .lesson(.power) }
    if let subject = LessonCalculation.topic(for: raw) { return .lesson(subject) }
    if has("write","writing","structure") && !has("code","formula","equation","symbol","unit","units") { return .writing }
    return nil
  }

  static func route(_ input: String, context: String = "", local: SemanticNotebook? = nil) async -> Self {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    if let route = explicit(text) { return route }
    let general = text.lowercased().trimmingCharacters(in: .punctuationCharacters)
    let useContext = ["explain this", "what is this", "what is this for", "why is this useful", "explain this note",
                      "teach me", "how does it work", "how does this work", "what is it for", "quiz me"].contains(general)
    let query = useContext ? String(context.prefix(450)) : text
    if useContext, let route = explicit(query) { return route }
    if query.isEmpty || query.contains("?") && query.count < 6 || general.contains("this note says") { return .ask }
    let subjects = TutorSubject.allCases
    let descriptions = subjects.map { $0.lesson.title + ". " + $0.lesson.explanation }
    if let local, let scores = try? await local.closest(to: query, among: descriptions),
       let (winner, score) = scores.first, score >= 0.51,
       score - (scores.dropFirst().first?.1 ?? 0) > 0.065 {
      return .lesson(subjects[winner])
    }
    return .ask
  }
}

/// All entry points share the same decision, including a conversation opened
/// from the mind map. Keep arithmetic out of the text generation worker.
struct TutorStep: Sendable {
  let route: TutorRoute
  var calculation: LessonCalculation? = nil
  var previous: String? = nil
  var guidance: String? = nil

  static func next(_ question: String, current: LessonCalculation? = nil,
                   previousRoute: TutorRoute? = nil, hasAnswer: Bool = false,
                   comparing: Bool = false, selection: String? = nil,
                   context: String = "", local: SemanticNotebook? = nil) async -> Self {
    if StudyReview.requested(question) { return Self(route: .review) }
    if let current, let updated = current.revising(question), case .solved(let before) = current.answer {
      return Self(route: .lesson(updated.subject), calculation: updated, previous: before.result)
    }

    let explicit = TutorRoute.explicit(question)
    let requested: TutorSubject?
    if case .lesson(let topic) = explicit { requested = topic } else { requested = nil }
    let numerical = question.contains(where: \.isNumber)
    let intent = question.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    let asksToChange = ["what if", "what happens if", "what would happen if", "what about", "how about",
                        "set ", "change ", "make ", "try ", "use ", "now ", "double ", "halve "]
      .contains(where: { intent.hasPrefix($0) })
    let relative = intent.firstMatch(of: /\b(?:double[ds]?|halv(?:e[ds]?|ing)|half|twice)\b/) != nil
    // A complete new example takes priority over a comparison, a prior
    // answer, and the writing coach. Never borrow missing units from the text.
    if let subject = requested ?? current?.subject, numerical {
      let candidate = LessonCalculation(subject, question: question)
      if candidate.fromQuestion {
        return Self(route: .lesson(subject), calculation: candidate)
      }
    }
    if let current, case .solved = current.answer,
       requested == nil || requested == current.subject,
       (asksToChange && (numerical || relative) || numerical && intent.first?.isNumber == true) {
      let prompt = current.suggestedFollowUp.map { " Try “" + $0 + "”" } ?? ""
      return Self(route: .lesson(current.subject), calculation: current,
                  guidance: "I kept your previous values. Name one input and include its unit." + prompt)
    }
    if explicit == .chooseOmega { return Self(route: .chooseOmega) }
    if comparing && requested == nil { return Self(route: .ask) }
    if previousRoute == .writing && requested == nil { return Self(route: .ask) }
    let route: TutorRoute
    if let current, requested == current.subject, !numerical {
      route = .ask
    } else if current != nil || hasAnswer || comparing {
      route = explicit ?? .ask
    } else {
      route = await TutorRoute.route(question, context: context, local: local)
    }
    guard case .lesson(let topic) = route else { return Self(route: route) }
    let calculation = LessonCalculation(topic, question: selection ?? question)
    return Self(route: route, calculation: calculation)
  }
}

struct TutorTurn: Sendable {
  let question: String
  let answer: String
  let check: String
  let excerpts: String
  let fromModel: Bool

  /// Separate a single check even when the local model adds quotes, a title
  /// or a line break. Keep formula punctuation and decimal points intact.
  static func separate(_ text: String) -> (answer: String, check: String) {
    if text.hasPrefix("Answer: "), let delimiter = text.range(of: "\nCheck: ") {
      let answer = String(text[..<delimiter.lowerBound].dropFirst(8))
        .trimmingCharacters(in: .whitespacesAndNewlines)
      let check = text[delimiter.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
      return (answer, check.hasSuffix("?") ? check : "How would you explain that in your own words?")
    }
    let clean = text.replacingOccurrences(of: "**", with: "")
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let check = "How would you explain that in your own words?"
    let surrounding = CharacterSet(charactersIn: " \t\n\"“”‘’'")
    let plain = clean.trimmingCharacters(in: surrounding)
    guard plain.last == "?" else { return (clean, check) }
    let end = plain.dropLast().lastIndex { ".!?".contains($0) }
    let cut = end.map { plain.index(after: $0) } ?? plain.startIndex
    let lead = String(plain[..<cut]).trimmingCharacters(in: .whitespaces)
    var tail = String(plain[cut...]).trimmingCharacters(in: surrounding)
    tail = tail.replacingOccurrences(
      of: #"(?i)^(?:(?:a |one |here is a |here’s a )?(?:(?:short|quick|simple) )?(?:question|check|follow-up)(?: (?:to check|for|of) (?:your )?understanding)?(?: (?:would be|is))?|your turn|try this)\s*[:,–—-]?\s+"#,
      with: "", options: .regularExpression).trimmingCharacters(in: surrounding)
    guard tail.count > 4 else { return (clean, check) }
    return (lead, tail)
  }

  static func practiceCheck(_ check: String, prompt: String, previous: Self?) -> String {
    let clean = check.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    let initial = prompt.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    let repeated = clean == initial || previous.map {
      clean == $0.check.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    } == true
    if initial == "which idea connects these two passages", previous == nil {
      let generic = ["passages", "two notes", "main idea", "common idea", "common theme", "both texts", "in common"]
      if repeated || generic.contains(where: { clean.contains($0) }) {
        return "Which detail from the first passage would you add to the second?"
      }
    }
    if repeated { return "Can you give an example in your own words?" }
    return check
  }

  static func make(question: String, context: String, previous: Self?, grounded: Bool, engine: AssistantEngine = .shared) async throws -> Self {
    let prompt = String(question.prefix(225))
    let request = AssistantContext(note: context, question: prompt)
    if grounded && request.passages.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return Self(question: prompt, answer: "There’s no text to work from yet.", check: "What did the teacher say or show?", excerpts: "", fromModel: false)
    }
    let reply = try await engine.teach(request, grounded: grounded, previous: previous)
    try Task.checkCancellation()
    let parts = separate(reply.text)
    var explanation = parts.answer
    if let echo = explanation.range(of: "Question: " + prompt, options: [.caseInsensitive]),
       echo.lowerBound > explanation.startIndex {
      explanation = String(explanation[..<echo.lowerBound]).trimmingCharacters(in: .whitespaces)
    }
    let check = practiceCheck(parts.check, prompt: prompt, previous: previous)
    return Self(question: prompt, answer: explanation, check: check,
                excerpts: grounded ? request.passages : "", fromModel: true)
  }
}

struct TutorStudyNotes: Sendable {
  let text: String
  let linkedCount: Int

  /// A clear topic mismatch needs a clarification, not a plausible-sounding
  /// guess. Broad requests ("explain this") and follow-ups keep their context.
  static func missingTopic(question: String, context: String, notebook: SemanticNotebook?) async throws -> Bool {
    guard let notebook, !context.isEmpty else { return false }
    let query = KnowledgeConnections.words(question).subtracting([
      "does", "what", "much", "many", "take", "here", "tell", "these", "help", "explain", "this",
      "mean", "that", "please", "summarise", "summarize", "understand", "which", "have", "with",
      "review", "passages", "passage", "simple", "something", "example", "examples", "based", "used", "work"
    ])
    guard !query.isEmpty, query.isDisjoint(with: KnowledgeConnections.words(context)) else { return false }
    let lines = context.split(whereSeparator: \.isNewline).prefix(6).map(String.init)
    guard let score = try await notebook.closest(to: question, among: lines).first?.1 else { return false }
    return score < 0.28
  }

  static func collect(page: NoteFile?, draft: String, vault: URL?, notes: [NoteFile],
                      includeRelated: Bool, query: String, notebook: SemanticNotebook?) async throws -> Self {
    let source = NoteFiles.body(draft)
    guard let page, let vault else { return Self(text: source, linkedCount: 0) }
    let quoted = page.classPassages.filter { $0.isCurrent(note: page.url) }
      .map { "[\($0.label)] \($0.words)" }
    let primary = AssistantContext(note: source, question: query).passages
    var context = [String(primary.prefix(520))] + quoted.prefix(2)
    var linkedCount = 0
    if includeRelated, let notebook {
      let hits = try await notebook.matches(passages: [String(query.prefix(440))], current: page.url, pages: notes, privateQuery: true, limit: 2)
      for hit in hits where hit.similarity >= 0.5 {
        guard let stamp = hit.page.catalogStamp, stamp == CatalogFileStamp(hit.page.url),
              (try? NoteFiles.validate(hit.page.url, in: vault)) != nil, hit.evidenceIsCurrent(from: page.url) else { continue }
        context.append("[\(hit.page.title.prefix(50))] \(hit.evidence.prefix(240))")
        linkedCount += 1
      }
    }
    if quoted.isEmpty && linkedCount == 0 { return Self(text: primary, linkedCount: 0) }
    return Self(text: context.joined(separator: "\n"), linkedCount: linkedCount)
  }
}
