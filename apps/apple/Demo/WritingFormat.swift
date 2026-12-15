import Foundation

/// Keep offsets in source UTF-16 units. MarkdownPage translates them back
/// to the editable text after the new block prefix has been concealed.
struct FormatEdit: Equatable {
  let source: String
  let selection: NSRange
}

extension ParagraphStyle {
  init?(marker: WritingLine.Marker) {
    switch marker {
    case .heading(1): self = .title
    case .heading(2): self = .subtitle
    case .heading(3): self = .heading
    case .heading: return nil
    case .text: self = .body
    case .bullet: self = .bullet
    case .number: self = .numbered
    case .task: self = .task
    case .quote: self = .quote
    }
  }

  func applying(to source: String, selection: NSRange) -> FormatEdit? {
    let line = WritingLine(source)
    guard let range = Range(selection, in: source), selection.location >= line.prefix.utf16.count else { return nil }
    // Preserve the number, punctuation and checkbox state of an already
    // formatted paragraph, even if its spelling differs from our defaults.
    guard Self(marker: line.marker) != self else { return FormatEdit(source: source, selection: selection) }
    let raw = line.content(of: source)
    let indent = source.prefix { $0 == " " || $0 == "\t" }
    let inherited = line.prefix.isEmpty ? "" : String(indent)
    let leading = self == .body || self == .bullet || self == .numbered || self == .task
      ? inherited : String(inherited.prefix(3))
    let next = leading + prefix + raw
    let delta = leading.utf16.count + prefix.utf16.count - line.prefix.utf16.count
    return FormatEdit(source: next, selection: NSRange(location: selection.location + delta,
      length: source[range].utf16.count))
  }
}

/// A single validated UTF-16 range for the selected text, or the content of
/// the active paragraph when the inspector is used with an insertion point.
struct FormattingSpan {
  let value: NSString
  let start: Int
  let range: NSRange

  init?(_ source: String, selection: NSRange) {
    let leading = WritingLine(source).prefix.utf16.count
    let string = source as NSString
    guard selection.location >= leading, selection.location <= string.length,
          selection.length >= 0, selection.length <= string.length - selection.location,
          Range(selection, in: source) != nil else { return nil }
    let requested = selection.length == 0
      ? NSRange(location: leading, length: string.length - leading)
      : selection
    let visible = CharacterSet.whitespacesAndNewlines.inverted
    let first = string.rangeOfCharacter(from: visible, options: [], range: requested)
    guard first.location != NSNotFound else { return nil }
    let last = string.rangeOfCharacter(from: visible, options: .backwards, range: requested)
    let trimmed = NSRange(location: first.location, length: NSMaxRange(last) - first.location)
    guard Range(trimmed, in: source) != nil else { return nil }
    value = string
    start = leading
    range = trimmed
  }

  func enclosing(_ style: InlineStyle) -> NSRange? {
    let marker = style.marker as NSString
    let size = marker.length
    let symbol = marker.character(at: 0)
    func count(_ at: Int, direction: Int) -> Int {
      var offset = at, number = 0
      while number < 4, offset >= start, offset < value.length, value.character(at: offset) == symbol {
        number += 1
        offset += direction
      }
      return number
    }
    func wraps(_ span: NSRange) -> Bool {
      guard span.location >= start, span.length > 2 * size, NSMaxRange(span) <= value.length else { return false }
      let left = count(span.location, direction: 1), right = count(NSMaxRange(span) - 1, direction: -1)
      guard left >= size, right >= size else { return false }
      let outside = count(span.location - 1, direction: -1)
      let before = left + outside
      let after = right + count(NSMaxRange(span), direction: 1)
      // One star denotes italic, two bold and three both. In the latter
      // case the user can remove either style without removing the other.
      guard before == after, before <= 3 else { return false }
      if style == .italic && before == 2 { return false }
      if (style == .code || style == .strike) && before != size { return false }
      var slash = span.location - outside - 1
      while slash >= start && value.character(at: slash) == 92 { slash -= 1 }
      return (span.location - outside - slash - 1).isMultiple(of: 2)
    }
    if wraps(range) { return range }
    let around = NSRange(location: range.location - size, length: range.length + size * 2)
    return wraps(around) ? around : nil
  }

  var active: Set<InlineStyle> {
    Set(InlineStyle.allCases.filter { enclosing($0) != nil })
  }
}

extension InlineStyle {
  /// Remove only a matching pair. In particular a second click on Bold
  /// selects the same words again, with no additional asterisks.
  func toggling(in source: String, selection: NSRange) -> FormatEdit? {
    guard let span = FormattingSpan(source, selection: selection) else { return nil }
    let original = span.value
    let size = marker.utf16.count
    if let enclosing = span.enclosing(self) {
      let inner = NSRange(location: enclosing.location + size, length: enclosing.length - size * 2)
      guard Range(inner, in: source) != nil else { return nil }
      let text = original.substring(with: inner)
      return FormatEdit(source: original.replacingCharacters(in: enclosing, with: text),
                        selection: NSRange(location: enclosing.location, length: inner.length))
    }
    let range = span.range
    let updated = marker + original.substring(with: range) + marker
    return FormatEdit(source: original.replacingCharacters(in: range, with: updated),
                      selection: NSRange(location: range.location + size, length: range.length))
  }
}
