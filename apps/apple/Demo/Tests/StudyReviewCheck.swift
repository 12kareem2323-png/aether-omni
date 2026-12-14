import Foundation

@main struct StudyReviewCheck {
  static func main() async throws {
    let sample = "The mass of the trolley was 2.50 kg when measured on the balance."
    let fill = ReviewCard.gap(sample, source: .note, label: "Note")!
    precondition(fill.answer == "2.50" && fill.prompt.contains("____ kg") && fill.matches(" 2.50 "))
    let signed = ReviewCard.gap("The final temperature was −10 °C in the laboratory freezer.", source: .note, label: "Lab")!
    precondition(signed.answer == "−10" && signed.matches("-10") && !signed.matches("10"))
    let quote = "Plants use sunlight to convert carbon dioxide into glucose."
    let plant = ReviewCard.gap(quote, source: .note, label: "Note")!
    precondition(plant.matches(plant.answer.uppercased()) && !plant.matches("a filler"))
    precondition(plant.prompt.replacingOccurrences(of: "____", with: plant.answer) == quote)
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let page = root.appendingPathComponent("Motion.md")
    let text = """
      ---
      title: Private content
      ---
      # Notebook
      Newton’s second law relates the resultant force to mass and acceleration.
      What does Ω stand for?::ohms
      <details><summary>Which force?</summary>The resultant force</details>
      ~~~
      hidden::ignore
      The private example contains 15 kg of apples.
      ~~~
      - [ ] Read six pages of the book.
      > Same idea · [[Another note]]
      """
    try text.write(to: page, atomically: true, encoding: .utf8)
    var lecture = LectureDocument()
    lecture.transcript = [.init(start: 31, text: "In the experiment we measured the temperature of the water at 20 degrees Celsius.")]
    lecture.script = "A longer ramp changes the effort needed to raise the trolley."
    lecture.points = LectureDocument.brief(note: "", script: lecture.script, voice: lecture.transcript)
    let store = LectureFiles(note: page)
    try store.save(lecture)
    let record = try store.file("session.json", for: lecture.id)
    let summary = BriefPreview(lecture, stamp: CatalogFileStamp(record)!)
    let spoken = try summary.destination(summary.sources.first { $0.id.hasPrefix("V") }!, note: page, title: "Motion", vault: root)
    precondition(spoken.seconds == 31 && spoken.lecture == lecture.id && spoken.kind == .recording)
    let prep = QuickClassPage(subject: "Calculations").markdown
    let filtered = LectureDocument.brief(note: prep + "\n~~~\nSubmit the wrong thing by Friday.\n~~~\n> Same idea · [[Another note]]\n- [ ] Read chapter five.",
                                         script: "", voice: [])
    precondition(filtered.count == 1 && filtered.first?.topic == .action && filtered.first?.source.body == "Read chapter five.", String(describing: filtered))
    let cards = try StudyReview.from(page: page, body: text, session: lecture.id, vault: root)
    precondition(cards.filter { $0.source == .card }.count == 2)
    precondition(cards.contains { $0.source == .audio && $0.label.contains("00:31") && $0.answer == "20" })
    precondition(cards.contains { $0.source == .script && $0.label.contains("line 1") })
    precondition(cards.contains { $0.source == .note && $0.context.contains("Newton") })
    precondition(cards.contains { $0.source == .application && $0.choices.contains($0.answer) })
    precondition(!cards.contains { $0.context.lowercased().contains("private") || $0.context.contains("hidden") ||
                                  $0.context.contains("six pages") || $0.context.contains("[[") })
    precondition(Set(cards.map(\.id)).count == cards.count)
    precondition((try? StudyReview.from(page: page, body: text, session: UUID(), vault: root)) == nil)
    precondition(StudyReview.cards(body: QuickClassPage(subject: "Study").markdown, points: []).isEmpty)
    precondition(StudyReview.requested("Quiz me!") && StudyReview.requested("Test me on this class"))
    precondition(TutorRoute.explicit("Quiz me") == .review && TutorRoute.explicit("Quiz me on angular speed") == .lesson(.angular))
    var session = StudyReview([fill, plant])
    session.mark(known: false)
    session.mark(known: true)
    precondition(session.current == nil && session.retry == [fill] && session.learned == 1)
    session.repeatMissed()
    precondition(session.current == fill && session.retry.isEmpty && session.position == 0)
    let start = Date(timeIntervalSince1970: 1_000_000)
    var log = ReviewProgress(vault: root, page: page)
    log.mark(plant, known: false, at: start)
    log.mark(fill, known: true, at: start)
    let src = String(decoding: log.encoded!, as: UTF8.self)
    precondition(!src.contains("trolley") && !src.contains("glucose") && !src.contains("Motion.md"))
    let replay = ReviewProgress(vault: root, page: page, data: log.encoded)
    precondition(replay.ordered([fill, plant, signed], at: start) == [plant, signed, fill])
    precondition(replay.ordered([fill, plant, signed], at: start.addingTimeInterval(90_000)) == [plant, fill, signed])
    let other = ReviewProgress(vault: root, page: root.appendingPathComponent("Other.md"), data: log.encoded)
    precondition(other.ordered([fill, plant, signed], at: start) == [fill, plant, signed])
    let original = try String(contentsOf: page, encoding: .utf8)
    precondition(original == text)
    print("Practice questions, SI gaps, student cards, script and speech, challenge links, retries and private progress passed.")
  }
}
