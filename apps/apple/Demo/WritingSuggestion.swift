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
    // These commands are complete words of at most six characters. Do not
    // split a long paragraph or run an arithmetic regex on ordinary prose.
    if let trigger = text.suffix(7).split(whereSeparator: \.isWhitespace).last,
       trigger.first == "/", text.hasSuffix(trigger), ["/date", "/today", "/"].contains(trigger.lowercased()),
       trigger != "/" || !text.dropLast().trimmingCharacters(in: .whitespaces).isEmpty {
      let date = now.formatted(Date.FormatStyle(date: .long, time: .omitted).locale(locale))
      return Self(source: text, removing: String(trigger), insertion: date)
    }

    // Reject compound expressions instead of solving only their last pair.
    let suffix = text.suffix(160)
    guard let last = suffix.last(where: { !$0.isWhitespace }), last.isNumber || last == "=",
          let match = suffix.firstMatch(of: NotePatterns.current.calculation),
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
    guard text.utf8.count >= 6, text.last?.isWhitespace == true, !text.hasPrefix("/"),
          !text.contains("://"), !text.contains("\u{60}"), !text.contains("[[") else { return false }
    let words = text.split(whereSeparator: \.isWhitespace)
    return words.count >= 2 && words.last?.last?.isLetter == true
  }

  /// Try familiar phrases first, including partially typed words. Only return
  /// text which occurs verbatim in the supplied context, never an entire note.
  static func local(_ text: String, context: [String]) -> Self? {
    guard !text.isEmpty, !text.hasPrefix("/"), !text.contains("://"), !text.contains("[["),
          !text.contains("\u{60}"), text.last?.isLetter == true || text.last?.isWhitespace == true else { return nil }
    let words = text.suffix(180).split(whereSeparator: \.isWhitespace)
    let partial = text.last?.isLetter == true ? String(words.last ?? "") : ""
    guard partial.allSatisfy(\.isLetter), partial.isEmpty || partial.count >= 3 else { return nil }
    let stem = words.dropLast(partial.isEmpty ? 0 : 1).suffix(5).map { $0.lowercased() }
    var best: (score: Int, value: String)?
    for (order, excerpt) in context.prefix(36).enumerated() {
      let parts = excerpt.suffix(1040).split(whereSeparator: \.isWhitespace)
      for i in parts.indices {
        let token = parts[i]
        guard token.first?.isLetter == true, token.count <= 42 else { continue }
        var common = 0
        while common < min(stem.count, i), stem[stem.count - common - 1] == parts[i-common-1].lowercased() {
          common += 1
        }
        let value: String
        if partial.isEmpty {
          guard common >= 2 || (common == 1 && (stem.last?.count ?? 0) >= 6) else { continue }
          let phrase = parts[i...].prefix(4).prefix {
            $0.count <= 40 && $0.allSatisfy { $0.isLetter || ",.-’'".contains($0) }
          }
          guard !phrase.isEmpty else { continue }
          let stop = phrase.firstIndex { $0.last == "." }
          let end = stop.map { phrase.index(after: $0) } ?? phrase.endIndex
          value = phrase[..<end].joined(separator: " ")
        } else {
          let word = token.prefix { $0.isLetter }
          guard word.count > partial.count, word.lowercased().hasPrefix(partial.lowercased()) else { continue }
          value = String(word.dropFirst(partial.count))
        }
        let final = value
        guard final.count <= 64, !final.contains("://") else { continue }
        let score = 100 * common - order
        if score > (best?.score ?? Int.min) { best = (score, final) }
      }
    }
    guard let best else { return nil }
    return Self(source: text, removing: "", insertion: best.value)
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
    guard !phrase.isEmpty, phrase.count <= 72, phrase.first?.isLetter == true,
          !text.lowercased().trimmingCharacters(in: .whitespaces).hasSuffix(" " + phrase.lowercased()),
          !["sure", "sorry", "here", "okay", "certainly"].contains(words.first?.lowercased() ?? "") else { return nil }
    return Self(source: text, removing: "", insertion: (text.last?.isWhitespace == true ? "" : " ") + phrase)
  }
}
