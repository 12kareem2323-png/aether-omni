import Foundation

/// A suffix edit bound to the exact paragraph that produced the preview.
struct WritingSuggestion: Equatable, Sendable {
  let source: String
  let removing: String
  let insertion: String

  func accepting(in text: String) -> String? {
    guard text.utf8.elementsEqual(source.utf8), text.hasSuffix(removing) else { return nil }
    return String(text.dropLast(removing.count)) + insertion
  }

  static func instant(_ text: String, now: Date = Date(), locale: Locale = .autoupdatingCurrent) -> Self? {
    if let trigger = text.split(whereSeparator: \.isWhitespace).last,
       text.hasSuffix(trigger), ["/date", "/today", "/"].contains(trigger.lowercased()),
       trigger != "/" || !text.dropLast().trimmingCharacters(in: .whitespaces).isEmpty {
      let date = now.formatted(Date.FormatStyle(date: .long, time: .omitted).locale(locale))
      return Self(source: text, removing: String(trigger), insertion: date)
    }

    // Reject compound expressions instead of solving only their last pair.
    let suffix = text.suffix(160)
    guard let match = suffix.firstMatch(of: /(?i)(?:^|\s)([+-]?\d{1,12}(?:\.\d{1,8})?)\s*(plus|minus|times|multiplied by|divided by|[+*×÷\/−-])\s*([+-]?\d{1,12}(?:\.\d{1,8})?)\s*(=?)\s*$/),
          suffix.startIndex != match.range.lowerBound || suffix.startIndex == text.startIndex
    else { return nil }
    let prefix = text[..<match.range.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()
    if prefix.last.map({ "+-*/×÷−=".contains($0) }) == true ||
       ["plus", "minus", "times", "by"].contains(prefix.split(separator: " ").last.map(String.init) ?? "") { return nil }
    let posix = Locale(identifier: "en_US_POSIX")
    guard let lhs = Decimal(string: String(match.1), locale: posix),
          let rhs = Decimal(string: String(match.3), locale: posix) else { return nil }
    let result: Decimal
    switch match.2.lowercased() {
    case "+", "plus": result = lhs + rhs
    case "-", "−", "minus": result = lhs - rhs
    case "*", "×", "times", "multiplied by": result = lhs * rhs
    default:
      guard rhs != 0 else { return nil }
      result = lhs / rhs
    }
    guard !result.isNaN else { return nil }
    var raw = result, rounded = Decimal()
    NSDecimalRound(&rounded, &raw, 8, .plain)
    let number = NSDecimalNumber(decimal: rounded).stringValue
    let space = text.last?.isWhitespace == true ? "" : " "
    let separator = rounded != result ? "≈ " : (match.4.isEmpty ? "= " : "")
    if rounded != result, !match.4.isEmpty, let equal = text.lastIndex(of: "=") {
      let gap = text[..<equal].last?.isWhitespace == true ? "" : " "
      return Self(source: text, removing: String(text[equal...]), insertion: gap + separator + number)
    }
    return Self(source: text, removing: "", insertion: space + separator + number)
  }

  static func wantsWords(_ text: String) -> Bool {
    guard text.utf8.count >= 12, text.last?.isWhitespace == true, !text.hasPrefix("/") else { return false }
    let words = text.split(whereSeparator: \.isWhitespace)
    return words.count >= 3 && words.last?.last?.isLetter == true
  }

  static func proposedWords(_ raw: String, after text: String) -> Self? {
    let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let first = cleaned.split(whereSeparator: \.isNewline).first, !first.contains("<|"),
          !first.hasPrefix("#"), !first.contains(":") else { return nil }
    var candidate = String(first).trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
    let stem = text.trimmingCharacters(in: .whitespaces)
    if candidate.lowercased().hasPrefix(stem.lowercased()) { candidate = String(candidate.dropFirst(stem.count)) }
    var words = [Substring]()
    for word in candidate.split(whereSeparator: \.isWhitespace).prefix(6) {
      words.append(word)
      if word.last.map({ ".!?。！？".contains($0) }) == true { break }
    }
    let phrase = words.joined(separator: " ")
    guard !phrase.isEmpty, phrase.count <= 72, phrase.first?.isLetter == true else { return nil }
    return Self(source: text, removing: "", insertion: (text.last?.isWhitespace == true ? "" : " ") + phrase)
  }
}
