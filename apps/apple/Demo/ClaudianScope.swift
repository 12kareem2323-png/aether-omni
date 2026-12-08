import Foundation

/// All input comes from the selected editor draft. This object has no vault or filesystem access.
struct ClaudianScope {
  struct Section: Identifiable { let id: Int; let heading: String; let range: NSRange }
  let note: String
  let sections: [Section]

  init(_ markdown: String) {
    note = NoteFiles.body(markdown)
    let prefixLength = markdown.utf16.count - note.utf16.count
    let headings = MarkdownBlock.parse(markdown).compactMap { block -> (Int, String, Int)? in
      guard !block.isCode, let m = block.source.firstMatch(of: /^(#{1,6})[ \t]+(.+)$/) else { return nil }
      return (block.id - prefixLength, String(m.output.2), m.output.1.count)
    }
    var following: [(Int, Int)] = [], ranges: [Section] = []
    for (offset, title, depth) in headings.reversed() {
      while let last = following.last, last.1 > depth { following.removeLast() }
      let end = following.last?.0 ?? note.utf16.count
      ranges.append(Section(id: offset, heading: title, range: NSRange(location: offset, length: end - offset)))
      if following.last?.1 == depth { following.removeLast() }
      following.append((offset, depth))
    }
    sections = Array(ranges.reversed().prefix(200))
  }

  func source(section id: Int?) -> String {
    guard let id else { return note }
    guard let section = sections.first(where: { $0.id == id }) else { return "" }
    return (note as NSString).substring(with: section.range)
  }
}
