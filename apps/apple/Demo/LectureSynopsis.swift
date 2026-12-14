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
      sources.append(evidence)
    }
    let times = points.compactMap { $0.source.seconds }
    if let earliest = times.min(), let latest = times.max(), latest - earliest >= 20 * 60 {
      // On longer lectures use the model to choose supporting excerpts. Rendering validated
      // source sentences prevents the model combining a value with the wrong experiment.
      var extracts = Array(sources.prefix(2))
      if inputs.count > 2 {
        let pick = try await engine.preferredExcerpt(Array(inputs.dropFirst(2)), question: "Choose an additional class topic or important instruction.")
        extracts.append(sources[pick + 2])
      } else if let note = sources.first(where: { $0.id.hasPrefix("N") && !extracts.contains($0) }) {
        extracts.append(note)
      }
      return LectureSynopsis(text: extracts.map(\.text).joined(separator: " "), sources: extracts)
    }
    // Ask the small model to choose between accounts. A due date should not
    // replace the subject of the lecture just because it contains a keyword.
    let accountsByID = Set(points.filter { $0.topic == .account }.map(\.id))
    let relevant = sources.indices.filter { accountsByID.contains(sources[$0].id) }
    let choices = relevant.isEmpty ? Array(sources.indices) : relevant
    let pick = try await engine.preferredExcerpt(choices.map { inputs[$0] }, question: "Which passage best captures what was measured or explained in class?")
    let selected = choices[pick]
    return shortExcerpts(sources, ranking: "[\(sources[selected].id)]" + relevant.map { "[\(sources[$0].id)]" }.joined())
  }

  /// Keep each claim attached to the speaker or writer who supplied it. Model-generated
  /// wording cannot be reliably checked for swapped subjects, quantities or units.
  static func shortExcerpts(_ candidates: [LectureEvidence], ranking: String) -> LectureSynopsis {
    let ids = ranking.matches(of: /\[([VSN][0-9]+\.[0-9]+)\]/).map { String($0.output.1) }
    let ranked = ids.compactMap { id in candidates.first { $0.id == id } } + candidates
    var selected: [LectureEvidence] = []
    for prefix in ["V", "S", "N"] {
      if let source = ranked.first(where: { $0.id.hasPrefix(prefix) }) { selected.append(source) }
    }
    if selected.count == 1, let extra = ranked.first(where: { $0.id != selected[0].id }) {
      selected.append(extra)
    }
    let text = selected.map { "• " + $0.label + " — " + $0.text }.joined(separator: "\n")
    return LectureSynopsis(text: text, sources: selected)
  }
}
