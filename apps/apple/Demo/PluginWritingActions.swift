import Foundation

enum PluginWritingAction: String, CaseIterable, Sendable {
  case emoji = "Expand emoji shortcodes"
  case typography = "Smart punctuation"
  case headings = "Number headings"
  case spacing = "Tidy extra spaces"

  func transform(note: String, emoji: [String: String] = [:]) -> String {
    let body = NoteFiles.body(note)
    if body.utf8.count == note.utf8.count,
       note.prefix(while: { !$0.isNewline }).trimmingCharacters(in: .whitespaces.union(.init(charactersIn: "\u{feff}"))) == "---" {
      // An unclosed YAML block is ambiguous. Let the user finish it first.
      return note
    }
    return String(decoding: note.utf8.dropLast(body.utf8.count), as: UTF8.self) + transform(body: body, emoji: emoji)
  }

  // Changed lines alone are rewritten. Keep blank separators, line endings and indentation verbatim.
  func transform(body: String, emoji: [String: String] = [:]) -> String {
    var counts: [Int] = []
    var fence: (Character, Int)?
    var inComment = false
    var inEquation = false
    var output = ""
    var start = body.startIndex
    while start < body.endIndex {
      let end = body[start...].firstIndex(where: \.isNewline) ?? body.endIndex
      let line = String(body[start..<end])
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      var preserve = fence != nil || inComment || line.hasPrefix("    ") || line.hasPrefix("\t")
      if fence == nil && !inComment && trimmed.hasPrefix("$$") {
        if trimmed == "$$" || !trimmed.hasSuffix("$$") { inEquation.toggle() }
        preserve = true
      }
      if inEquation { preserve = true }
      if !inEquation, let c = trimmed.first, c == "`" || c == "~" {
        let length = trimmed.prefix(while: { $0 == c }).count
        if length >= 3 {
          preserve = true
          if let open = fence {
            if open.0 == c && length >= open.1 && trimmed.dropFirst(length).trimmingCharacters(in: .whitespaces).isEmpty { fence = nil }
          } else if !inComment { fence = (c, length) }
        }
      }
      if !inEquation, fence == nil, line.contains("<!--") || inComment {
        preserve = true
        var remainder = line[...]
        while let next = remainder.range(of: inComment ? "-->" : "<!--") {
          inComment.toggle()
          remainder = remainder[next.upperBound...]
        }
      }
      // Protect inline code, links, embedded media, formulas, tables and Markdown control lines.
      let structural = line.contains("`") || line.contains("<") || line.contains("]")
        || line.contains("$") || line.contains("|") || line.contains("://")
        || trimmed.hasPrefix("---") || trimmed.hasPrefix("+++")
      if preserve || structural { output += line }
      else {
        switch self {
        case .emoji:
          output += line.replacing(/:([a-z0-9_+\-]+):/) { match in
            let first = match.range.lowerBound
            if first > line.startIndex {
              let before = line[line.index(before: first)]
              if before == "\\" || before.isLetter || before.isNumber { return String(match.output.0) }
            }
            if match.range.upperBound < line.endIndex {
              let after = line[match.range.upperBound]
              if after.isLetter || after.isNumber { return String(match.output.0) }
            }
            return emoji[String(match.output.1)] ?? String(match.output.0)
          }
        case .spacing:
          // Only spaces between words. Leave indentation, list marker widths,
          // hard line breaks, inline code and block structure as typed.
          if trimmed.first?.isLetter == true || trimmed.first?.isNumber == true {
            output += line.replacing(/(\S) {2,}(?=\S)/) { String($0.output.1) + " " }
          } else { output += line }
        case .typography:
          let punctuation = line.replacingOccurrences(of: "...", with: "…")
            .replacingOccurrences(of: "---", with: "—")
            .replacingOccurrences(of: "--", with: "–")
          var previous: Character?
          for c in punctuation {
            if c == "\"" || c == "'" {
              let opens = previous == nil || previous!.isWhitespace || "([“‘".contains(previous!)
              output += c == "\"" ? (opens ? "“" : "”") : (opens ? "‘" : "’")
            } else { output.append(c) }
            previous = output.last
          }
        case .headings:
          guard let m = line.firstMatch(of: /^( {0,3})(#{1,6})([ \t]+)(\S.*)$/) else {
            output += line
            break
          }
          let level = m.output.2.count
          if level > counts.count {
            // Reserve any omitted intermediate level so later shallower headings stay unique.
            counts.append(contentsOf: repeatElement(1, count: level - counts.count))
          } else {
            counts.removeLast(counts.count - level)
            counts[level - 1] += 1
          }
          let number = counts.map(String.init).joined(separator: ".")
          // A trailing period identifies a numbered prefix; preserve titles such as “2026 report”.
          let old = m.output.4
          let title = old.firstMatch(of: /^(?:[0-9]+\.)+[ \t]+(.+)$/)?.output.1 ?? old
          output += m.output.1 + m.output.2 + m.output.3 + number + ". " + title
        }
      }
      if end < body.endIndex { output.append(body[end]); start = body.index(after: end) } else { start = end }
    }
    return output
  }
}
