import Foundation

@main struct PagePresentationCheck {
  @MainActor static func main() async throws {
    let cache = PagePresentationCache()
    let lines = ["👨‍👩‍👧‍👧 Family", "- [ ] Calculate **momentum**", "### Work", "1. A *list*",
                 "> [[Mechanics#Work|Work done]]", "- [x] Finish [[Revision]]", "!\u{60}literal\u{60}",
                 "  ## Heading", "**e\u{301}**", "**é**", "[Example](https://example.org)", "∆v = a × t",
                 "![Caption](images/diagram.png)", "**" + String(repeating: "λ", count: 5100) + "**"]
    for line in lines + (0..<500).map({ "- [ ] **Question \($0)**" }) + lines {
      precondition(cache.marker(for: line) == WritingLine(line))
      precondition(cache.marker(for: line, code: true) == WritingLine(line, code: true))
      let reference = try AttributedString(markdown: WikiLink.preview(line),
        options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
      let rendered = cache.inline(line) ?? AttributedString(line)
      precondition(rendered == reference)
      precondition(String(rendered.characters).utf8.elementsEqual(String(reference.characters).utf8))
    }
    let fixture = """
      ---
      tags: [lab, Motor]
      topics:
        - flux
      ---
      # Motion #physics
      - [x] Complete [[Experiment#Force|Reading]]
      - [ ] Measure #earth/field strength
      \u{60}#skip\u{60} [[Lab]]
      \u{60}\u{60}\u{60}
      #ignore
      \u{60}\u{60}\u{60}
      """
    await withTaskGroup(of: Bool.self) { group in
      for _ in 0..<40 {
        group.addTask {
          for _ in 0..<25 {
            let blocks = MarkdownBlock.parse(fixture)
            let progress = ChecklistProgress(in: blocks)
            guard progress.done == 1, progress.total == 2,
                  MarkdownBlock.references(in: blocks).map(\.target) == ["Experiment", "Lab"],
                  NoteFiles.topics(in: fixture, blocks: blocks) == ["lab", "motor", "flux", "physics", "earth/field"]
            else { return false }
          }
          return true
        }
      }
      for await valid in group { precondition(valid) }
    }
    print("PASS styles, links, byte spelling, code, eviction and 1,000 concurrent parser comparisons.")
  }
}
