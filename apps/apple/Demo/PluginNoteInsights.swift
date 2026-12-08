import Foundation

/// Offline reading-time and study-card adaptations. See Resources/Obsidian for MIT notices.
struct PluginNoteInsights: Sendable {
  struct Card: Equatable, Sendable {
    let question: String
    let answer: String
  }

  private(set) var words = 0
  private(set) var totalTasks = 0
  private(set) var checkedTasks = 0
  private(set) var cards: [Card] = []
  private(set) var totalCards = 0
  private(set) var headings: [(level: Int, title: String)] = []
  private(set) var headingCount = 0

  var readingMinutes: Int { Int(ceil((Double(words) / 200 * 100).rounded() / 100)) }

  // Work scales with the body of the open document. A large deck can't retain the whole vault.
  static let previewLimit = 500

  init(body: String) {
    var fence: (character: Character, length: Int)?
    var insideComment = false
    // A local accumulator avoids retaining mutable self in enumerateLines' escaping closure.
    var result = Self()
    body.enumerateLines { line, stop in
      if Task.isCancelled { stop = true; return }
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      // At four columns Markdown treats these markers as indented code.
      let indent = line.prefix(while: { $0 == " " || $0 == "\t" })
      let indented = indent.prefix(4).count == 4 || indent.contains("\t")
      if !indented, let delimiter = trimmed.first, delimiter == "`" || delimiter == "~" {
        let length = trimmed.prefix(while: { $0 == delimiter }).count
        if length >= 3 {
          if let open = fence {
            if delimiter == open.character, length >= open.length,
               trimmed.dropFirst(length).trimmingCharacters(in: .whitespaces).isEmpty { fence = nil }
          } else if !insideComment { fence = (delimiter, length) }
          return
        }
      }
      guard fence == nil else { return }
      let visible = Self.excludingComments(trimmed, inside: &insideComment)
      guard !visible.isEmpty else { return }
      result.words += Self.countWords(in: visible)
      if let item = visible.firstMatch(of: /^(?:[-+*]|[0-9]+[.)])\s+\[([ xX])\](?:\s|$)/) {
        result.totalTasks += 1
        if item.output.1 != " " { result.checkedTasks += 1 }
      }
      if !indented, let heading = visible.firstMatch(of: /^(#{1,6})\s+(.+)/) {
        let title = String(heading.output.2).replacingOccurrences(
          of: #"\s+#+\s*$"#, with: "", options: .regularExpression)
        result.headingCount += 1
        if result.headings.count < Self.previewLimit {
          result.headings.append((heading.output.1.count, title))
        }
      }
      if let (card, reversed) = Self.flashcard(visible) {
        result.totalCards += reversed ? 2 : 1
        if result.cards.count < Self.previewLimit { result.cards.append(card) }
        if reversed, result.cards.count < Self.previewLimit {
          result.cards.append(Card(question: card.answer, answer: card.question))
        }
      }
    }
    self = result
  }

  private init() {}

  private static func excludingComments(_ line: String, inside: inout Bool) -> String {
    guard inside || line.contains("<!--") else { return line }
    var rest = line[...]
    var visible = ""
    while !rest.isEmpty {
      if inside {
        guard let end = rest.range(of: "-->") else { break }
        rest = rest[end.upperBound...]
        inside = false
      } else if let start = rest.range(of: "<!--") {
        visible += rest[..<start.lowerBound]
        rest = rest[start.upperBound...]
        inside = true
      } else {
        visible += rest
        break
      }
    }
    return visible.trimmingCharacters(in: .whitespaces)
  }

  // Port of the default inline separator ordering and code-span exclusion in
  // st3v3nmw/obsidian-spaced-repetition/src/parser.ts. Also respect escaped markers.
  private static func flashcard(_ text: String) -> (Card, Bool)? {
    guard text.contains("::") else { return nil }
    var cursor = text.startIndex
    var backticks = 0
    while cursor < text.endIndex {
      let tail = text[cursor...]
      if tail.first == "\\" {
        cursor = text.index(after: cursor)
        if cursor < text.endIndex { cursor = text.index(after: cursor) }
      } else if tail.first == "`" {
        let run = tail.prefix(while: { $0 == "`" }).count
        if run == backticks { backticks = 0 } else if backticks == 0 {
          let remainder = tail.dropFirst(run)
          if remainder.contains(String(repeating: "`", count: run)) { backticks = run }
        }
        cursor = text.index(cursor, offsetBy: run)
      } else if backticks == 0, tail.hasPrefix("::") {
        let reverse = tail.hasPrefix(":::")
        let left = text[..<cursor].trimmingCharacters(in: .whitespaces)
        let right = tail.dropFirst(reverse ? 3 : 2).trimmingCharacters(in: .whitespaces)
        guard !left.isEmpty, !right.isEmpty else { return nil }
        return (Card(question: left, answer: right), reverse)
      } else { cursor = text.index(after: cursor) }
    }
    return nil
  }

  // Adapted from avr/obsidian-reading-time's bundled ngryman/reading-time counter:
  // one count per CJK character, skip adjacent punctuation, count other word runs.
  private static func countWords(in text: String) -> Int {
    var words = 0
    var inWord = false
    var followingCJK = false
    for scalar in text.unicodeScalars {
      switch scalar.value {
      case 0x3040...0x309F, 0x4E00...0x9FFF, 0xAC00...0xD7A3, 0x20000...0x2EBE0:
        words += 1
        inWord = false
        followingCJK = true
      default:
        if scalar.properties.isWhitespace { inWord = false; continue }
        if followingCJK, CharacterSet.punctuationCharacters.contains(scalar) { continue }
        followingCJK = false
        if !inWord { words += 1; inWord = true }
      }
    }
    return words
  }

  var tableOfContents: String {
    let base = headings.map(\.level).min() ?? 1
    return headings.map { entry in
      let title = entry.title.replacingOccurrences(of: "]", with: "\\]")
      let encoded = entry.title.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? entry.title
      return String(repeating: "  ", count: entry.level - base) + "- [" + title + "](#" + encoded + ")"
    }.joined(separator: "\n")
  }
}

enum PluginSpreadsheet {
  enum ConversionError: LocalizedError {
    case empty, unsupported, tooLarge, malformed
    var errorDescription: String? {
      switch self {
      case .empty: "Copy cells from Numbers, Excel, or another spreadsheet first."
      case .unsupported: "The copied text needs at least two tab-separated columns."
      case .tooLarge: "Use up to 256 columns, 4,096 rows and one megabyte per conversion."
      case .malformed: "One of the copied cells has an unfinished or misplaced quote."
      }
    }
  }

