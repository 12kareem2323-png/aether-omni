import Foundation

@main struct AssistantSearchCheck {
  static func main() async throws {
    let resources = URL(fileURLWithPath: CommandLine.arguments[1])
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let note = root.appendingPathComponent("Leaf.md")
    let lesson = root.appendingPathComponent("Water.md")
    let intro = "# Plant cells 🌿\r\n\r\n"
    let text = intro + "During **photosynthesis**, plants convert light energy into chemical energy stored in sugars.\r\n"
    try text.write(to: note, atomically: true, encoding: .utf8)
    try "# Water\n\nLab safety notes for the class.".write(to: lesson, atomically: true, encoding: .utf8)
    let store = LectureFiles(note: lesson)
    var document = LectureDocument()
    document.transcript = [.init(start: 113, text: "Evaporation is the change of liquid into a gas.")]
    document.script = "The condenser changes vapour into a liquid."
    try store.save(document)
    let pages = try NoteFiles.catalog(root).notes
    let worker = VaultSearchWorker()
    _ = try await worker.refresh(root, rebuild: true)
    let classes = ClassSearch()
    try await classes.discover(pages, vault: root)
    let notebook = SemanticNotebook(vault: root, resources: resources, cacheRoot: nil)
    func search(_ writing: Bool, _ recordings: Bool, meaning: Bool = true) -> StudySearch {
      StudySearch(vault: root, notes: pages, worker: worker, classes: classes,
        notebook: meaning ? notebook : nil, writing: writing, recordings: recordings)
    }
    let all = search(true, true)
    let question = "What happens during photosynthesis?"
    let sources = try await all.retrieve(question)
    guard let best = sources.first else { fatalError("No source") }
    precondition(best.page == note && best.offset == intro.utf16.count && best.excerpt.contains("sugars"))
    let reply = try await all.answer(question, using: sources, engine: AssistantEngine(package: resources))
    guard let answer = reply.answer?.lowercased() else { fatalError(reply.message ?? "No answer") }
    print("Answer from personal notebook:", answer)
    precondition(answer.contains("light") || answer.contains("plant") || answer.contains("sugar"))
    // Discovery is a separate decision from giving the model a passage.
    precondition(StudySearch.offersConnection(best: 0.44, next: 0.31, termCount: 4))
    precondition(!StudySearch.offersConnection(best: 0.44, next: 0.40, termCount: 4))
    precondition(!StudySearch.offersConnection(best: 0.39, next: nil, termCount: 5))
    precondition(!StudySearch.offersConnection(best: 0.45, next: 0.20, termCount: 1))
    var discovery = best
    discovery.possibleConnection = true
    precondition(!discovery.canExplain)
    let refused = try await all.answer(question, using: [discovery], engine: AssistantEngine(package: nil))
    precondition(refused.answer == nil && refused.followUp == nil && refused.message?.contains("related") == true)
    let exact = try await all.answer("What was the recorded voltage?", using: [best], engine: AssistantEngine(package: nil))
    precondition(exact.answer == nil && exact.followUp == nil && exact.message?.contains("couldn’t find") == true)
    let quoted = try await all.retrieve("Quote photosynthesis")
    precondition(quoted.first?.lookupMode == .wording && !quoted.contains(where: { $0.canExplain }))
    let quotedReply = try await all.answer("Quote photosynthesis", using: quoted, engine: AssistantEngine(package: nil))
    precondition(quotedReply.answer == nil && quotedReply.message?.contains("Copy with source") == true)
    let semantic = try await search(true, false).retrieve("Vegetation uses sunlight to make glucose.")
    precondition(semantic.first?.page == note && semantic.first?.semantic == true)
    let spoken = try await search(false, true).retrieve("What is evaporation?")
    precondition(spoken.first?.lesson?.seconds == 113)
    let printed = try await search(false, true).retrieve("condenser")
    precondition(printed.first?.lesson?.kind == .script)
    let noWriting = try await search(false, true).retrieve(question)
    let noClasses = try await search(true, false).retrieve("evaporation")
    let unknown = try await all.retrieve("Where are the chihuahuas?")
    let empty = try await all.retrieve("Where is it?")
    precondition(noWriting.isEmpty && noClasses.isEmpty && unknown.isEmpty && empty.isEmpty)
    try "# Different".write(to: note, atomically: true, encoding: .utf8)
    do { try best.validate(in: root); fatalError("Stale note") } catch NoteFileError.changed {}
    let gone = try await all.retrieve(question)
    precondition(gone.isEmpty, "Old index excerpt reached a new question")
    document.transcript = []
    try store.save(document)
    do { try spoken[0].validate(in: root); fatalError("Stale class") } catch NoteFileError.changed {}
    // Same first hundred characters and path, changed meaning at the end.
    let prefix = String(repeating: "Review the lecture on ecology. ", count: 5)
    try (prefix + "Leaves require oxygen.").write(to: note, atomically: true, encoding: .utf8)
    _ = try await worker.refresh(root, rebuild: false)
    try (prefix + "Leaves produce oxygen.").write(to: note, atomically: true, encoding: .utf8)
    let old = try await search(true, false, meaning: false).retrieve("oxygen")
    precondition(old.isEmpty)
    let updated = try await search(true, false, meaning: false).retrieve("oxygen")
    precondition(updated.first?.excerpt.contains("produce") == true)
    print("Local questions, exact & semantic matches, original offsets, scope, timestamps and stale sources passed.")
  }
}
