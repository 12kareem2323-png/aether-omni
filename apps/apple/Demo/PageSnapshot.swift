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
    !block.isCode && block.source.first == "#" && block.source.firstMatch(of: NotePatterns.current.outline) != nil
  }

  private static func hasContent(_ line: String) -> Int {
    line.unicodeScalars.contains(where: { !CharacterSet.whitespaces.contains($0) }) ? 1 : 0
  }

  func row(at offset: Int) -> MarkdownBlock? {
    index(at: offset).map { rows[$0] }
  }

  /// The gutter can reuse visual positions between edits, never an old
  /// action target. Ignore anchors SwiftUI retained from a previous layout.
  func framesBeforeEdit(_ frames: [Int: CGRect], priorOffsets: [Int]) -> [Int: CGRect] {
    guard priorOffsets.count == rows.count else { return [:] }
    var result: [Int: CGRect] = [:]
    for (offset, frame) in frames {
      if let i = index(at: offset) { result[priorOffsets[i]] = frame }
    }
    return result
  }

  /// Navigation and edits use UTF-16 offsets, but SwiftUI keeps rows alive by
  /// position. Typing near the top must not destroy every following view.
  func index(at offset: Int) -> Int? {
    var lower = 0, upper = rows.count
    while lower < upper {
      let mid = (lower + upper) / 2
      if rows[mid].id < offset { lower = mid + 1 } else { upper = mid }
    }
    return lower < rows.count && rows[lower].id == offset ? lower : nil
  }

  /// A delimiter can change the interpretation of every line below it.
  /// A normal title, checklist or paragraph edit only shifts offsets.
  private static func simple(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: NoteFiles.yamlPadding)
    return !trimmed.hasPrefix("\u{60}\u{60}\u{60}") && !trimmed.hasPrefix("~~~")
      && trimmed != "---" && trimmed != "..."
  }

  func replacing(at offset: Int, original: String, with line: String) -> Self? {
    guard let index = index(at: offset), !rows[index].isCode,
          rows[index].source.utf8.elementsEqual(original.utf8),
          Self.simple(original) else { return nil }
    // A BOM at the start disappears from the displayed body. An adjacent
    // CR and LF can become one newline across either edit boundary.
    let old = rows[index]
    if index == 0 && line.hasPrefix("\u{feff}") { return nil }
    // In a YAML-only file the empty row may begin at the end of the
    // closing delimiter itself. Appending there can turn metadata into body.
    if index == 0 && offset > 1 &&
        (original.isEmpty || line.utf8.first == 10 || (line.isEmpty && old.separator == "\n")) { return nil }
    if index > 0 && rows[index - 1].separator == "\r" &&
      (line.utf8.first == 10 || (line.isEmpty && old.separator == "\n")) {
      return nil
    }
    if line.contains(where: \.isNewline) {
      guard !(line.utf8.last == 13 && old.separator == "\n") else { return nil }
      return splitting(index: index, with: line)
    }
    guard Self.simple(line) else { return nil }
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

  /// Return and small plain-text pastes preserve the page outside the edited
  /// paragraph. Never interpret the inserted fragment as a whole document.
  private func splitting(index: Int, with text: String) -> Self? {
    let old = rows[index]
    let parts = text.split(maxSplits: 16, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    guard parts.count <= 16 else { return nil }
    var added = [MarkdownBlock]()
    var offset = old.id
    var count = nonempty - Self.hasContent(old.source)
    for part in parts {
      let value = String(part)
      guard Self.simple(value) else { return nil }
      let ending = part.endIndex == text.endIndex ? old.separator : String(text[part.endIndex])
      let length = part.utf16.count
      added.append(MarkdownBlock(id: offset, source: value, length: length, isCode: false, separator: ending))
      offset += length + ending.utf16.count
      count += Self.hasContent(value)
    }
    let shift = text.utf16.count - old.length
    var updated = [MarkdownBlock]()
    updated.reserveCapacity(rows.count - 1 + added.count)
    updated.append(contentsOf: rows[..<index])
    updated.append(contentsOf: added)
    for row in rows[(index + 1)...] { updated.append(row.moved(by: shift)) }
    var outline = headings.prefix { $0.id < old.id }.map { $0 }
    outline.append(contentsOf: added.filter(Self.isHeading))
    for title in headings where title.id > old.id { outline.append(title.moved(by: shift)) }
    let fences = Dictionary(uniqueKeysWithValues: queries.map { ($0.key > old.id ? $0.key + shift : $0.key, $0.value) })
    return Self(rows: updated, headings: outline, queries: fences, nonempty: count)
  }
}

extension MarkdownBlock {
  fileprivate func moved(by shift: Int) -> Self {
    .init(id: id + shift, source: source, length: length, isCode: isCode, separator: separator)
  }
}
