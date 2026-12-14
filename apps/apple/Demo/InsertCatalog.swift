import Foundation

/// One source of truth for Insert, the keyboard slash palette and the + menu.
/// Keep names stable. Only these identifiers are kept in the pinned list.
enum BlockKind: String, CaseIterable, Codable, Identifiable, Sendable {
  case text = "Paragraph"
  case heading = "Heading"
  case task = "To-do"
  case bullet = "Bullet list"
  case numbered = "Numbered"
  case quote = "Quote"
  case whiteboard = "Whiteboard"
  case file = "File"
  case importBoard = "Link board"
  case diagram = "Study diagram"
  case illustration = "Illustration"
  case browser = "Web research"
  case formula = "Formula"
  case flashcard = "Flashcard"
  case worked = "Working"
  case recall = "Recall toggle"
  case definition = "Definition"
  case example = "Example"
  case link = "Note link"
  case source = "Citation"
  case table = "Table"
  case code = "Code"
  case divider = "Divider"
  case subheading = "Subheading"
  case summary = "Class recap"
  case lab = "Lab book"
  case results = "Results"
  case compare = "Compare"
  case plan = "Plan"
  case revision = "Revision"
  case idea = "Idea"
  case question = "Question"
  case warning = "Caution"
  case today = "Today"
  case time = "Time"
  case stamp = "Date & time"

  var id: Self { self }

  struct Section: Identifiable, Sendable {
    let id: String
    let blocks: [BlockKind]
  }
  static let sections: [Section] = [
    .init(id: "Write", blocks: [.text, .heading, .task, .bullet, .numbered, .quote]),
    .init(id: "Draw & attach", blocks: [.whiteboard, .file, .importBoard, .diagram, .illustration, .browser]),
    .init(id: "Study", blocks: [.formula, .flashcard, .worked, .recall, .definition, .example]),
    .init(id: "Links & structure", blocks: [.link, .source, .table, .code, .divider, .subheading]),
    .init(id: "Class templates", blocks: [.summary, .lab, .results, .compare, .plan, .revision]),
    .init(id: "Callouts & dates", blocks: [.idea, .question, .warning, .today, .time, .stamp])
  ]

  struct Details: Sendable {
    let icon: String
    let keywords: String
    let hint: String
    let markup: String
    init(_ icon: String, _ keywords: String, _ hint: String, _ markup: String = "") {
      self.icon = icon
      self.keywords = keywords
      self.hint = hint
      self.markup = markup
    }
  }

