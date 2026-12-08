import Foundation

/// Arguments: staged LocalAssistant folder and synthetic 16 kHz mono WAV fixture.
@main
struct LectureCheck {
  @MainActor final class ReminderProbe: LectureReminderWriting {
    var items: [LecturePoint] = []
    func save(_ point: LecturePoint, note: URL, session: UUID) async throws -> String {
      items.append(point)
      return UUID().uuidString
    }
  }

  @MainActor static func main() async throws {
    let package = URL(fileURLWithPath: CommandLine.arguments[1])
    let fixture = URL(fileURLWithPath: CommandLine.arguments[2])
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let note = root.appendingPathComponent("Test lecture.md")
    let files = LectureFiles(note: note)
    let body = "The group used a steel sample.\n- [ ] Read page six before Friday."
    try Data(body.utf8).write(to: note)
    var session = LectureDocument()
    session.script = "The report must include the sample temperature."
    try files.save(session)
    let audio = try files.file("audio.wav", for: session.id)
    try FileManager.default.copyItem(at: fixture, to: audio)
    let voice = try await LectureTranscriber.read(audio, package: package) { _ in }
    let transcript = voice.map(\.text).joined(separator: " ")
    print("Offline English synthetic speech:", transcript)
    precondition(transcript.localizedCaseInsensitiveContains("water"))
    precondition(voice.allSatisfy { $0.start >= 0 })
    session.transcript = voice
    session.noteSnapshot = body
    session.points = LectureDocument.brief(note: body, script: session.script, voice: voice)
    try files.save(session)
    let generated = try await LectureSynopsis.update(session, in: files, engine: AssistantEngine(package: package))
    let summary = generated.synopsis!
    precondition(summary.sources.contains(where: { $0.id.hasPrefix("V") })
      && summary.sources.contains(where: { $0.id.hasPrefix("N") }) && summary.sources.contains(where: { $0.id.hasPrefix("S") }))
    // Stone and steel, or water and its temperature, must never acquire each other's
    // properties when a model suggests a plausible sentence or an unknown source ID.
    func verifyAttribution(_ recap: LectureSynopsis) {
      let bullets = recap.text.components(separatedBy: "\n")
      precondition(bullets.count == recap.sources.count)
      for (bullet, source) in zip(bullets, recap.sources) {
        precondition(bullet == "• " + source.label + " — " + source.text)
        precondition(session.points.contains { $0.source == source })
      }
    }
    verifyAttribution(summary)
    let misleading = LectureSynopsis.shortExcerpts(session.points.map(\.source),
      ranking: "[V999.99] The steel was heated to 20 degrees. [N1.1]")
    verifyAttribution(misleading)
    precondition(!misleading.text.contains("steel was heated") && misleading.sources.contains { $0.text.contains("steel sample") })
    print("Generated lecture summary:", summary.text)
    let fallback = try await LectureSynopsis.update(session, in: files, engine: AssistantEngine(package: nil))
    precondition(fallback.synopsis == nil && fallback.summaryIssue != nil && !fallback.points.isEmpty)
    let read = try files.load(session.id)
    precondition(LectureTopic.allCases.allSatisfy { topic in read.points.contains(where: { $0.topic == topic }) })
    precondition(read.points.contains(where: { $0.source.seconds != nil }))
    let journalIDs = try files.list()
    precondition(journalIDs == [session.id])
    let markdown = try String(contentsOf: files.file("Brief.md", for: session.id), encoding: .utf8)
    precondition(markdown.contains("Recording ·") && markdown.contains("Script ·") && markdown.contains("Note ·"))
    let action = read.points.first { $0.topic == .action }!
    let writer = ReminderProbe()
    let withReminder = try await LectureReminderAction.add(action, to: session.id, files: files, writer: writer)
    _ = try await LectureReminderAction.add(action, to: session.id, files: files, writer: writer)
    precondition(withReminder.reminderIDs.count == 1 && writer.items.count == 1)
    do {
      _ = try await LectureReminderAction.add(read.points.first { $0.topic == .account }!, to: session.id, files: files, writer: writer)
      fatalError("A non-action was sent to Reminders")
    } catch LectureError.reminders {}
    let check = root.appendingPathComponent("Alias.md")
    let unsafe = check.deletingPathExtension().appendingPathExtension("assets")
    try FileManager.default.createSymbolicLink(at: unsafe, withDestinationURL: root)
    do {
      try LectureFiles(note: check).save(session)
      fatalError("An indirect asset directory was accepted")
    } catch let error as CocoaError { precondition(error.code == .fileWriteNoPermission) }
    print("Source provenance, persisted brief, session reload, reminder deduplication and linked-directory checks passed.")
  }
}
