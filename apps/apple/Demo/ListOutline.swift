import Foundation

extension WritingLine {
  var isListItem: Bool {
    switch marker {
    case .task, .bullet, .number: true
    default: false
    }
  }

  var margin: CGFloat {
    guard isListItem else { return 0 }
    return CGFloat(min(12, prefix.prefix(while: \.isWhitespace).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) })) * 9
  }
}

/// Moves the marker and its indented content as one edit. Never renumber,
/// trim or normalise line endings in somebody's Markdown.
enum ListOutline {
  struct Move {
    let text: String
    let line: String
    let delta: Int
  }

  static func adjust(_ markdown: String, at offset: Int, indent: Bool) -> Move? {
    let rows = MarkdownBlock.parse(markdown)
    guard let i = rows.firstIndex(where: { $0.id == offset }), !rows[i].isCode,
          WritingLine(rows[i].source).isListItem else { return nil }
    let source = rows[i].source
    let prefix = String(source.prefix(while: \.isWhitespace))
    guard prefix.count < 64, !indent || prefix.count < 24 else { return nil }
    var target: String?
    for previous in rows[..<i].reversed() {
      if previous.source.allSatisfy(\.isWhitespace) { continue }
      let spaces = String(previous.source.prefix(while: \.isWhitespace))
      if spaces.hasPrefix(prefix), spaces != prefix { continue }
      guard !previous.isCode, WritingLine(previous.source).isListItem, prefix.hasPrefix(spaces) else { break }
      if indent {
        guard spaces == prefix else { break }
        let marker = previous.source.dropFirst(spaces.count).prefix(while: { !$0.isWhitespace })
        target = prefix + (prefix.hasSuffix("\t") ? "\t" : String(repeating: " ", count: marker.count + 1))
        break
      } else if spaces.count < prefix.count {
        target = spaces
        break
      }
    }
    if !indent && target == nil && !prefix.isEmpty {
      target = String(prefix.dropLast(prefix.hasSuffix("  ") ? 2 : 1))
    }
    guard let target, target != prefix else { return nil }
    var end = i
    for index in rows.indices.dropFirst(i + 1) {
      let text = rows[index].source
      if text.allSatisfy(\.isWhitespace) { continue }
      guard text.hasPrefix(prefix), text.dropFirst(prefix.count).first?.isWhitespace == true else { break }
      end = index
    }
    // Do not turn part of a fenced example into editable list syntax.
    guard !rows[i...end].contains(where: \.isCode) else { return nil }
    let start = target + source.dropFirst(prefix.count)
    var replacement = ""
    for row in rows[i...end] {
      if row.source.allSatisfy(\.isWhitespace) { replacement += row.source }
      else { replacement += target + row.source.dropFirst(prefix.count) }
      replacement += row.separator
    }
    let finish = rows[end].id + rows[end].length + rows[end].separator.utf16.count
    let span = NSRange(location: offset, length: finish - offset)
    guard let range = Range(span, in: markdown) else { return nil }
    return Move(text: markdown.replacingCharacters(in: range, with: replacement), line: start,
                delta: target.utf16.count - prefix.utf16.count)
  }
}
