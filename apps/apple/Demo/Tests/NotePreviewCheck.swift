import Foundation

@main struct NotePreviewCheck {
  static func main() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("aether-reading-\(UUID())", isDirectory: true).standardizedFileURL
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let files = [
      "Torque": "---\ntags: [moments]\n---\n# Torque\n\n[[Pivot]]\n\n- [x] Find the fulcrum.",
      "Pivot": "# Pivot\n\n[[Torque]]",
      "Beam": "---\ntopic:\n  - moments\n---\n# Beam\n\nSimply supported.",
      "Tension": "# Tension\n\nA keyword #moments",
      "Back": "# Back\n\nLook at [[Torque]].",
      "Kitchen": "# Kitchen\n\nChocolate.\n~~~\n#moments [[Torque]]\n~~~",
      "Blank": "",
    ]
    for (name, content) in files { try content.write(to: root.appendingPathComponent(name + ".md"), atomically: true, encoding: .utf8) }
    let notes = try NoteFiles.catalog(root).notes
    let torque = notes.first { $0.title == "Torque" }!
    let preview = try PreviewPage.load(note: torque, draft: nil, vault: root, notes: notes)
    precondition(!preview.shortened && preview.blocks.first?.source == "[[Pivot]]")
    precondition(preview.related.map(\.page.title) == ["Pivot", "Back", "Beam", "Tension"])
    precondition(preview.related[0].reason == "Linked both ways")
    precondition(preview.related[1].reason == "Links to this page")
    precondition(preview.related[2].reason == "Shared topic · moments")
    let pivot = preview.next(excluding: [torque])!
    precondition(pivot.title == "Pivot" && preview.next(excluding: [torque, pivot])?.title == "Back")
    precondition(preview.next(excluding: notes) == nil)
    let blank = notes.first { $0.title == "Blank" }!
    let empty = try PreviewPage.load(note: blank, draft: nil, vault: root, notes: notes)
    precondition(empty.blocks.isEmpty && empty.related.isEmpty)
    let draft = try PreviewPage.load(note: blank, draft: "Fresh text\n[[Pivot]] " + String(repeating: "a", count: 14_000), vault: root, notes: notes)
    precondition(draft.shortened && draft.blocks[0].source == "Fresh text" && draft.related.first?.id == pivot.id)
    for (name, content) in files {
      let bytes = try Data(contentsOf: root.appendingPathComponent(name + ".md"))
      precondition(bytes == Data(content.utf8))
    }
    try fm.removeItem(at: torque.url)
    do {
      _ = try PreviewPage.load(note: torque, draft: nil, vault: root, notes: notes)
      fatalError("A deleted note must report a read error")
    } catch {}
    print("PASS note previews: link priority, backlinks, YAML and inline tags, code exclusion, empty notes, navigation, drafts, truncation and read-only files")
  }
}
