import Foundation

/// The native field edits the content. The exact Markdown marker stays in the file.
struct WritingLine: Equatable {
  enum Marker: Equatable {
    case text, heading(Int), bullet, number(String), task(Bool), quote
  }
  let prefix: String
  let marker: Marker

  static func canHaveMarker(_ raw: String) -> Bool {
    // Ordinary writing has no leading marker. Keep Unicode decimal digits
    // eligible for numbered lists, including when there is indentation.
    guard let first = raw.utf8.first(where: { $0 != 32 && $0 != 9 }) else { return false }
    return first >= 128 || (48...57).contains(first) || first == 35 || first == 62 ||
      first == 45 || first == 42 || first == 43
  }

  init(_ raw: String, code: Bool = false) {
    guard !code, Self.canHaveMarker(raw) else {
      (prefix, marker) = ("", .text)
      return
    }
    if !code, let match = raw.firstMatch(of: NotePatterns.current.titleMarker) {
      (prefix, marker) = (String(match.output.0), .heading(match.output.2.count))
    } else if !code, let match = raw.firstMatch(of: NotePatterns.current.checkMarker) {
      (prefix, marker) = (String(match.output.0), .task(match.output.1 != " "))
    } else if !code, let match = raw.firstMatch(of: NotePatterns.current.bulletMarker) {
      (prefix, marker) = (String(match.output.0), .bullet)
    } else if !code, let match = raw.firstMatch(of: NotePatterns.current.numberMarker) {
      (prefix, marker) = (String(match.output.0), .number(String(match.output.1)))
    } else if !code, let match = raw.firstMatch(of: NotePatterns.current.quoteMarker) {
      (prefix, marker) = (String(match.output), .quote)
    } else {
      (prefix, marker) = ("", .text)
    }
  }

  var isTask: Bool {
    if case .task = marker { return true }
    return false
  }

  func content(of source: String) -> String { String(source.dropFirst(prefix.count)) }
  func sourceRange(_ visible: NSRange) -> NSRange {
    NSRange(location: prefix.utf16.count + visible.location, length: visible.length)
  }
  func visibleRange(_ raw: NSRange, contentLength: Int) -> NSRange {
    let lo = min(contentLength, max(0, raw.location - prefix.utf16.count))
    let hi = min(contentLength, max(lo, NSMaxRange(raw) - prefix.utf16.count))
    return NSRange(location: lo, length: hi - lo)
  }
  // Merge a hard boundary with Backspace/Delete while keeping the source markers
  // and line endings intact. Atomic blocks must be removed explicitly.
  static func join(_ rows: [MarkdownBlock], at index: Int, forward: Bool, in text: String)
    -> (text: String, start: Int, offset: Int, cut: NSRange)? {
    guard rows.indices.contains(index) else { return nil }
    var lhs = forward ? index : index - 1, rhs = forward ? index + 1 : index
    guard rows.indices.contains(lhs), rows.indices.contains(rhs) else { return nil }
    if !rows[index].source.isEmpty {
      if forward, rows[rhs].source.isEmpty, rows.indices.contains(rhs + 1) { rhs += 1 }
      if !forward, rows[lhs].source.isEmpty, lhs > 0 { lhs -= 1 }
    }
    let left = rows[lhs], right = rows[rhs]
    func simple(_ row: MarkdownBlock) -> Bool {
      !row.isCode && !row.source.hasPrefix("![") && !row.source.hasPrefix("|") &&
        !row.source.hasPrefix("<") && row.source != "***" && row.source != "---" && row.generatedReference == nil
    }
    guard simple(left), simple(right) else { return nil }
    let start = NSMaxRange(left.range), end = right.id
    guard end >= start, end <= text.utf16.count else { return nil }
    let prefix = left.source.isEmpty ? "" : WritingLine(right.source).prefix
    let range = NSRange(location: start, length: end - start + prefix.utf16.count)
    let joined = (text as NSString).replacingCharacters(in: range, with: "")
    return (joined, left.id, left.length, range)
  }

  func toggled(_ source: String) -> String? {
    guard case .task(let done) = marker, let range = prefix.range(of: #"\[[ xX]\]"#, options: .regularExpression) else { return nil }
    return prefix.replacingCharacters(in: range, with: done ? "[ ]" : "[x]") + content(of: source)
  }
}