  // TSV grid and column alignment to GFM, adapted from Ganessh Kumar R P's MIT Excel to Markdown Table.
  // Read a quoted cell with embedded tabs/newlines without treating them as a new row or column.
  static func markdown(_ input: String) throws -> String {
    guard input.utf8.count <= 1_048_576 else { throw ConversionError.tooLarge }
    guard !input.isEmpty else { throw ConversionError.empty }
    var rows: [[String]] = []
    var row: [String] = []
    var cell = ""
    var quoted = false
    var closedQuote = false
    var index = input.startIndex
    while index < input.endIndex {
      let character = input[index]
      index = input.index(after: index)
      if quoted {
        if character == "\"" {
          if index < input.endIndex, input[index] == "\"" { cell.append("\""); index = input.index(after: index) }
          else { quoted = false; closedQuote = true }
        } else if character.isNewline { cell.append("<br/>") } else { cell.append(character) }
      } else if character == "\t" || character.isNewline {
        row.append(cell)
        if row.count > 256 { throw ConversionError.tooLarge }
        cell = ""; closedQuote = false
        if character.isNewline {
          rows.append(row); row = []
          if rows.count > 4096 { throw ConversionError.tooLarge }
        }
      } else if closedQuote { throw ConversionError.malformed }
      else if character == "\"" && cell.isEmpty { quoted = true }
      else { cell.append(character) }
    }
    guard !quoted else { throw ConversionError.malformed }
    if !row.isEmpty || !cell.isEmpty || closedQuote { row.append(cell); rows.append(row) }
    guard let count = rows.map(\.count).max(), count >= 2 else { throw ConversionError.unsupported }
    guard count <= 256, rows.count <= 4096, rows.count * count <= 65_536 else { throw ConversionError.tooLarge }
    var align = Array(repeating: ":---", count: count)
    for col in rows[0].indices {
      let head = rows[0][col]
      let prefix = head.prefix(2).lowercased()
      if ["^r", "^c", "^l"].contains(prefix) {
        align[col] = prefix == "^r" ? "---:" : prefix == "^c" ? ":---:" : ":---"
        rows[0][col] = String(head.dropFirst(2))
      }
    }
    func render(_ cols: [String]) -> String {
      "| " + (0..<count).map { col in
        guard col < cols.count else { return "" }
        return cols[col].replacingOccurrences(of: "\\", with: "\\\\")
          .replacingOccurrences(of: "|", with: "\\|")
      }.joined(separator: " | ") + " |"
    }
    var rendered = rows.map(render)
    rendered.insert(render(align), at: 1)
    return rendered.joined(separator: "\n")
  }
}
