import AppKit

@main struct AssistantRecapCheck {
  @MainActor static func main() async throws {
    let resources = URL(fileURLWithPath: CommandLine.arguments[1])
    let document = """
      ---
      title: Unpublished early plan
      tags: [final]
      ---
      # Investigating leaves 🌿
      ## Food
      Photosynthesis converts light into chemical energy.
      ## Experiments
      Starch is a way to store glucose in leaves.
      <!-- Private
      The private plan is to leave on Friday.
      -->
      ~~~swift
      print("Not part of the lesson")
      ~~~
      - [x] Submit the report.
      - [ ] Verify the diagram.
      1. Bring two leaves by Monday.
      The deadline is Wednesday.
      Why does the control stay brown?
      > Same idea · [[Another page]]
      """.replacingOccurrences(of: "\n", with: "\r\n")
    let rows = MarkdownBlock.parse(document)
    let brief = try await NoteRecap.prepare(rows, engine: AssistantEngine(package: resources))
    precondition(brief.modelPicked && brief.ideas.count == 2 && !brief.limited)
    precondition(Set(brief.ideas.map(\.section)) == ["Food", "Experiments"])
    precondition(brief.next.count == 3 && brief.questions.count == 1, brief.markdown)
    precondition(!brief.markdown.contains("Submit") && !brief.markdown.contains("private") &&
                 !brief.markdown.contains("Unpublished") && !brief.markdown.contains("another") &&
                 !brief.markdown.contains("Not part"))
    for point in brief.ideas + brief.next + brief.questions {
      let block = rows.first { $0.id == point.id }!
      precondition(block.source.contains(point.passage))
    }
    precondition(brief.next[0].asTask == nil && brief.next[2].asTask == nil)
    let job = brief.next[1]
    precondition(job.asTask == "1. [ ] Bring two leaves by Monday.", brief.markdown)

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let session = NotesSession(modelResources: nil)
    session.openVault(folder, remember: false)
    session.newNote()
    let page = session.note!
    let undo = UndoManager()
    undo.groupsByEvent = false
    session.changeText(document)
    session.recapRequest = UUID()
    precondition(WorkspaceCommand.ranked("summary", in: session).first == .recap)
    precondition(session.changeParagraph(in: page, at: job.id, original: job.taskLine!, with: job.asTask!, undo: undo, action: "Make task"))
    precondition(session.recapRequest == nil)
    precondition(!session.changeParagraph(in: page, at: job.id, original: job.taskLine!, with: job.asTask!, undo: undo, action: "Stale"))
    precondition(session.undoStructure(redo: false))
    precondition(session.save())
    let restored = try Data(contentsOf: page)
    precondition(restored == Data(document.utf8))
    let fallback = try await NoteRecap.prepare(rows, engine: AssistantEngine(package: nil))
    precondition(!fallback.modelPicked && fallback.ideas.count == 2 && fallback.next == brief.next)
    let blank = try await NoteRecap.prepare(MarkdownBlock.parse("# Class\n## Key ideas\n## Questions\n## Next actions\n- [ ] Review these notes"), engine: nil)
    precondition(blank.isEmpty)
    let long = try await NoteRecap.prepare(MarkdownBlock.parse(String(repeating: "a\n", count: 12_100)), engine: nil)
    precondition(long.limited && long.isEmpty)
    let task = Task {
      try await NoteRecap.prepare(rows, engine: AssistantEngine(package: resources))
    }
    task.cancel()
    do { _ = try await task.value; fatalError("Cancelled recap accepted") } catch is CancellationError { }
    print("On-device note recap, sources, hidden text, task conversion, undo, fallback and cancellation passed.")
  }
}
