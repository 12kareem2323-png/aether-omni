import Foundation

@main
struct VaultMarkdownCheck {
  static func main() throws {
    let root = NoteFiles.canonical(URL(fileURLWithPath: NSTemporaryDirectory()))
      .appendingPathComponent("aether-link-check-" + UUID().uuidString).resolvingSymlinksInPath()
    let work = root.appendingPathComponent("Mechanics")
    let archive = root.appendingPathComponent("Archive")
    try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let text =
      "\u{feff}---\r\ntags: [mechanics]\r\n---\r\n# Intro\r\n🪶 [[Torque#Example|Worked example]]\r\n"
    let intro = try NoteFiles.create(root, in: work, name: "Intro", text: text)
    let torque = try NoteFiles.create(root, in: work, name: "Torque", text: "# Torque\n## Example")
    let oldTorque = try NoteFiles.create(root, in: archive, name: "Torque", text: "# Archived")
    let rootNote = try NoteFiles.create(root, in: root, name: "Index", text: "# Index")
    let catalog = try NoteFiles.catalog(root)
    let index = WikiLinkIndex(vault: root, notes: catalog.notes)
    precondition(index.resolve("Torque", from: intro)?.path == torque.path)
    precondition(index.resolve("Archive/Torque.md", from: intro)?.path == oldTorque.path)
    precondition(index.resolve("../Archive/Torque", from: intro)?.path == oldTorque.path)
    precondition(index.resolve("Torque", from: rootNote) == nil)
    precondition(index.resolve("../../Outside", from: intro) == nil)

    let blocks = MarkdownBlock.parse(text)
    precondition(blocks[0].source == "# Intro" && blocks[0].separator == "\r\n")
    precondition((text as NSString).substring(with: blocks[1].range) == blocks[1].source)
    let link = try require(catalog.notes.first { $0.url.path == intro.path }?.wikiLinks.first)
    precondition(
      link.target == "Torque" && link.anchor == "Example" && link.label == "Worked example")
    let ignored = "\u{60}[[Literal]]\u{60} \\[[Escaped]]\n~~~md\n[[Also ignored]]\n~~~\n[[Actual]]"
    precondition(MarkdownBlock.wikiLinks(in: ignored).map(\.target) == ["Actual"])
    precondition(MarkdownBlock.parse("").count == 1)
    let rendered = WikiLink.preview("🪶 [[One|First]] and [[Two|Second]]")
    let styled = try AttributedString(markdown: rendered)
    precondition(String(styled.characters) == "🪶 First and Second")
    precondition(styled.runs.compactMap(\.link).count == 2)
    print(
      "Vault Markdown checks passed: path resolution, aliases, ambiguity, ignored code, CRLF offsets and clickable links."
    )
  }

  static func require<T>(_ value: T?) throws -> T {
    guard let value else { throw CocoaError(.fileReadCorruptFile) }
    return value
  }
}
