// Keep the FTS fixture independent of catalogue and UI measurements.
@testable import AetherBenchSubject
import Foundation

@main struct SearchWorkloads {
  static func main() throws {
    let files = FileManager.default
    let root = NoteFiles.canonical(files.temporaryDirectory)
      .appendingPathComponent("AetherSearch-" + UUID().uuidString, isDirectory: true)
    let vault = root.appendingPathComponent("Library", isDirectory: true)
    try files.createDirectory(at: vault, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: root) }
    precondition(useDeviceSearchCache(directory: root.appendingPathComponent("Cache").path))
    let count = 5000
    let body = String(repeating: "\nTrolley velocity and acceleration. On an inclined track, measure the velocity at regular intervals.\n", count: 6)
    var pages = [PageCandidate]()
    for index in 0..<count {
      let title = "Experiment \(index)"
      let name = title + ".md"
      let source = "# " + title + "\n" + body + "\nEnd of lesson \(index).\n"
      try Data(source.utf8).write(to: vault.appendingPathComponent(name))
      pages.append(PageCandidate(title: title, relativePath: name))
    }
    func measure(_ name: String, _ n: Int, _ body: (Int) throws -> Void) rethrows {
      var times = [Double]()
      for i in 0..<n {
        let start = ProcessInfo.processInfo.systemUptime
        try body(i)
        times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
      }
      times.sort()
      print(String(format: "%@ n=%d median_ms=%.3f p95_ms=%.3f", name, n, times[n/2],
                   times[Int(ceil(0.95 * Double(n))) - 1]))
    }
    try measure("fts-new", 1) { _ in
      let status = try refreshVaultSearch(vault: vault.path, rebuild: false)
      precondition(status.updatedNotes == count && status.skippedNotes == 0)
    }
    try measure("fts-unchanged", 3) { _ in
      let status = try refreshVaultSearch(vault: vault.path, rebuild: false)
      precondition(status.updatedNotes == 0 && status.indexedNotes == count)
    }
    try measure("fts-rare", 12) { i in
      let hits = try searchVault(vault: vault.path, query: "lesson \(i)", limit: 40)
      precondition(hits.count == 1 && hits[0].relativePath == pages[i].relativePath)
    }
    let expected = pages.map(\.relativePath).sorted().prefix(40)
    try measure("fts-common", 8) { _ in
      let hits = try searchVault(vault: vault.path, query: "velocity", limit: 40)
      precondition(hits.map(\.relativePath).elementsEqual(expected))
      precondition(hits.allSatisfy { $0.highlights.count == 2 && $0.excerpt.contains("velocity") })
    }
    try measure("fts-open", 12) { i in
      let hit = try resolveVaultSearchHit(vault: vault.path, relativePath: pages[i].relativePath, query: "velocity")
      precondition(hit?.relativePath == pages[i].relativePath && hit!.highlights.count == 2)
    }
    #if !LEGACY_PROBE
    let ranker = PageRanker(pages: pages)
    #endif
    measure("chooser-5000", 32) { i in
      let query = i.isMultiple(of: 2) ? "xp" : "experiment \(i)"
      #if LEGACY_PROBE
      let result = rankVaultPages(query: query, pages: pages, limit: 8)
      #else
      let result = ranker.matches(query: query, limit: 8)
      #endif
      precondition(result.count == 8 && (i.isMultiple(of: 2) || result[0] == UInt32(i)))
    }
    print("Verified common queries, rare phrases, highlights in matched paragraphs and ranked pages across \(count) files.")
  }
}
