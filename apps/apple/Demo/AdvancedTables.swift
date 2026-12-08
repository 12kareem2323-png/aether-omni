import Foundation

/// Native editor for rectangular GFM pipe tables. Keeps the original markup of every untouched cell.
struct AdvancedTables {
  enum Alignment: String, CaseIterable {
    case natural = "Default", left = "Left", center = "Center", right = "Right"

    var marker: String {
      switch self {
      case .natural: "---"
      case .left: ":---"
      case .center: ":---:"
      case .right: "---:"
      }
    }
  }

  fileprivate struct Row {
    var prefix: String
    var cells: [String]
    var suffix: String
    var newline: String
    private var edits: [Int: String] = [:]

    init?(line: MarkdownBlock) {
      let text = line.source
      var parts: [String] = []
      var start = text.startIndex
      var escaped = false
      for index in text.indices {
        let c = text[index]
        if c == "|" && !escaped {
          parts.append(String(text[start..<index]))
          start = text.index(after: index)
        }
        escaped = c == "\\" ? !escaped : false
      }
      guard !parts.isEmpty else { return nil }
      parts.append(String(text[start...]))
      prefix = parts.first?.allSatisfy(\.isWhitespace) == true ? parts.removeFirst() + "|" : ""
      suffix = parts.last?.allSatisfy(\.isWhitespace) == true ? "|" + parts.removeLast() : ""
      guard !parts.isEmpty else { return nil }
      cells = parts
      newline = line.separator
    }

    init(values: [String], like other: Row? = nil, newline: String) {
      self.newline = newline
      prefix = other?.prefix ?? "|"
      suffix = other?.suffix ?? "|"
      cells = values.map { " " + $0 + " " }
    }

    var source: String { prefix + cells.indices.map(serialized).joined(separator: "|") + suffix }

    mutating func insert(_ raw: String, at index: Int) {
      cells.insert(raw, at: index)
      edits = Dictionary(uniqueKeysWithValues: edits.map { ($0.key < index ? $0.key : $0.key + 1, $0.value) })
    }

    // Expose literal pipes in the grid, while retaining Markdown formatting inside each cell.
    // 2n + 1 slashes before a pipe in a source cell represent n slashes and a literal pipe.
    static func translatePipes(_ value: String, encoding: Bool) -> String {
      var result = "", slashes = 0
      for c in value {
        if c == "\\" { slashes += 1; continue }
        let count = c == "|" ? (encoding ? 2 * slashes + 1 : slashes / 2) : slashes
        result += String(repeating: "\\", count: count)
        result.append(c)
        slashes = 0
      }
      return result + String(repeating: "\\", count: slashes)
    }

    func value(at column: Int) -> String {
      edits[column] ?? Self.translatePipes(cells[column].trimmingCharacters(in: .whitespaces), encoding: false)
    }

    mutating func set(_ value: String, at column: Int) {
      let base = Self.translatePipes(cells[column].trimmingCharacters(in: .whitespaces), encoding: false)
      edits[column] = base.utf8.elementsEqual(value.utf8) ? nil : value
    }

    private func serialized(_ column: Int) -> String {
      let old = cells[column]
      guard let value = edits[column] else { return old }
      let whitespace = old.prefix(while: \.isWhitespace)
      let leading = whitespace.count >= 2 && whitespace.count == old.count ? whitespace.dropLast() : whitespace
      let trailing = old.dropFirst(leading.count).reversed().prefix(while: \.isWhitespace).reversed()
      let flat = value.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: "<br>")
      let encoded = Self.translatePipes(flat, encoding: true)
      let padding = trailing.isEmpty && encoded.last == "\\" ? " " : String(trailing)
      return String(leading) + encoded + padding
    }
  }

  struct Table {
    fileprivate let range: NSRange?
    fileprivate var rows: [Row] // Row zero is the header.
    fileprivate var divider: Row
    fileprivate let newline: String
    var rowCount: Int { rows.count }
    var columnCount: Int { divider.cells.count }
    var title: String { rows[0].cells.indices.map { rows[0].value(at: $0) }.joined(separator: " · ") }
    func value(row: Int, column: Int) -> String { rows[row].value(at: column) }
    mutating func set(_ value: String, row: Int, column: Int) { rows[row].set(value, at: column) }

    func alignment(column: Int) -> Alignment {
      let m = divider.value(at: column)
      if m.hasPrefix(":") { return m.hasSuffix(":") ? .center : .left }
      return m.hasSuffix(":") ? .right : .natural
    }

    mutating func align(_ alignment: Alignment, column: Int) {
      guard self.alignment(column: column) != alignment else { return }
      divider.set(alignment.marker, at: column)
    }

    mutating func addColumn(at index: Int) {
      precondition((0...columnCount).contains(index))
      for row in rows.indices {
        rows[row].insert(row == 0 ? " Column \(columnCount + 1) " : "  ", at: index)
      }
      divider.insert(" --- ", at: index)
    }

    mutating func addRow() {
      rows.append(Row(values: Array(repeating: "", count: columnCount), like: rows.last, newline: newline))
    }

    fileprivate var markdown: String {
      var lines = [rows[0], divider]
      lines.append(contentsOf: rows.dropFirst())
      var result = ""
      for (i, row) in lines.enumerated() {
        result += row.source
        if i + 1 < lines.count { result += row.newline.isEmpty ? newline : row.newline }
      }
      return result
    }
  }

  let source: String
  let tables: [Table]
  private let newline: String

  init(_ source: String) {
    self.source = source
    let blocks = MarkdownBlock.parse(source)
    newline = blocks.first(where: { !$0.separator.isEmpty })?.separator
      ?? source.first(where: \.isNewline).map(String.init) ?? "\n"
    var inComment = false
    let candidates: [Row?] = blocks.map { block in
      guard !block.isCode else { return nil }
      let text = block.source
      if inComment || text.contains("<!--") {
        var rest = text[...]
        while let marker = rest.range(of: inComment ? "-->" : "<!--") {
          inComment.toggle()
          rest = rest[marker.upperBound...]
        }
        return nil
      }
      let indent = text.prefix { $0 == " " || $0 == "\t" }
      guard indent.count < 4, !indent.contains("\t") else { return nil }
      let content = text.dropFirst(indent.count)
      if content.prefixMatch(of: /^(?:#{1,6}(?:[ \t]|$)|>|[-+*][ \t]+|[0-9]{1,9}[.)][ \t]+)/) != nil {
        return nil
      }
      return Row(line: block)
    }
    var result: [Table] = []
    var line = 0
    while line + 1 < blocks.count {
      guard let header = candidates[line], let divider = candidates[line + 1],
        header.cells.count == divider.cells.count,
        divider.cells.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).wholeMatch(of: /^:?-+:?$/) != nil })
      else { line += 1; continue }
      let first = blocks[line]
      var rows = [header]
      var end = line + 2
      var rectangular = true
      while end < blocks.count, let row = candidates[end] {
        if row.cells.count != header.cells.count { rectangular = false }
        rows.append(row)
        end += 1
      }
      if rectangular {
        let last = blocks[end - 1]
        let range = NSRange(location: first.id, length: NSMaxRange(last.range) - first.id)
        result.append(Table(range: range, rows: rows, divider: divider, newline: first.separator))
      }
      line = end
    }
    tables = result
  }

  func newTable() -> Table {
    let header = Row(values: ["Column 1", "Column 2"], newline: newline)
    let data = Row(values: ["", ""], newline: newline)
    let divider = Row(values: ["---", "---"], newline: newline)
    return Table(range: nil, rows: [header, data], divider: divider, newline: newline)
  }

  /// Refuse a stale draft, even when two visually identical Unicode strings have different bytes.
  func applying(_ table: Table, to current: String) -> String? {
    guard current.utf8.elementsEqual(source.utf8) else { return nil }
    if let range = table.range {
      guard let target = Range(range, in: current) else { return nil }
      return current.replacingCharacters(in: target, with: table.markdown)
    }
    var prefix = ""
    if !current.isEmpty {
      let trailing = current.reversed().prefix(2).prefix(while: \.isNewline).count
      prefix = String(repeating: newline, count: 2 - trailing)
    }
    return current + prefix + table.markdown + newline
  }
}
