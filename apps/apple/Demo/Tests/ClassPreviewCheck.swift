import Foundation

@main struct ClassPreviewCheck {
  static func main() throws {
    let fm = FileManager.default
    let root = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let date = Date(timeIntervalSince1970: 1_797_221_280)
    let plants = "Green leaves capture sunlight and store energy as sugar."
    let carts = "An increase in mass reduces acceleration at constant force."
    func write(_ title: String, _ idea: String, customDate: String? = nil) throws -> (NoteFile, String) {
      var source = QuickClassPage(subject: title, date: date).markdown
        .replacingOccurrences(of: "## Key ideas\n", with: "## Key ideas\n" + idea)
      if let customDate { source = source.replacingOccurrences(of: date.formatted(date: .long, time: .shortened), with: customDate) }
      let url = try NoteFiles.create(root, in: root, name: title, text: source)
      return (NoteFiles.describe(url, modified: date), source)
    }
    let (leaf, first) = try write("Leaves and light", plants)
    let (cart, second) = try write("Dynamics", carts)
    let (empty, _) = try write("Algebra", "", customDate: "14 December 2026 at 4:07 AM")
    precondition(leaf.summary == plants && cart.summary == carts && empty.summary.isEmpty)
    precondition(leaf.ideaPassages == [plants] && cart.ideaPassages == [carts] && empty.ideaPassages.isEmpty)
    precondition(leaf.tasks.total == 1 && empty.tasks.total == 1)
    let pages = [leaf, cart, empty]
    let noFalseLinks = try PreviewPage.load(note: cart, draft: second, vault: root, notes: pages)
    precondition(noFalseLinks.related.isEmpty && noFalseLinks.blocks.contains(where: { $0.source == "## Key ideas" }))
    let fresh = KnowledgeConnections.queryText(title: leaf.title, blocks: MarkdownBlock.parse(first))
    precondition(!fresh.contains("2026") && !fresh.contains("## Questions") && fresh.contains(plants))
    precondition(WritingTopicIndex(pages).related(fresh, excluding: leaf.url).isEmpty)
    let (similar, _) = try write("Chlorophyll", "Leaves absorb sunlight for photosynthesis.")
    let hits = try PreviewPage.load(note: leaf, draft: nil, vault: root, notes: pages + [similar])
    precondition(hits.related.map(\.id) == [similar.url])
    let muted = try PreviewPage.load(note: leaf, draft: nil, vault: root, notes: pages + [similar], dismissed: [similar.url])
    precondition(muted.related.isEmpty)
    let ref = try PreviewPage.load(note: leaf, draft: first + "\n[[Dynamics]]", vault: root, notes: pages)
    precondition(ref.related.count == 1 && ref.related[0].id == cart.url && ref.related[0].linked)
    for (i, value) in ["14 décembre 2026 à 04:07", "December 14, 2026 at 4:07 AM",
                       "14. Dezember 2026 um 04:07", "2026年12月14日 04:07"].enumerated() {
      let (page, _) = try write("Translations \(i)", "v = fλ", customDate: value)
      precondition(page.summary == "v = fλ" && page.ideaPassages.isEmpty, page.summary)
    }
    let real = "Our group used a 2026 catalogue to select the 1:20 gear."
    let (gears, _) = try write("Gears", real)
    precondition(gears.summary == real)
    let dated = "# Log\n\n14 December 2026 at 4:07 AM\n\nA dated entry."
    let datePage = try NoteFiles.create(root, in: root, name: "Log", text: dated)
    precondition(NoteFiles.describe(datePage, modified: date).summary == "14 December 2026 at 4:07 AM")
    let bytes = try Data(contentsOf: leaf.url)
    precondition(bytes == Data(first.utf8))
    print("PASS Quick Class previews, multilingual timestamps, task counts, ignored suggestions, genuine links and unchanged Markdown")
  }
}