  var details: Details {
    switch self {
    // Write
    case .text: Details("text.alignleft", "text body plain p", "Start a plain paragraph.")
    case .heading: Details("textformat.size", "h2 heading section subtitle", "Start a new section.",
      "## ")
    case .task: Details("checklist", "task todo checkbox checklist check box tick action", "Start a checklist you can tick off.",
      "- [ ] ")
    case .bullet: Details("list.bullet", "bullet list dash unordered ul", "Start an unordered list.",
      "- ")
    case .numbered: Details("list.number", "ordered numbers numbered list steps ol", "Start a list of steps.",
      "1. ")
    case .quote: Details("quote.opening", "quote quotation blockquote", "Set a passage apart.",
      "> ")
    // Draw & attach
    case .whiteboard: Details("pencil.and.scribble", "whiteboard board draw sketch pen ink velin canvas", "Draw in a new Velin board and carry on below it.")
    case .file: Details("paperclip", "attach file pdf img image picture photo audio", "Copy a file into the vault and attach it.")
    case .importBoard: Details("link", "import board existing whiteboard velin excalidraw", "Link a Velin board or import an Excalidraw file.")
    case .diagram: Details("point.3.connected.trianglepath.dotted", "diagram concept map mindmap chart", "Make a diagram from study notes.")
    case .illustration: Details("photo.artframe", "illustration art picture visual", "Add a study illustration.")
    case .browser: Details("safari", "web browser research online search website", "Open the browser next to this note and clip a source.")
    // Study
    case .formula: Details("function", "formula math maths equation physics si units law", "Pick a checked equation and an optional worked example.")
    case .flashcard: Details("rectangle.on.rectangle", "flashcard card flash cards quiz revision question answer", "Write a question and answer for your next quiz.")
    case .worked: Details("equal.square", "working calculation worked solution method steps maths", "Lay out the known values, formula, steps and answer.",
      "### Working\n\n**Known values**  \n**Formula**  \n**Substitution**  \n**Answer and unit**  ")
    case .recall: Details("rectangle.expand.vertical", "toggle recall details collapse hide answer disclosure", "Insert a revealable question you can edit.",
      "<details><summary>Question</summary>Answer</details>")
    case .definition: Details("text.book.closed", "definition term glossary meaning vocabulary", "Define a new term.",
      "> **Definition** — ")
    case .example: Details("lightbulb", "example sample apply application", "Add an example beside a concept.",
      "> **Example** — ")
    // Links & structure
    case .link: Details("doc.on.doc", "link wikilink page reference related backlink wiki", "Find another note in this vault.",
      "[[")
    case .source: Details("quote.bubble", "citation reference source url bibliography link website", "Save a reference with an optional quotation.")
    case .table: Details("tablecells", "table grid cells rows columns", "Add a two-column Markdown table.",
      "| Column | Value |\n| --- | --- |\n| Item | Detail |")
    case .code: Details("chevron.left.forwardslash.chevron.right", "code fence snippet program programming", "Start a fenced code block.",
      "\u{60}\u{60}\u{60}\n\n\u{60}\u{60}\u{60}")
    case .divider: Details("minus", "divider horizontal rule separator line break hr", "Separate two sections.",
      "***")
    case .subheading: Details("textformat.size.smaller", "subtitle subheading h3 sub section", "Add a smaller heading.",
      "### ")
    // Class templates
    case .summary: Details("doc.text", "recap summary class notes cornell lesson key takeaways", "Capture the main idea, a question and a next step.",
      "## Main idea\n\n\n## Open question\n\n\n## Next step\n\n- [ ] ")
    case .lab: Details("testtube.2", "lab practical experiment laboratory report observation", "Plan a practical and record your observations.",
      "## Aim\n\n\n## Method\n\n1. \n\n## Observations\n\n\n## Conclusion\n\n")
    case .results: Details("chart.bar.xaxis", "results measurements sample readings trial repeat data uncertainty", "Record repeated readings with the units visible.",
      "| Quantity | Unit | Trial 1 | Trial 2 | Trial 3 |\n| --- | --- | --- | --- | --- |\n|  |  |  |  |  |")
    case .compare: Details("arrow.left.arrow.right", "compare comparison pros cons advantages alternatives evaluate", "Compare two options and explain your choice.",
      "| Criterion | Option A | Option B |\n| --- | --- | --- |\n| Strengths |  |  |\n| Limitations |  |  |\n\n**My choice and why**  ")
    case .plan: Details("list.clipboard", "agenda project plan goals milestone meeting", "Outline a goal, actions and a review.",
      "## Goal\n\n\n## Actions\n\n- [ ] \n\n## Review\n\n")
    case .revision: Details("graduationcap", "revision revise reflection self test study review practice", "Record what you remember and what to revisit.",
      "## From memory\n\n\n## What I missed\n\n\n## Practise again\n\n- [ ] ")
    // Callouts & dates
    case .idea: Details("lightbulb.fill", "tip idea insight important key callout hint", "Highlight one key idea.",
      "> **Key idea** — ")
    case .question: Details("questionmark.bubble", "question ask doubt clarify teacher", "Flag something to ask in class.",
      "> **Question** — ")
    case .warning: Details("exclamationmark.triangle", "warning caution check error mistake alert", "Mark a point to check.",
      "> **Check** — ")
    case .today: Details("calendar", "date today day", "Insert today’s date using your Mac’s format.")
    case .time: Details("clock", "time now clock", "Insert the current local time.")
    case .stamp: Details("calendar.badge.clock", "stamp timestamp date time log journal", "Add a dated entry with the current time.")
    }
  }

  var symbol: String { details.icon }

  func markup(at date: Date = Date(), locale: Locale = .autoupdatingCurrent) -> String {
    switch self {
    case .today: date.formatted(Date.FormatStyle(date: .long, time: .omitted).locale(locale))
    case .time: date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(locale))
    case .stamp: date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale))
    default: details.markup
    }
  }

  var placement: BlockPlacement.Focus {
    switch self {
    case .lab, .plan, .summary, .revision, .code: .line(1)
    case .worked: .line(2)
    case .compare: .line(5)
    case .file, .importBoard, .table, .divider, .recall, .illustration, .diagram,
         .whiteboard, .source, .flashcard, .formula, .results: .after
    default: .line(0)
    }
  }

  private static let index = allCases.enumerated().map { order, item in
    let title = item.rawValue.lowercased()
    let tokens = Set((title + " " + item.details.keywords).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init))
    return (item, order, title, tokens)
  }

  /// Give an exact command priority over incidental matches ("table" vs
  /// "comparison table"). Stable ordering keeps Return predictable.
  static func matches(_ input: String) -> [Self] {
    let query = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
      .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    if query.isEmpty { return allCases }
    let shortcut: Self? = switch query {
    case "link", "wiki": .link
    case "date": .today
    case "board", "velin": .whiteboard
    case "task": .task
    default: nil
    }
    let words = query.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    guard !words.isEmpty else { return [] }
    var hits = [(score: Int, item: Self)]()
    for (item, order, title, tokens) in index {
      let score: Int
      if shortcut == item { score = -1 }
      else if title == query { score = 0 }
      else if title.hasPrefix(query) { score = 1 }
      else if tokens.contains(query) { score = 2 }
      else if words.allSatisfy({ word in tokens.contains { $0.hasPrefix(word) } }) { score = 3 }
      else if title.contains(query) { score = 4 }
      else { continue }
      hits.append((score * index.count + order, item))
    }
    return hits.sorted { $0.score < $1.score }.map(\.item)
  }

  static func decodePins(_ value: String) -> [Self] {
    var seen: Set<Self> = []
    return value.split(separator: "|").compactMap { part in
      guard let item = Self(rawValue: String(part)), seen.insert(item).inserted else { return nil }
      return item
    }
  }
}
