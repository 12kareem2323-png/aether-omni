import Foundation

@main struct StudyConnectionsCheck {
  static func main() throws {
    let vault = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: vault) }
    let current = NoteFiles.canonical(try NoteFiles.create(vault, in: vault, name: "Bench", text: "# Bench"))
    _ = try NoteFiles.create(vault, in: vault, name: "Closed circuit", text: "# Closed circuit\n\nA conducting path lets current flow through the lamp.")
    _ = try NoteFiles.create(vault, in: vault, name: "Forest canopy", text: "# Forest canopy\n\nLeaves collect sunlight.")
    let pages = try NoteFiles.catalog(vault).notes
    let index = WikiLinkIndex(vault: vault, notes: pages)
    func candidates(_ source: String) -> [ContextLinkChoice] {
      ContextLinkChoice.shortlist(source: source, current: current, vault: vault, candidates: pages, index: index)
    }
    let sentence = "A lamp needs a closed circuit to carry current."
    let source = "---\r\ntitle: Lab\r\n---\r\n# Bench\r\n\(sentence)\r\n\r\nRecord a reading next."
    let choices = candidates(source)
    precondition(choices.count == 1 && choices[0].exact)
    let target = choices[0].target
    let link = WikiCompletion.link(to: target, from: current, in: index)
    let updated = choices[0].materialize(in: source, link: link)
    precondition(updated.hasPrefix("---\r\ntitle: Lab\r\n---\r\n# Bench\r\n" + sentence + "\r\n\r\n> See also · "))
    precondition(updated.hasSuffix("Record a reading next.") && candidates(updated).isEmpty)
    precondition(candidates("~~~\n" + sentence + "\n~~~").isEmpty)
    precondition(candidates("# Closed circuit\n\nNo overlap here.").isEmpty)
    let tool = NoteFile(url: vault.appendingPathComponent("Trolley test.md"), title: "Trolley test",
                        summary: "A heavier trolley gains speed more slowly when the push stays the same.", modified: .now, wikiLinks: [])
    let generic = KnowledgeConnections.matches(for: current, title: "Class notes",
      body: "The glass container held warm water during the test.\n> Same idea · [[Water temperature]]",
      in: vault, notes: [tool])
    precondition(generic.isEmpty)
    let unrelated = NoteFile(url: vault.appendingPathComponent("Water temperature.md"), title: "Water temperature",
      summary: "In our experiment we checked how warm the water was in the glass container.", modified: .now, wikiLinks: [])
    let classroom = KnowledgeConnections.matches(for: current, title: "Leaf experiment",
      body: "Photosynthesis allows vegetation to produce sugar using light from the sun.",
      in: vault, notes: [unrelated])
    precondition(classroom.isEmpty, "A classroom label alone is insufficient evidence of shared ideas")
    let idea = IdeaMatch(page: tool, source: "Acceleration depends on force and mass.",
      evidence: tool.summary, similarity: 0.75)
    let related = KnowledgeConnections.matches(for: current, title: "Mechanics",
      body: idea.source, in: vault, notes: [tool,unrelated], ideas: [idea])
    precondition(related.count == 1 && related.first?.id == tool.url)
    precondition(related.first?.idea?.evidence == tool.summary && related.first?.isIdea == true)
    let hub = (1...18).map { NoteFile(url: vault.appendingPathComponent("Page \($0).md"),
      title: "Page \($0)", summary: "", modified: .now, wikiLinks: []) }
    let many = hub.map { "> Same idea · [[\($0.title)]]" }.joined(separator: "\n\n")
    let preview = KnowledgeConnections.matches(for: current, title: "Hub", body: many, in: vault, notes: hub)
    let fullMap = KnowledgeConnections.matches(for: current, title: "Hub", body: many, in: vault, notes: hub, includeAllSaved: true)
    precondition(preview.count == 12 && fullMap.count == hub.count && fullMap.allSatisfy(\.isSaved))
    print("Study connections passed context placement, real targets, duplicate suppression, code fences and frontmatter.")
  }
}
