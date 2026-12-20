import Foundation

// Compare the release parser to the previous character-based implementation
// from e58cdba. Alternate order and keep validation outside the timed blocks.
@testable import AetherBenchSubject

@main struct LineTiming {
  @inline(never) private static func reference(_ document: String) -> [MarkdownBlock] {
    let body = NoteFiles.body(document)
    let text =
      body.hasPrefix("\u{feff}") && body.utf8.count == document.utf8.count
      ? String(body.dropFirst()) : body
    var offset = document.utf16.count - text.utf16.count
    var lines: [MarkdownBlock] = []
    var fence: (character: Character, count: Int)?
    for raw in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let line = String(raw)
      let suffix = raw.endIndex < text.endIndex ? String(text[raw.endIndex]) : ""
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      let leading = trimmed.prefix { $0 == trimmed.first }
      let marker = leading.count >= 3 && (trimmed.first == "\u{60}" || trimmed.first == "~")
      let fenced = fence != nil || marker
      if let current = fence {
        if marker, leading.first == current.character, leading.count >= current.count,
          trimmed.dropFirst(leading.count).trimmingCharacters(in: .whitespaces).isEmpty
        {
          fence = nil
        }
      } else if marker, let first = leading.first {
        fence = (first, leading.count)
      }
      lines.append(
        MarkdownBlock(
          id: offset, source: line, length: raw.utf16.count, isCode: fenced, separator: suffix))
      offset += raw.utf16.count + suffix.utf16.count
    }
    return lines
  }

  static func main() throws {
    let parsers: [(String, (String) -> [MarkdownBlock])] = [
      ("reference", reference), ("current", MarkdownBlock.parse),
    ]
    let endings = ["\n", "\r\n", "\r", "\u{000b}", "\u{000c}", "\u{85}", "\u{2028}", "\u{2029}"]
    let samples = [
      "", "   \t", "\u{60}\u{60}\u{60}", "~~~", "🐦‍⬛", "🧑🏽‍🏫", "تثبيت", "的だ", "\u{feff}# Title", "~",
      "   ~~~~swift",
      "A\u{301}f", "\u{a0}~~~", "---", "測定値", "> [!note]", "- [ ] 🎯 A", "\u{0000}", "\u{2003}~~~",
      "é",
    ]
    var counter = 0
    func test(_ text: String) {
      let expected = reference(text)
      counter += 1
      for (name, fn) in parsers.dropFirst() {
        let result = fn(text)
        if result.count != expected.count
          || !zip(result, expected).allSatisfy({ row, before in
            row.id == before.id && row.length == before.length && row.isCode == before.isCode
              && row.source.utf8.elementsEqual(before.source.utf8)
              && row.separator.utf8.elementsEqual(before.separator.utf8)
          })
        {
          print("Unexpected Markdown projection", name, counter, result.count, expected.count)
          exit(1)
        }
      }
    }
    for ending in endings {
      for line in samples {
        test(line)
        test(line + ending)
        test(ending + line + ending + ending)
        test(
          "---" + ending + "tags: [one]" + ending + "---" + ending + line + ending + "~~~" + ending
            + "💡")
      }
      test(samples.joined(separator: ending))
    }
    var seed: UInt64 = 28714
    func pick(_ values: [String]) -> String {
      seed = seed &* 2_862_933_555_777_941_757 &+ 3_037_000_493
      return values[Int((seed >> 23) % UInt64(values.count))]
    }
    for _ in 0..<140 {
      var text = ""
      for _ in 0..<38 { text += pick(samples) + pick(samples) + pick(endings) }
      test(text)
    }
    var measurements: [[String: Any]] = []
    let plain = (0..<4000).map {
      "The pressure reading for test \($0) and the temperature are in the table."
    }.joined(separator: "\n")
    let mixed = (0..<400).map { i in
      "# Experiment \(i) 🔧\r\n\nRead the specimen with tag #workshop, then solve [[Beam support]].\n- [ ] Measure \(i) mm\n- [x] Calibrate the dial\n~~~swift\n- [ ] Ignore this row\n~~~\n19 December 2026 at 10:00\nA note with real prose and a backtick “\u{60}” example.\n"
    }.joined(separator: "\n")
    for (kind, body) in [
      ("plain", plain), ("mixed", mixed), ("large", String(repeating: plain + "\n", count: 3)),
      ("small", String(mixed.prefix(600))),
    ] {
      let source = "# Measurement\n" + body + "\n- [x] Measure\n- [x] Save\n"
      test(source)
      for repeatNumber in 0...16 {
        for j in 0..<parsers.count {
          let (name, fn) = parsers[(repeatNumber + j) % parsers.count]
          let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
          let timer = ProcessInfo.processInfo.systemUptime
          let blocks = fn(source)
          let check = blocks.reduce(0) { acc, block in
            acc + block.id + block.length + block.source.utf8.count + block.separator.utf8.count
              + (block.isCode ? 5 : 0)
          }
          let time = ProcessInfo.processInfo.systemUptime - timer
          let cost = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu) * 1e-6
          if repeatNumber > 0 {
            measurements.append([
              "fixture": kind, "version": name, "trial": repeatNumber,
              "rows": blocks.count, "checksum": check, "cpu_ms": cost,
              "wall_ms": time * 1_000,
            ])
          }
        }
      }
    }
    let report: [String: Any] = ["verified": counter, "measurements": measurements]
    FileHandle.standardOutput.write(
      try JSONSerialization.data(withJSONObject: report, options: [.sortedKeys]))
    FileHandle.standardOutput.write(Data([10]))
  }
}
