import Foundation

@main struct ClassLinksCheck {
  @MainActor static func main() async throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let note = root.appendingPathComponent("Lecture.md")
    let other = root.appendingPathComponent("Lab.md")
    let third = root.appendingPathComponent("Weather.md")
    let lesson = "Plants use sunlight to turn carbon dioxide and water into glucose."
    let lab = "Photosynthesis allows vegetation to produce sugar using light from the sun."
    let next = "Evaporation changes liquid water into water vapour."
    let header = "# Lecture\r\n\r\n## Key ideas\r\n\r\n- [ ] Review these notes\r\n"
    try header.write(to: note, atomically: true, encoding: .utf8)
    try lab.write(to: other, atomically: true, encoding: .utf8)
    try next.write(to: third, atomically: true, encoding: .utf8)
    let app = NotesSession(modelResources: URL(fileURLWithPath: CommandLine.arguments[1]))
    app.openVault(root, remember: false)
    while app.isIndexing { try await Task.sleep(for: .milliseconds(35)) }
    app.openNote(note)
    let store = LectureFiles(note: note)
    var doc = LectureDocument()
    doc.transcript = [.init(start: 86, text: lesson)]
    doc.script = next
    doc.points = LectureDocument.brief(note: header, script: next, voice: doc.transcript)
    try store.save(doc)
    app.openNote(other)
    await app.classFinished(note: note, sessionID: doc.id)
    var result = ""
    for _ in 0..<200 {
      result = try NoteFiles.read(note, in: root).0
      if result.contains("[[Lab]]") { break }
      try await Task.sleep(for: .milliseconds(65))
    }
    precondition(result.hasPrefix(header) && result.contains("[[Lab]]") && result.contains("[[Weather]]"), result)
    precondition(result.filter { $0 == "\n" }.isEmpty)
    precondition(app.note == other && app.text == lab && !app.isDirty)
    let updated = try NoteFiles.catalog(root)
    let page = updated.notes.first { $0.url == note }!
    let hits = try await app.ideas(for: page)
    precondition(hits.contains { $0.page.url == other && $0.sourceClass?.seconds == 86 })
    let source = hits.first { $0.page.url == other }!.sourceClass!
    let jump = try source.destination(page: note, title: "Lecture", vault: root)
    precondition(jump.lecture == doc.id && jump.seconds == 86 && jump.kind == .recording && jump.excerpt == lesson)
    let script = hits.first { $0.page.url == third }!.sourceClass!
    let line = try script.destination(page: note, title: "Lecture", vault: root)
    precondition(line.lecture == doc.id && line.seconds == nil && line.kind == .script && line.excerpt == next)
    precondition((try? source.destination(page: third, title: "Weather", vault: root)) == nil)
    let map = KnowledgeConnections.matches(for: note, title: "Lecture", body: result,
                                           in: root, notes: updated.notes, ideas: hits)
    precondition(map.filter { $0.isIdea && $0.isSaved }.count == 2)
    app.openNote(note)
    let generated = MarkdownBlock.parse(app.text).first { $0.generatedReference == "[[Lab]]" }!
    precondition(app.pageForReference(generated, from: note)?.url == other)
    app.removeGeneratedLink(generated, from: note, to: other, undo: nil)
    precondition(app.text.contains("[[Weather]]") && !app.text.contains("[[Lab]]") && app.text.hasPrefix(header))
    let afterRemove = app.text
    app.removeGeneratedLink(generated, from: note, to: other, undo: nil)
    precondition(afterRemove == app.text)
    let edited = MarkdownBlock.parse("> Same idea · [[Lab]] I wrote this").first!
    precondition(edited.generatedReference == nil && app.pageForReference(edited, from: note) == nil)
    app.changeText(header)
    precondition(app.save())
    precondition(app.dismissedLinks(for: note).contains(other))
    await app.classFinished(note: note, sessionID: doc.id)
    try await Task.sleep(for: .milliseconds(240))
    precondition(app.text == header)
    let original = hits.first { $0.page.url == other }!
    doc.script = "A changed document."
    try store.save(doc)
    precondition(!original.evidenceIsCurrent(from: note))
    precondition((try? source.destination(page: note, title: "Lecture", vault: root)) == nil)
    app.resetConnections(for: note)
    try "# Externally changed".write(to: note, atomically: true, encoding: .utf8)
    await app.classFinished(note: note, sessionID: doc.id)
    let disk = try NoteFiles.read(note, in: root).0
    precondition(disk == "# Externally changed")
    // The student kept writing further down the page when the class ended.
    let liveNote = try NoteFiles.create(root, in: root, name: "Working", text: header + lesson + "\r\n\r\nMy last line")
    let live = NotesSession(modelResources: URL(fileURLWithPath: CommandLine.arguments[1]))
    live.openVault(root, remember: false)
    while live.isIndexing { try await Task.sleep(for: .milliseconds(35)) }
    live.openNote(liveNote)
    let originalText = live.text
    live.hasActiveParagraph = true
    let activeOffset = (originalText as NSString).range(of: "My last line").location
    live.editingLineOffset = activeOffset
    // The earlier recording also contains the sentence verbatim.
    live.dismissConnection(note, for: liveNote)
    live.connectTopics(manual: true)
    for _ in 0..<200 {
      if live.text.contains("[[Lab]]") { break }
      try await Task.sleep(for: .milliseconds(55))
    }
    precondition(live.text.hasPrefix(originalText) && live.text.contains("[[Lab]]") &&
                 (live.text as NSString).range(of: "My last line").location == activeOffset, live.text + " " + live.linkStatus)
    let template = QuickClassPage(subject: "Geometry")
    precondition(MarkdownBlock.ideaBlocks(in: MarkdownBlock.parse(template.markdown)).isEmpty)
    print("Two class links across a note switch, recorded evidence, script, CRLF, map, removal and stale data protections passed.")
  }
}
