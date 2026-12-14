import AppKit
import Foundation

@main struct InsertCheck {
  @MainActor static func main() throws {
    let all = BlockKind.allCases
    precondition(all.count == 36 && BlockKind.sections.flatMap(\.blocks) == all)
    precondition(BlockKind.decodePins("To-do|missing|To-do|Whiteboard") == [.task, .whiteboard])
    let queries: [String: BlockKind] = [
      "/": .text, "/date": .today, "h3": .subheading, "/WhiteBoard": .whiteboard,
      "equation": .formula, "/maths": .formula, "excalidraw": .importBoard, "class recap": .summary,
      "/source": .source, "PDF": .file, "img": .file, "checklist": .task, " /text ": .text,
      "quiz": .flashcard, "heading": .heading, "/table": .table, "toggle": .recall, "/wiki": .link,
      "lab": .lab, "/compare": .compare, "time": .time, "work": .worked
    ]
    for (query, kind) in queries {
      precondition(BlockKind.matches(query).first == kind, "Unexpected block for \(query): \(BlockKind.matches(query))")
    }
    precondition(BlockKind.matches("no match should be returned").isEmpty)
    let date = Date(timeIntervalSince1970: 1_795_000_000)
    let locale = Locale(identifier: "en_GB")
    let today = BlockKind.today.markup(at: date, locale: locale)
    precondition(WritingSuggestion.instant("/today", now: date, locale: locale)?.insertion == today)
    let front = "Why <this> & that?", back = "x > 0, y < 1"
    let flashcard = RecallBlock.markdown(question: front, answer: back)
    let quiz = StudyReview.cards(body: flashcard, points: [])
    precondition(quiz.contains { $0.answer == back })
    let citation = StudyMarkup.citation("A [source]", address: "https://example.org/info", quote: "a\n- [ ] task")!
    precondition(!citation.contains("\n") && citation.contains("https://example.org/info"))
    for bad in ["javascript:alert(0)", "file:///etc/hosts", "https://user:pw@example.com", "x\nhttp://example.org", "https://"] {
      precondition(StudyMarkup.citation("A", address: bad, quote: "") == nil)
    }
    for subject in TutorSubject.allCases {
      let formula = StudyMarkup.formula(subject, example: true)
      precondition(formula.contains(subject.lesson.formula) && formula.contains(subject.lesson.example))
    }
    for kind in all {
      precondition(NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil) != nil, kind.symbol)
      precondition(BlockKind.matches(kind.rawValue).first == kind)
      let markup: String
      switch kind {
      case .browser: continue
      case .formula: markup = StudyMarkup.formula(.newton, example: true)
      case .flashcard: markup = flashcard
      case .source: markup = citation
      case .file, .diagram, .illustration: markup = "![test](image.png)"
      case .whiteboard, .importBoard: markup = "![board](test.engboard)"
      default: markup = kind.markup(at: date, locale: locale)
      }
      for newline in ["\n", "\r\n", "\r"] {
        let before = "\u{feff}---\ntitle: Test\n---\n# 🛠️ Lab\n".replacingOccurrences(of: "\n", with: newline)
        let suffix = newline + "Next café 👋"
        let slash = "/\(kind.rawValue)"
        let document = before + slash + suffix
        guard let edit = BlockPlacement(in: document, at: .init(at: before.utf16.count, replacing: slash),
                                        insert: markup, focus: kind.placement) else {
          fatalError("Failed to place \(kind) with \(String(reflecting: newline))")
        }
        precondition(edit.source.hasPrefix(before) && edit.source.hasSuffix(suffix))
        let placed = (edit.source as NSString).substring(with: NSRange(location: before.utf16.count, length: edit.replacement.utf16.count))
        precondition(placed == edit.replacement)
        let undo = PageEdits.Edit(before: slash, after: edit.replacement, offset: before.utf16.count)
        precondition(undo.replacing(in: edit.source, backwards: true)?.utf8.elementsEqual(document.utf8) == true)
        precondition(undo.replacing(in: document, backwards: false) == edit.source)
        precondition(edit.caret != nil && edit.isCode == (kind == .code))
      }
    }
    let fenced = "~~~swift\n\n~~~\n\nLast"
    let insertion = BlockPlacement(in: fenced, at: .init(at: 9), insert: "New", focus: .after)
    precondition(insertion?.source == "~~~swift\n\n~~~\nNew\n\nLast", String(describing: insertion?.source))
    let list = "- [ ] A\n- [x] B\n\nLast"
    let after = BlockPlacement(in: list, at: .init(at: 0), insert: "New", focus: .line(0))
    precondition(after?.source == "- [ ] A\n- [x] B\nNew\n\nLast")
    precondition(BlockPlacement(in: list, at: .init(at: 0, replacing: "/table"), insert: "#", focus: .after) == nil)
    precondition(BlockPlacement(in: list, at: .init(at: 500), insert: "O", focus: .after) == nil)
    print("PASS 36 insert choices, aliases, pinned blocks, citation safety, flashcards, formulas, grouped insertion, undo and three line endings")
  }
}
