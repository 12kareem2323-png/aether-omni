import Foundation

@main
struct VaultCopilotCheck {
  static func main() async throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory)
      .appendingPathComponent("aether-copilot-" + UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let a = root.appendingPathComponent("Materials")
    let b = root.appendingPathComponent("Archive")
    for folder in [a, b] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
    let original = "---\r\ntag: irrelevant\r\n---\r\n# Results\r\n\r\nThe Cerulean specimen reached 72 degrees.\r\n"
    let pageA = try NoteFiles.create(root, in: a, name: "Results", text: original)
    let pageB = try NoteFiles.create(root, in: b, name: "Results", text: "# Results\nOld notes on vellum.\n")
    let unrelated = try NoteFiles.create(root, in: b, name: "Printing", text: "# Printing\nSlower feed rates improved the print.\n")
    let list = try NoteFiles.catalog(root).notes
    let draft = "# Results\n\nRetest the Asterite solution on Friday.\n~~~swift\nlet Cerulean = 0\n~~~\n"
    func search(_ question: String) throws -> [VaultCopilotPassage] {
      try VaultCopilot.search(question: question, vault: root, notes: list, current: pageB, draft: draft).passages
    }
    let q = "Which note mentions Cerulean?"
    let sources = try search(q)
    precondition(sources.count == 1 && sources[0].id.url == pageA && sources[0].path == "Materials/Results.md")
    precondition(sources[0].heading == "Results")
    precondition(sources[0].id.line == 6 && sources[0].quote == "The Cerulean specimen reached 72 degrees.")
    let unsaved = try search("What about Asterite?")
    precondition(unsaved.count == 1 && unsaved[0].id.url == pageB && unsaved[0].id.line == 3)
    for missing in ["zeppelins", "irrelevant", "vellum", "Which of my notes?"] {
      let absent = try search(missing)
      precondition(absent.isEmpty)
    }
    let both = sources + unsaved
    precondition(VaultCopilot.selected("[S2] [S2] [S5] [S1]", from: both) == [unsaved[0], sources[0]])
    precondition(VaultCopilot.selected("I guessed a value of 7", from: both).isEmpty)
    try FileManager.default.removeItem(at: unrelated)
    let missingPage = try VaultCopilot.search(question: q, vault: root, notes: list, current: pageB, draft: draft)
    precondition(missingPage.unreadable == 1 && missingPage.passages == sources)
    do {
      _ = try await VaultCopilot.answer(q, from: sources, engine: AssistantEngine(package: nil))
      fatalError("Unavailable model unexpectedly accepted")
    } catch AssistantFailure.unavailable { }
    if CommandLine.arguments.count == 2 {
      let engine = AssistantEngine(package: URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
      let chosen = try await VaultCopilot.answer(q, from: sources, engine: engine)
      precondition(chosen == sources, "Bundled model did not select the relevant passage")
      print("PASS offline model · \(chosen[0].path) · line \(chosen[0].id.line) · \(chosen[0].quote)")
    }
    print("PASS copilot vault retrieval, exact citations, draft, duplicate titles, missing evidence and offline fallback")
  }
}
