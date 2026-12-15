import Foundation

/// Only the open page is retained. The ranges match TextKit's UTF-16 space,
/// including any BOM, front matter and mixed line endings in the source file.
/// Reuse this immutable value across caret, hover, drag and toolbar redraws.
struct PageSnapshot {
  let rows: [MarkdownBlock]
  let headings: [MarkdownBlock]
  let queries: [Int: String]
  private let nonempty: Int

  var firstEmpty: Int? { nonempty == 0 ? rows.first?.id : nil }

  init(_ document: String) {
    let rows = MarkdownBlock.parse(document)
    self.init(rows: rows, headings: rows.filter(Self.isHeading),
              queries: VaultQuery.fences(in: rows),
              nonempty: rows.reduce(0) { $0 + Self.hasContent($1.source) })
  }

  private init(rows: [MarkdownBlock], headings: [MarkdownBlock], queries: [Int: String], nonempty: Int) {
    self.rows = rows
    self.headings = headings
    self.queries = queries
    self.nonempty = nonempty
  }

  private static func isHeading(_ block: MarkdownBlock) -> Bool {
    !block.isCode && block.source.first == "#" && block.source.firstMatch(of: /^#{1,6}\s+\S/) != nil
  }

  private static func hasContent(_ line: String) -> Int {
    line.unicodeScalars.contains(where: { !CharacterSet.whitespaces.contains($0) }) ? 1 : 0
  }

  func row(at offset: Int) -> MarkdownBlock? {
    index(at: offset).map { rows[$0] }
  }

  private func index(at offset: Int) -> Int? {
    var lower = 0, upper = rows.count
    while lower < upper {
      let mid = (lower + upper) / 2
      if rows[mid].id < offset { lower = mid + 1 } else { upper = mid }
    }
    return lower < rows.count && rows[lower].id == offset ? lower : nil
  }

  /// Incremental changes are restricted to one complete, ordinary paragraph.
  /// Fall back on a fresh parse for a possible fence, front matter or newline
  /// change. In particular, deleting the middle of CR + text + LF joins lines.
  func replacing(at offset: Int, original: String, with line: String) -> Self? {
    guard let index = index(at: offset), !rows[index].isCode,
          rows[index].source.utf8.elementsEqual(original.utf8),
          !line.contains(where: \.isNewline) else { return nil }
    if index == 0 || (line.isEmpty && rows[index - 1].separator == "\r" && rows[index].separator == "\n") {
      return nil
    }
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard !trimmed.hasPrefix("\u{60}\u{60}\u{60}"), !trimmed.hasPrefix("~~~"),
          trimmed != "---", trimmed != "..." else { return nil }
    let old = rows[index]
    let new = MarkdownBlock(id: offset, source: line, length: line.utf16.count,
                            isCode: false, separator: old.separator)
    let shift = new.length - old.length
    var updated = rows
    updated[index] = new
    var outline = headings
    var fences = queries
    if shift != 0 {
      for i in (index + 1)..<updated.count { updated[i] = rows[i].moved(by: shift) }
      for i in outline.indices where outline[i].id > offset { outline[i] = outline[i].moved(by: shift) }
      if !queries.isEmpty {
        fences = Dictionary(uniqueKeysWithValues: queries.map { ($0.key > offset ? $0.key + shift : $0.key, $0.value) })
      }
    }
    if Self.isHeading(old) { outline.removeAll { $0.id == offset } }
    if Self.isHeading(new) {
      outline.insert(new, at: outline.firstIndex(where: { $0.id > offset }) ?? outline.endIndex)
    }
    return Self(rows: updated, headings: outline, queries: fences,
                nonempty: nonempty - Self.hasContent(original) + Self.hasContent(line))
  }
}

extension MarkdownBlock {
  fileprivate func moved(by shift: Int) -> Self {
    .init(id: id + shift, source: source, length: length, isCode: isCode, separator: separator)
  }
}
