import Foundation

@main struct WritingContextCheck {
  static func main() async {
    let root = URL(fileURLWithPath: "/Fixture", isDirectory: true)
    let files = (0..<160).map { n in
      NoteFile(url: root.appendingPathComponent("Page \(n).md"), title: "Spring \(n)",
               summary: n.isMultiple(of: 2) ? "Balance force and momentum." : "Spring and force on a trolley.",
               modified: Date(timeIntervalSince1970: 0), wikiLinks: [])
    }
    var index = WritingTopicIndex(files.reversed())
    let all = files.map(\.url).sorted { $0.path < $1.path }
    let even = files.enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element.url)
      .sorted { $0.path < $1.path }
    for limit in [0, 1, 8, 64, 65, 160, 512] {
      let result = index.related("force", excluding: all[2], limit: limit)
      precondition(result == Array(all.filter { $0 != all[2] }.prefix(limit)))
      let popular = index.related("momentum spring force", excluding: nil, limit: limit)
      precondition(popular == Array((even + all.filter { !even.contains($0) }).prefix(limit)))
    }
    let worker = WritingContextWorker()
    let catalog = VaultCatalog(notes: files)
    let sources = WritingContextWorker.Sources(index: index, library: LibraryIndex(catalog, root: root),
                                               pages: files, current: even.first)
    let body = "A short 🧑🏽‍🔧 introduction"
    let hints = await worker.prepare(title: "Momentum force", body: body, before: body.utf16.count,
                                     paragraph: "A new theoretical result", examples: ["momentum secret phrase"],
                                     sources: sources)
    precondition(hints.prompt.contains(body) && hints.prompt.contains("Related note: Spring "))
    precondition(hints.prompt.contains("momentum secret phrase"))
    let privateHints = await worker.prepare(title: "Momentum force", body: body, before: body.utf16.count,
                                           paragraph: "A new theoretical result", examples: ["momentum secret phrase"],
                                           sources: nil)
    precondition(!privateHints.prompt.contains("Related note") && !privateHints.prompt.contains("secret"))
    let partial = await worker.prepare(title: "Lab", body: body, before: 0, paragraph: "momen",
                                       examples: ["momentum"], sources: sources)
    precondition(partial.local?.accepting(in: "momen") == "momentum")
    index.remove(all[1])
    let replacement = NoteFile(url: all[0], title: "Botany", summary: "Green foliage.",
                               modified: .now, wikiLinks: [])
    index.update(replacement)
    precondition(index.related("force", excluding: nil, limit: 500) == Array(all.dropFirst(2)))
    precondition(index.related("foliage", excluding: nil) == [all[0]])
    precondition(index.related("forc", excluding: nil).isEmpty)
    print("PASS ranked ties, exclusions, deletion, replacement, partial words, Unicode and private context isolation.")
  }
}
