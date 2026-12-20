import Foundation

/// Differential test against the original grammar. Compare offsets and exact
/// UTF-8 excerpts, not Swift's canonically equivalent string equality.
@main struct MarkdownProjectionCheck {
  private static func reference(_ block: MarkdownBlock) -> String? {
    guard !block.isCode, (16...4000).contains(block.length) else { return nil }
    let text = block.source.trimmingCharacters(in: .whitespaces)
    guard let first = text.first, !"#>|<!".contains(first), !text.contains("]("), !text.contains("[["),
          !text.contains("\u{60}"), !text.contains("://"),
          text.split(whereSeparator: \.isWhitespace).count >= 4,
          text.firstMatch(of: NotePatterns.current.taskPrefix) == nil,
          text.firstMatch(of: NotePatterns.current.dayFirst) == nil,
          text.firstMatch(of: NotePatterns.current.monthFirst) == nil else { return nil }
    return String(text.prefix(560))
  }

  static func main() {
    let phrases = [
      "A beam at equilibrium has zero net force.",
      "Café\u{00a0}sample\u{202f}from my lab 🧪",
      "ثبات  النظام  تحت  تأثير  القوة",
      "१२ मई २०२५ at 09:45", "19 December 2026 at 10:00", "December 19, 2026 at 10:00",
      "December 19 2026 at 10:00", "One\ttwo\tthree\tfour",
      "2. [x] Check equilibrium today", "٣) [ ] Check this tomorrow",
      "- [ ] Prepare the rig", "* [X] This is done.", "+ [ ] Go to the lab",
      "The equation \u{60}s = ut\u{60} is incomplete", "A term [[stored elsewhere]] in a page",
      "![](image.png)", "# A heading about energy", "> Recall from last week",
      "This is a [normal link](https://example.org) in text.",
      "An ordinary citation, with commas", "Read more at https://example.org",
      "A word and three", "No", " \t   ", "A sample named Jose\u{0301} has four words",
      "Words with Unicode labels 👩🏽‍🔬 and accents " + String(repeating: "é", count: 750)
    ]
    let fence = "\u{60}\u{60}\u{60}"
    let extras = ["\t" + fence + "swift", phrases[0], "~~~", fence + "unfinished", "   " + fence,
                  "~~~~", phrases[1], "~~~", "\u{2003}~~~~\t", "~~~ literal", "~~~"]
    let separators = ["\n", "\r\n", "\r", "\u{0b}", "\u{0c}", "\u{85}", "\u{2028}", "\u{2029}"]
    for sep in separators {
      let content = phrases + extras + phrases.reversed()
      let source = "\u{feff}" + content.joined(separator: sep)
      let parsed = MarkdownBlock.parse(source)
      precondition(parsed.count == content.count)
      var offset = 1
      var inFence: (Character, Int)?
      for (i, row) in parsed.enumerated() {
        let line = content[i], trimmed = line.trimmingCharacters(in: .whitespaces)
        let prefix = trimmed.prefix { $0 == trimmed.first }
        let marker = prefix.count >= 3 && (trimmed.first == "\u{60}" || trimmed.first == "~")
        precondition(row.id == offset && row.source.utf8.elementsEqual(line.utf8))
        precondition(row.length == line.utf16.count && row.isCode == (inFence != nil || marker))
        let ending = i == content.count - 1 ? "" : sep
        precondition(row.separator.utf8.elementsEqual(ending.utf8))
        offset += line.utf16.count + ending.utf16.count
        if let (ch, n) = inFence {
          if marker, prefix.first == ch, prefix.count >= n,
             trimmed.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces).isEmpty { inFence = nil }
        } else if marker, let ch = prefix.first { inFence = (ch, prefix.count) }
        precondition(row.ideaText.map { Data($0.utf8) } == reference(row).map { Data($0.utf8) })
      }
      let originals = parsed.filter { reference($0) != nil }
      for limit in [0, 1, 2, 3, 6, 12, 100] {
        let expected = limit < 2 || originals.count <= limit
          ? Array(originals.prefix(limit)) : (0..<limit).map { originals[$0 * (originals.count - 1) / (limit - 1)] }
        precondition(MarkdownBlock.ideaBlocks(in: parsed, limit: limit).map(\.id) == expected.map(\.id))
      }
    }
    print("PASS exact Markdown spans, code fences, Unicode, dates, tasks and seven evidence windows.")
  }
}
