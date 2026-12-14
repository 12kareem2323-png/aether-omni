import Foundation

@main struct SemanticConnectionsCheck {
  static func main() async throws {
    let resources = URL(fileURLWithPath: CommandLine.arguments[1])
    let base = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    let vault = base.appendingPathComponent("Notes")
    let cache = base.appendingPathComponent("Cache")
    try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: base) }
    let body = "Plants use sunlight to turn carbon dioxide and water into glucose."
    let alternate = "Photosynthesis allows vegetation to produce sugar using light from the sun."
    let source = "# Biology\r\n\r\n" + body + "\r\n\r\n- [ ] Check my work.\r\n"
    let first = vault.appendingPathComponent("A.md")
    let second = vault.appendingPathComponent("B.md")
    let third = vault.appendingPathComponent("C.md")
    let ignored = vault.appendingPathComponent("Code.md")
    try source.write(to: first, atomically: true, encoding: .utf8)
    try alternate.write(to: second, atomically: true, encoding: .utf8)
    try "The meeting will be held in room forty at noon.".write(to: third, atomically: true, encoding: .utf8)
    let excluded = "---\ntitle: " + body + "\n---\n# " + body + "\n\u{60}\u{60}\u{60}\nsome code " + body + "\n\u{60}\u{60}\u{60}\n[[Example]] " + body
    try excluded.write(to: ignored, atomically: true, encoding: .utf8)
    let pages = try NoteFiles.catalog(vault).notes
    let notebook = SemanticNotebook(vault: vault, resources: resources, cacheRoot: cache)
    let matches = try await notebook.matches(passages: [body], current: first, pages: pages)
    guard matches.count == 1, let hit = matches.first, hit.page.url == second, hit.canAutoLink else {
      fatalError("Unexpected semantic matches \(matches.map { ($0.page.title, $0.similarity) })")
    }
    let hidden = try await notebook.matches(passages: [body], current: first, pages: pages, excluding: [second])
    precondition(hidden.isEmpty)
    let index = WikiLinkIndex(vault: vault, notes: pages)
    guard let choice = ContextLinkChoice.byMeaning(source: source, current: first, index: index, ideas: matches) else {
      fatalError("Missing automatic placement for disjoint vocabulary")
    }
    let link = WikiCompletion.link(to: choice.target, from: first, in: index)
    let linked = choice.materialize(in: source, link: link)
    precondition(linked.contains(body + "\r\n\r\n> Same idea · " + link))
    precondition(linked.contains("- [ ] Check my work.") && linked.filter { $0 == "\n" }.isEmpty)
    precondition(ContextLinkChoice.byMeaning(source: linked, current: first, index: index, ideas: matches) == nil)
    let live = ContextLinkChoice.joined([choice], source: source, current: first, index: index,
                                        protecting: source.utf16.count)
    precondition(live.hasPrefix(source + "\r\n") && live.contains("> Same idea · " + link))
    precondition(live.filter { $0 == "\n" }.isEmpty)
    let buildingCode = source + "~~~swift\r\n"
    let protected = ContextLinkChoice.joined([choice], source: buildingCode, current: first,
                                             index: index, protecting: buildingCode.utf16.count)
    precondition(protected == buildingCode)
    let map = KnowledgeConnections.matches(for: first, title: "Biology", body: source, in: vault, notes: pages, ideas: matches)
    precondition(map.first?.isIdea == true && map.first?.isSaved == false)
    try linked.write(to: first, atomically: true, encoding: .utf8)
    let after = try NoteFiles.catalog(vault).notes
    let saved = KnowledgeConnections.matches(for: second, title: "General", body: alternate, in: vault, notes: after)
    precondition(saved.contains { $0.page.url == first && $0.isSaved && $0.isIdea && $0.incoming })
    let warmed = try await SemanticNotebook(vault: vault, resources: resources, cacheRoot: cache)
      .matches(passages: [body], current: first, pages: after)
    precondition(warmed.count == 1 && warmed.first?.similarity == hit.similarity)
    for (a,b) in [("Force must increase.", "Force must decrease."),
                  ("Power is 1 MW.", "Power is 1 mW."),
                  ("At 12 m/s.", "At 12 m/s²."),
                  ("Heating is safe.", "Heating is not safe."),
                  ("The value was 0.25 m.", "The value was 25 m."),
                  ("Measured at −18 °C", "Measured at 18 °C")] {
      precondition(!IdeaMatch(page: hit.page, source: a, evidence: b, similarity: 0.99).canAutoLink, a)
    }
    let weak = IdeaMatch(page: hit.page, source: body, evidence: alternate, similarity: 0.56)
    precondition(!weak.canAutoLink)
    precondition(ContextLinkChoice.byMeaning(source: source, current: first, index: index, ideas: [weak]) == nil)
    precondition(ContextLinkChoice.byMeaning(source: source, current: first, index: index, ideas: [weak], accepting: second) != nil)
    print("Local meaning match \(hit.similarity) persisted and resolved in both directions. Exclusions, review-only matches, numerical safeguards and cached inference passed.")
  }
}
