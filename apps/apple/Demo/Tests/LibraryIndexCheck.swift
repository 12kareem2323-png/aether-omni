import Foundation

@main struct LibraryIndexCheck {
  static func main() {
    let root = URL(fileURLWithPath: "/Test Vault", isDirectory: true)
    let groups = ["Electrical", "Electrical/Wiring", "Mechatronics", "Mechatronics/Wiring",
                  "Mechatronics/Wiring/🔌", "Electrical 2", "Empty"].map { path in
      NoteFolder(url: root.appendingPathComponent(path, isDirectory: true),
                 title: String(path.split(separator: "/").last!), depth: path.filter { $0 == "/" }.count)
    }
    func page(_ id: Int, done: Bool) -> NoteFile {
      let path = groups[id % 6].url.appendingPathComponent("Card \(id).md")
      return NoteFile(url: path, title: "Card \(id)", summary: "Lab bench \(id)",
                      modified: Date(timeIntervalSince1970: 0), wikiLinks: [],
                      tasks: ChecklistProgress(in: MarkdownBlock.parse(done ? "- [x] plot" : "- [ ] plot")))
    }
    var source = VaultCatalog(folders: groups, notes: (0..<101).map { page($0, done: $0 % 3 == 0) })
    var index = LibraryIndex(source, root: root)
    func compare() {
      precondition(index.tree.map(\.id) == groups.filter { $0.depth == 0 }.map(\.url))
      precondition(index.tree[1].children?.first?.children?.first?.id == groups[4].url)
      precondition(index.rootPosition[groups[4].url] == 1 && index.rootPosition[groups[5].url] == 2)
      for (i, item) in source.notes.enumerated() { precondition(index.position(of: item.url) == i) }
      for group in groups {
        let ordered = source.notes.map(\.url).filter { $0.deletingLastPathComponent().path == group.url.path }
        precondition((index.pages[group.url.path] ?? []) == ordered)
        precondition(index.counts[group.url.path, default: 0] == ordered.count)
        let nested = source.notes.map(\.url).filter { $0.path.hasPrefix(group.url.path + "/") }
        let tally = index.noteCount(in: group.url)
        precondition(tally.direct == ordered.count && tally.total == nested.count)
        precondition(tally.nested == nested.count - ordered.count)
        let all = index.pagesBelow(group.url)
        precondition(Set(all) == Set(nested) && all.count == nested.count)
      }
      precondition(index.noteCount(in: root).total == source.notes.count)
      precondition(index.tasks.total == source.notes.count)
      precondition(index.tasks.done == source.notes.reduce(0) { $0 + $1.tasks.done })
    }
    compare()
    for i in 101..<146 {
      let item = page(i, done: true)
      index.prepend(item)
      source.notes.insert(item, at: 0)
      let changed = page(i, done: false)
      index.update(from: item, to: changed)
      source.notes[0] = changed
    }
    compare()
    while !source.notes.isEmpty {
      let i = (source.notes.count * 71 / 9) % source.notes.count
      let removed = source.notes.remove(at: i)
      index.remove(removed)
      precondition(index.position(of: removed.url) == nil)
      if source.notes.count.isMultiple(of: 13) { compare() }
    }
    precondition(index.counts.isEmpty && index.pages.isEmpty)
    let deep = page(4, done: false)
    index.prepend(deep)
    precondition(index.noteCount(in: groups[2].url).description == "1 note in subfolders")
    precondition(index.noteCount(in: groups[4].url).description == "1 note")
    index.remove(deep)
    index.remove(deep)
    precondition(index.noteCount(in: root).total == 0)
    print("PASS nested outline order, direct and recursive counts, inherited colours, inserts, saves and removals.")
  }
}
