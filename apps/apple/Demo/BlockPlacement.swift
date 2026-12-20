import Foundation

/// Resolve an insertion against the document that was shown when the user
/// clicked. A delayed sheet must never replace a different line after a reload.
struct BlockDestination: Equatable {
  let offset: Int?
  let replacing: String?
  let imageLine: String?

  init(at offset: Int?, replacing slash: String? = nil) {
    self.offset = offset
    replacing = slash
    imageLine = nil
  }

  // A standalone image is rendered as its own editor row. CommonMark can
  // group the next line of prose into the very same source paragraph.
  init(belowImageAt offset: Int, original line: String) {
    self.offset = offset
    replacing = nil
    imageLine = line
  }
}

struct BlockPlacement {
  enum Focus: Equatable { case line(Int), after, none }
  let source: String
  let range: NSRange
  let replacement: String
  let caret: Int?
  let firstLine: Int
  let draft: String
  let isCode: Bool

  init?(in document: String, at anchor: BlockDestination, insert value: String, focus: Focus) {
    let original = document as NSString
    let rows = MarkdownBlock.parse(document)
    let row = rows.first { $0.id == anchor.offset }
    let ending = document.first(where: \.isNewline).map(String.init) ?? "\n"
    // Never normalise the rest of a mixed-line-ending document.
    let lines = value.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    let content = lines.joined(separator: ending)
    let prefix: String
    if let slash = anchor.replacing {
      guard let row, !row.isCode, slash.hasPrefix("/"), row.source.utf8.elementsEqual(slash.utf8) else { return nil }
      range = row.range
      prefix = ""
    } else if let image = anchor.imageLine {
      guard let row, !row.isCode, row.source.utf8.elementsEqual(image.utf8),
            image.hasPrefix("!["), image.hasSuffix(")") else { return nil }
      range = NSRange(location: NSMaxRange(row.range), length: 0)
      prefix = ending + ending
    } else if let row {
      // Place the new block outside a table, a group of tasks or a fence,
      // including an empty code line inside that fence.
      let group = PageArrangement(source: document).summaries().first {
        Int($0.firstLineOffset) <= row.id && row.id <= Int($0.lastLineOffset)
      }
      if row.source.isEmpty && !row.isCode && group == nil {
        prefix = ""
        range = row.range
      } else {
        let last = group.flatMap { summary in rows.first { $0.id == Int(summary.lastLineOffset) } } ?? row
        range = NSRange(location: NSMaxRange(last.range), length: 0)
        prefix = ending
      }
    } else {
      guard anchor.offset == nil else { return nil }
      range = NSRange(location: original.length, length: 0)
      prefix = document.isEmpty || document.last?.isNewline == true ? "" : ending
    }
    firstLine = range.location + prefix.utf16.count
    let tail = original.substring(from: NSMaxRange(range))
    let hasEmptyLine = tail.first?.isNewline == true && tail.dropFirst().first?.isNewline != false
    let separator = focus == .after && !hasEmptyLine ? ending : ""
    replacement = prefix + content + separator
    source = original.replacingCharacters(in: range, with: replacement)
    switch focus {
    case .after:
      let nextLine = hasEmptyLine ? String(tail.prefix(1)) : ending
      caret = firstLine + content.utf16.count + nextLine.utf16.count
      draft = ""
    case .line(let index):
      guard lines.indices.contains(index) else { return nil }
      caret = firstLine + lines.prefix(index).reduce(0) { $0 + $1.utf16.count + ending.utf16.count }
      draft = lines[index]
    case .none:
      caret = nil
      draft = ""
    }
    if let caret {
      guard let target = MarkdownBlock.parse(source).first(where: { $0.id == caret }),
            target.source.utf8.elementsEqual(draft.utf8) else { return nil }
      isCode = target.isCode
    } else {
      isCode = false
    }
  }
}
