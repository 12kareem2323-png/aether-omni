import Foundation

struct LectureSynopsis: Codable, Sendable {
  let text: String
  let sources: [LectureEvidence]

  static func update(_ document: LectureDocument, in files: LectureFiles, engine: AssistantEngine = .shared) async throws -> LectureDocument {
    var generated: LectureSynopsis?
    var issue: String?
    do {
      generated = try await generate(points: document.points, engine: engine)
    } catch is CancellationError { throw CancellationError() }
    catch { issue = error.localizedDescription }
    var latest = try files.load(document.id)
    guard latest.points == document.points else { return latest }
    latest.synopsis = generated
    latest.summaryIssue = issue
    try files.save(latest)
    return latest
  }

  // Allocate space for every available source, even when a recording and a manual note are long.
  static func generate(points: [LecturePoint], engine: AssistantEngine = .shared) async throws -> LectureSynopsis? {
    var ordered: [LectureEvidence] = []
    func include(_ value: LecturePoint?) {
      guard let evidence = value?.source, !ordered.contains(where: { $0.id == evidence.id }) else { return }
      ordered.append(evidence)
    }
    // Reserve both the main subject and the late commitments before dividing the model's
    // small context evenly between distinct passages. Preserve manual notes and scripts.
    let primary = ["V", "S", "N"].first { prefix in points.contains { $0.id.hasPrefix(prefix) } }
    let primaryPoints = points.filter { primary.map($0.id.hasPrefix) ?? false }
    let accounts = primaryPoints.filter { $0.topic == .account }
    if !accounts.isEmpty { include(accounts[accounts.count / 2]) }
    include(primaryPoints.last { $0.topic == .action })
    include(primaryPoints.last { $0.topic == .expectation })
    for source in ["N", "S", "V"] where !ordered.contains(where: { $0.id.hasPrefix(source) }) {
      include(points.first { $0.id.hasPrefix(source) })
    }
    for candidate in [accounts.first, accounts.last] where ordered.count < 7 { include(candidate) }
    guard !ordered.isEmpty else { return nil }
    let perSource = 960 / ordered.count
    var inputs: [String] = []
    var sources: [LectureEvidence] = []
    for evidence in ordered {
      var bytes = evidence.text.utf8.prefix(perSource)
      while !bytes.isEmpty, String(bytes: bytes, encoding: .utf8) == nil { bytes = bytes.dropLast() }
      guard let passage = String(bytes: bytes, encoding: .utf8), !passage.isEmpty else { continue }
      inputs.append("[\(evidence.id)] \(passage)")
      sources.append(.init(id: evidence.id, label: evidence.label, text: passage, seconds: evidence.seconds))
    }
    let times = points.compactMap { $0.source.seconds }
    if let earliest = times.min(), let latest = times.max(), latest - earliest >= 20 * 60 {
      // On longer lectures use the model to choose supporting excerpts. Rendering validated
      // source sentences prevents the model combining a value with the wrong experiment.
      let prompt = "Choose one passage that adds important information to the first two. Reply with its bracketed passage ID."
      let ranking = try await engine.answer(AssistantContext(note: inputs.joined(separator: "\n"), question: prompt))
      var extracts = Array(sources.prefix(2))
      if let supporting = sources.dropFirst(2).first(where: { ranking.text.contains("[\($0.id)]") }) {
        extracts.append(supporting)
      } else if let note = sources.first(where: { $0.id.hasPrefix("N") && !extracts.contains($0) }) {
        extracts.append(note)
      }
      return LectureSynopsis(text: extracts.map(\.text).joined(separator: " "), sources: extracts)
    }
    let request = "Summarize these class and student notes together in two short sentences. Use only the supplied facts. Keep stated numbers and units. Omit missing facts."
    let result = try await engine.answer(AssistantContext(note: inputs.joined(separator: "\n"), question: request))
    return LectureSynopsis(text: result.text, sources: sources)
  }
}
