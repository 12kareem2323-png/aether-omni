import Foundation

@main struct StudyPageCheck {
  @MainActor static func main() async throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let note = root.appendingPathComponent("Personal file name.md")
    let board = try VelinBoardLink.create(in: root, beside: note, title: "Lab")
    let source = "\u{feff}---\r\nowner: Private\r\n---\r\n# Loads ⚖️\r\n\r\n\(board)\r\n\r\n" +
      "This is **below** the diagram.\r\n[Reference](https://example.org)\r\n\r\n" +
      "~~~dataview\r\nLIST FROM \"Personal\"\r\n~~~\r\n"
    try Data(source.utf8).write(to: note)
    let page = StudyPage(source: source, note: note, vault: root, theme: .sakura)
    let plain = try await page.render(.init())
    for word in ["Private", "Personal", "<img", "https://", ".engboard", ".kadboard", "<script"] {
      precondition(!plain.html.contains(word), "Unexpected export content \(word)")
    }
    precondition(plain.html.contains("default-src 'none'") && plain.html.contains("<h1>Loads ⚖️</h1>"))
    let preview = try await page.render(.init(links: true, boards: true))
    let html = preview.html
    precondition(html.contains("href=\"https://example.org\""))
    precondition(html.contains("data:image/png;base64,iVBOR"))
    precondition(html.range(of: "<img")!.lowerBound < html.range(of: "<strong>below</strong>")!.lowerBound)
    let file = root.appendingPathComponent("Review.html")
    try page.save(preview, to: file)
    let stored = try Data(contentsOf: file)
    precondition(stored == Data(html.utf8))
    do {
      try page.save(preview, to: note)
      preconditionFailure("A note cannot be the destination.")
    } catch is StudyPage.Failure {}
    let original = try Data(contentsOf: note)
    precondition(original == Data(source.utf8))
    let many = StudyPage(source: String(repeating: board + "\n", count: 7), note: note, vault: root, theme: .halo)
    do {
      _ = try await many.render(.init(boards: true))
      preconditionFailure("Expected an export size warning.")
    } catch is StudyPage.Failure {}
    print("Private single-note export, embedded drawing and exact preview save passed")
  }
}
