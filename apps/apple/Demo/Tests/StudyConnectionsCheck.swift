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
    print("Study connections passed context placement, real targets, duplicate suppression, code fences and frontmatter.")
  }
}
