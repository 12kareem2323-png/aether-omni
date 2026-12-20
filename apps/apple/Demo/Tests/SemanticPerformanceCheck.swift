import Foundation

@main struct SemanticPerformanceCheck {
  static func main() async throws {
    let resources = URL(fileURLWithPath: CommandLine.arguments[1])
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let cache = root.appendingPathComponent("Cache")
    let note = root.appendingPathComponent("Current.md")
    let query = "Plants use sunlight to turn carbon dioxide and water into glucose."
    let evidence = "Photosynthesis allows vegetation to produce sugar using light from the sun."
    let profiles = (0..<256).map { index -> NoteFile in
      var page = NoteFile(url: root.appendingPathComponent("Lesson-\(index).md"), title: "Page \(index)",
                          summary: "", modified: .distantPast, wikiLinks: [])
      page.ideaPassages = (0..<6).map { "Our meeting number \(index * 6 + $0) will be held in room forty at noon." }
      if index == 255 { page.ideaPassages[5] = evidence }
      return page
    }
    let index = SemanticNotebook(vault: root, resources: resources, cacheRoot: cache)
    let clock = ProcessInfo.processInfo
    let start = clock.systemUptime
    let cold = try await index.matches(passages: [query], current: note, pages: profiles)
    let initial = clock.systemUptime - start
    precondition(cold.count == 1 && cold[0].page.url == profiles[255].url && cold[0].canAutoLink)
    // A second process could reproduce the ranking even with no encoder present.
    let restored = SemanticNotebook(vault: root, resources: nil, cacheRoot: cache)
    let time = clock.systemUptime
    let warm = try await restored.matches(passages: [query], current: note, pages: profiles)
    let elapsed = clock.systemUptime - time
    precondition(warm.count == 1 && warm[0].similarity == cold[0].similarity)
    let hot = try await restored.matches(passages: [query], current: note, pages: profiles)
    precondition(hot.count == 1 && hot[0].evidence == evidence)
    // A dozen identical passages should select the same file paths even
    // when their input order is reversed. The map still sees all matches.
    let tied = profiles.prefix(35).reversed().map { file in
      var copy = file
      copy.ideaPassages = [evidence]
      return copy
    }
    let entire = try await restored.matches(passages: [query], current: note, pages: tied)
    precondition(entire.count == tied.count)
    for limit in [0, 2, 12, 35, 65] {
      let window = try await restored.matches(passages: [query], current: note, pages: tied, limit: limit)
      precondition(window.map { $0.page.url } == entire.prefix(limit).map { $0.page.url })
      precondition(window.allSatisfy { $0.evidence == evidence && $0.similarity == hot[0].similarity })
    }
    do {
      _ = try await restored.matches(passages: [query + " Edited."], current: note, pages: profiles)
      preconditionFailure("A changed passage must never use the old embedding.")
    } catch let error as CocoaError { precondition(error.code == .fileNoSuchFile) }
    print(String(format:"PASS 1,536 passages, one relevant note. Initial indexing %.3f s, reopened cache without model %.1f ms.",
                 initial, elapsed * 1000))
  }
}
