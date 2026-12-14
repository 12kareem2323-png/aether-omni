import Foundation

@main struct StudyIntentCheck {
  static func main() async throws {
    let origin = URL(string: "https://example.org/science")!
    let cases = [
      ("How are force and acceleration related?", "Force and acceleration are two vectors in mechanics.",
       "The net force on the trolley is equal to mass multiplied by acceleration."),
      ("Compare conductors and insulators.", "Insulators and conductors are useful materials.",
       "Conductors allow charges to move freely whereas insulators restrict movement."),
      ("Why does the wheel slip?", "The wheel can slip on this surface.",
       "The wheel can slip because the surface offers very little grip."),
      ("What causes condensation?", "Condensation is a change of state.",
       "Condensation occurs because a gas cools below its dew point.")
    ]
    for (question, distraction, passage) in cases {
      let text = [question, "Total cost equals price multiplied by quantity.", distraction, passage].joined(separator: "\n")
      let page = ResearchReading.Input(url: origin, title: "Workshop", text: text, selection: false, limited: false)
      let reading = try await ResearchReading.read(page, question: question, notebook: nil, engine: nil)
      precondition(reading.quotes.first == passage, "Missing explanation for \(question)")
      precondition(reading.quotes.allSatisfy { text.contains($0) })
    }
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let (question, distraction, explanation) = cases[0]
    try NoteFiles.create(root, in: root, name: "A definitions", text: distraction)
    try NoteFiles.create(root, in: root, name: "B equation", text: explanation)
    let pages = try NoteFiles.catalog(root).notes
    let worker = VaultSearchWorker()
    _ = try await worker.refresh(root, rebuild: true)
    let search = StudySearch(vault: root, notes: pages, worker: worker, classes: ClassSearch(),
                             notebook: nil, writing: true, recordings: false)
    let results = try await search.retrieve(question)
    precondition(results.first?.excerpt.contains(explanation) == true, "Put formulas ahead of category descriptions")
    precondition(StudyIntent("Formula for area").terms.contains("formula"))
    print("Offline relationship, comparison and cause ranking passed for notes and web pages.")
  }
}
