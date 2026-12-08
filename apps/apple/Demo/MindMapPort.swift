import Foundation

/// The current-note preview from Obsidian Mind Map, drawn from the live Markdown in Aether.
struct MindMapPort: Sendable {
  struct Node: Identifiable, Sendable {
    let id: Int
    let title: String
    let parent: Int?
    var children: [Int] = []
  }

  struct Placement: Identifiable, Equatable {
    let id: Int
    let depth: Int
    let row: Double
  }

  let nodes: [Node]
  let omitted: Int

  init(markdown: String, title: String) {
    let outline = PluginNoteInsights(body: NoteFiles.body(markdown))
    omitted = outline.headingCount - outline.headings.count
    let headings = outline.headings
    guard let first = headings.first else {
      nodes = []
      return
    }
    // A sole top-level heading is already the root of the note's outline.
    let useFirst = headings.dropFirst().allSatisfy { $0.level > first.level }
    var result = [Node(id: 0, title: useFirst ? first.title : title, parent: nil)]
    var branch = [(level: useFirst ? first.level : 0, id: 0)]
    for heading in headings.dropFirst(useFirst ? 1 : 0) {
      while branch.count > 1 && branch.last!.level >= heading.level { branch.removeLast() }
      let parent = branch.last!.id
      let id = result.count
      result[parent].children.append(id)
      result.append(Node(id: id, title: heading.title, parent: parent))
      branch.append((heading.level, id))
    }
    nodes = result
  }

  /// Place leaves in document order, then center each parent above its visible span.
  func placements(collapsed: Set<Int>) -> [Placement] {
    guard !nodes.isEmpty else { return [] }
    var result: [Placement] = []
    var nextRow = 0.0
    @discardableResult
    func visit(_ id: Int, depth: Int) -> Double {
      let children = nodes[id].children
      let row: Double
      if children.isEmpty || collapsed.contains(id) {
        row = nextRow
        nextRow += 1
      } else {
        let rows = children.map { visit($0, depth: depth + 1) }
        row = (rows[0] + rows[rows.count - 1]) / 2
      }
      result.append(Placement(id: id, depth: depth, row: row))
      return row
    }
    visit(0, depth: 0)
    return result.sorted { $0.id < $1.id }
  }
}
