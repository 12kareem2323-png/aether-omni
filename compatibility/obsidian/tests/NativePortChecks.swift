import Foundation

@main
struct NativePortChecks {
  static func main() throws {
    let requested = Set(CommandLine.arguments.dropFirst())
    let checks: [(String, () throws -> Void)] = [
      ("obsidian-spaced-repetition", {
        let input = """
          <!-- \nHidden::answer\n-->
          ```swift
          Not a card::function()
          ```
          Force::mass × acceleration <!--SR:!2025-01-01,2,250-->
          Front:::Back
          `Code::only`
          Escaped\\::value
          """
        let deck = PluginNoteInsights(body: input)
        precondition(deck.cards == [.init(question: "Force", answer: "mass × acceleration"),
          .init(question: "Front", answer: "Back"), .init(question: "Back", answer: "Front")])
      }),
      ("obsidian-reading-time", {
        let empty = PluginNoteInsights(body: " \n\t")
        precondition(empty.words == 0 && empty.readingMinutes == 0)
        let body = Array(repeating: "word", count: 200).joined(separator: " ") + " 中文。"
        let summary = PluginNoteInsights(body: body)
        precondition(summary.words == 202 && summary.readingMinutes == 2)
      }),
      ("obsidian-excel-to-markdown-table", {
        let input = "^lPart\t^rLoad\r\n\"A|B\"\t\"two\r\nlines\"\r\nEmpty\t\r\n"
        let converted = try PluginSpreadsheet.markdown(input)
        precondition(converted == "| Part | Load |\n| :--- | ---: |\n| A\\|B | two<br/>lines |\n| Empty |  |")
        do { _ = try PluginSpreadsheet.markdown("one column"); preconditionFailure() }
        catch PluginSpreadsheet.ConversionError.unsupported {}
      }),
      ("obsidian-tasks-plugin", {
        let task = PluginNoteInsights(body: "- [x] Checked\r\n  * [ ] Open\n1. [X] Numbered\n- [/] Else\n~~~\n- [ ] sample\n~~~")
        precondition(task.totalTasks == 3 && task.checkedTasks == 2)
      }),
      ("obsidian-plugin-toc", {
        let page = PluginNoteInsights(body: "## Notes\n### Dual Force ###\n~~~\n# Code\n~~~")
        precondition(page.headingCount == 2 && page.tableOfContents == "- [Notes](#Notes)\n  - [Dual Force](#Dual%20Force)")
      }),
      ("emoji-shortcodes", {
        let alias = ["smile":"😄"]
        let input = ":smile: :unknown: \\:smile:\r\n~~~txt\r\n:smile:\r\n~~~\r\n"
        precondition(PluginWritingAction.emoji.transform(body: input, emoji: alias) == "😄 :unknown: \\:smile:\r\n~~~txt\r\n:smile:\r\n~~~\r\n")
      }),
      ("number-headings-obsidian", {
        let source = "# Start\n### Detail\n### Second\n## Next\n# Last\n"
        let changed = PluginWritingAction.headings.transform(body: source)
        precondition(changed == "# 1. Start\n### 1.1.1. Detail\n### 1.1.2. Second\n## 1.2. Next\n# 2. Last\n")
        precondition(PluginWritingAction.headings.transform(body: changed) == changed)
      }),
      ("obsidian-smart-typography", {
        let input = "\"One\" -- two...\r\n~~~\r\n\"Code\" -- three...\r\n~~~"
        precondition(PluginWritingAction.typography.transform(body: input) == "“One” – two…\r\n~~~\r\n\"Code\" -- three...\r\n~~~")
      }),
    ]
    for (id, check) in checks where requested.isEmpty || requested.contains(id) { try check(); print("PASS", id) }
  }
}
