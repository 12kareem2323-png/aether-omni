import Foundation

/// The native field edits the content. The exact Markdown marker stays in the file.
struct WritingLine: Equatable {
  enum Marker: Equatable {
    case text, heading(Int), bullet, number(String), task(Bool), quote
  }
  let prefix: String
  let marker: Marker

  init(_ raw: String, code: Bool = false) {
    if !code, let match = raw.firstMatch(of: /^([ \t]{0,3})(#{1,6})[ ]/) {
      (prefix, marker) = (String(match.output.0), .heading(match.output.2.count))
    } else if !code, let match = raw.firstMatch(of: /^[ \t]*[-*+][ \t]+\[([ xX])\][ \t]+/) {
      (prefix, marker) = (String(match.output.0), .task(match.output.1 != " "))
    } else if !code, let match = raw.firstMatch(of: /^[ \t]*([-*+])([ \t]+)/) {
      (prefix, marker) = (String(match.output.0), .bullet)
    } else if !code, let match = raw.firstMatch(of: /^[ \t]*(\d{1,9}[.)])[ \t]+/) {
      (prefix, marker) = (String(match.output.0), .number(String(match.output.1)))
    } else if !code, let match = raw.firstMatch(of: /^[ \t]{0,3}>[ \t]?/) {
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
  func toggled(_ source: String) -> String? {
    guard case .task(let done) = marker, let range = prefix.range(of: #"\[[ xX]\]"#, options: .regularExpression) else { return nil }
    return prefix.replacingCharacters(in: range, with: done ? "[ ]" : "[x]") + content(of: source)
  }
}
