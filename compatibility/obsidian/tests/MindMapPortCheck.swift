import Foundation

@main struct MindMapPortCheck {
  static func main() {
    let markdown = """
      ---
      title: Materials
      detail: |
        # Hidden property
      ---
      # Materials
      ## Metals
      #### Copper
      ## Plastics
      ### Examples
      ~~~md
      ## Fenced example
      ~~~
      <!-- ### Hidden comment -->
      ### Reuse
      """
    let map = MindMapPort(markdown: markdown, title: "Class")
    precondition(map.nodes.map(\.title) == ["Materials", "Metals", "Copper", "Plastics", "Examples", "Reuse"])
    precondition(map.nodes.map(\.parent) == [nil, 0, 1, 0, 3, 3])
    let renamed = MindMapPort(markdown: markdown.replacingOccurrences(of: "Metals", with: "Alloys"), title: "Class")
    precondition(renamed.nodes[1].title == "Alloys" && renamed.nodes.map(\.parent) == map.nodes.map(\.parent))
    let visible = map.placements(collapsed: [])
    precondition(visible.map(\.depth) == [0, 1, 2, 1, 2, 2])
    precondition(visible[3].row == (visible[4].row + visible[5].row) / 2)
    precondition(Set(visible.map { "\($0.depth):\($0.row)" }).count == visible.count)
    precondition(map.placements(collapsed: [3]).map(\.id) == [0, 1, 2, 3])
    precondition(map.placements(collapsed: [0]).map(\.id) == [0])
    let code = MindMapPort(markdown: "    # Example\n  \t## Example\n    ~~~\n# Real\n~~~\n    ~~~\n## Still fenced\n~~~\n   ## Real child", title: "Code")
    precondition(code.nodes.map(\.title) == ["Real", "Real child"])
    let repeated = MindMapPort(markdown: "## A\n### Examples\n## B\n### Examples", title: "Topics")
    precondition(repeated.nodes.map(\.title) == ["Topics", "A", "Examples", "B", "Examples"])
    precondition(repeated.nodes.map(\.parent) == [nil, 0, 1, 0, 3])
    precondition(MindMapPort(markdown: "Plain prose", title: "Notes").nodes.isEmpty)
    let large = MindMapPort(markdown: String(repeating: "## Topic\n", count: 530), title: "Year")
    precondition(large.omitted == 30 && large.nodes.count == PluginNoteInsights.previewLimit + 1)
    print("PASS obsidian-mind-map: nested, skipped and duplicate headings, renamed branches, metadata, fences, folding and preview limit")
  }
}
