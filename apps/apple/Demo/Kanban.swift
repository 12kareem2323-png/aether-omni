import Foundation

struct KanbanDocument {
  struct Card: Identifiable {
    let id: Int
    let title: String
    let range: Range<Int>
    let done: Bool
  }
  struct Column: Identifiable {
    let id: Int
    let title: String
    var cards: [Card] = []
  }
  let source: String
  let columns: [Column]
  private let lines: [String]
  private let newline: String

  static let template = "---\nkanban-plugin: board\n---\n\n## To do\n\n## In progress\n\n## Done\n"

  init?(_ text: String) {
    let body = NoteFiles.body(text)
    guard body.utf8.count < text.utf8.count else { return nil }
    let prefix = text.utf8.prefix(text.utf8.count - body.utf8.count)
    let header = String(decoding: prefix, as: UTF8.self)
    guard header.split(whereSeparator: \.isNewline).contains(where: {
      $0.wholeMatch(of: /kanban-plugin:[ \t]*["']?(?:board|basic)["']?[ \t]*/) != nil
    }) else { return nil }
    source = text
    newline = text.first(where: \.isNewline).map(String.init) ?? "\n"
    lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map { line in
      String(line) + (line.endIndex == text.endIndex ? "" : String(text[line.endIndex]))
    }
    let skip = header.reduce(0) { $1.isNewline ? $0 + 1 : $0 }
    var parsed: [Column] = [], i = skip
    var fence: (Character, Int)?
    while i < lines.count {
      let start = i
      let line = lines[i].trimmingCharacters(in: .newlines)
      i += 1
      if let mark = line.first, mark == "~" || mark == "\u{60}" {
        let count = line.prefix(while: { $0 == mark }).count
        if count >= 3 {
          if let open = fence {
            if open.0 == mark && count >= open.1 && line.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty { fence = nil }
          } else { fence = (mark, count) }
          continue
        }
      }
      guard fence == nil else { continue }
      if line.hasPrefix("%% kanban:settings") || line == "***" { break }
      if line.hasPrefix("## ") {
        parsed.append(Column(id: start, title: String(line.dropFirst(3))))
      } else if let m = line.firstMatch(of: /^[-*+] \[([ xX])\][ \t]+(.+)$/), !parsed.isEmpty {
        // Keep indented description and subtask lines attached to their parent.
        while i < lines.count && (lines[i].hasPrefix("  ") || lines[i].hasPrefix("\t")) { i += 1 }
        parsed[parsed.count - 1].cards.append(Card(id: start, title: String(m.output.2), range: start..<i, done: m.output.1 != " "))
      }
    }
    columns = parsed
  }

  func moving(_ cardID: Int, to columnID: Int, before target: Int? = nil) -> String? {
    guard let card = columns.lazy.flatMap(\.cards).first(where: { $0.id == cardID }),
          let column = columns.first(where: { $0.id == columnID }) else { return nil }
    let index: Int
    if let target {
      guard column.cards.contains(where: { $0.id == target }) else { return nil }
      index = target
    } else { index = column.cards.last?.range.upperBound ?? column.id + 1 }
    if card.range.lowerBound...card.range.upperBound ~= index { return source }
    var updated = lines
    let slice = Array(updated[card.range])
    updated.removeSubrange(card.range)
    insert(slice, at: index > card.id ? index - slice.count : index, into: &updated)
    return updated.joined()
  }

  func addingCard(_ title: String, to columnID: Int) -> String? {
    let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, !title.contains(where: \.isNewline),
          let column = columns.first(where: { $0.id == columnID }) else { return nil }
    var updated = lines
    insert(["- [ ] " + title + newline], at: column.cards.last?.range.upperBound ?? column.id + 1, into: &updated)
    return updated.joined()
  }

  private func insert(_ block: [String], at index: Int, into rows: inout [String]) {
    if index > 0 && rows[index-1].last?.isNewline != true { rows[index-1] += newline }
    var payload = block
    if index < rows.count, payload.last?.last?.isNewline != true { payload[payload.count-1] += newline }
    rows.insert(contentsOf: payload, at: index)
  }
}
