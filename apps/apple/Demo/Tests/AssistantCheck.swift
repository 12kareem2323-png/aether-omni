import Foundation

/// Run with a staged LocalAssistant folder. All inputs are synthetic.
@main
struct AssistantCheck {
  static func main() async throws {
    let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let engine = AssistantEngine(package: directory)
    let note = "Sample Marble reached 27 degrees after six minutes. The control remained at 19 degrees.\nThe log was signed by Mira."
    let question = "How long did Sample Marble take to reach 27 degrees?"
    let long = String(repeating: "An earlier observation mentioned a paper lantern.\n", count: 320) + note
    let excerpt = AssistantContext(note: long, question: question)
    precondition(excerpt.isExcerpt && excerpt.passages.contains("six minutes") && excerpt.passages.utf8.count <= 1_150)
    let unicode = AssistantContext(note: String(repeating: "💡", count: 1_000), question: "What?")
    precondition(unicode.isExcerpt && !unicode.passages.contains("\u{fffd}"))
    let response = try await engine.answer(excerpt)
    guard response.text.lowercased().contains("six") || response.text.contains("6") else {
      fatalError("Unexpected synthetic answer: \(response.text)")
    }
    print("Answer: \(response.text)")
    print("Inference worker sampled peak: \(response.peakModelBytes) bytes")
    print("Concurrent test client + worker sampled peak: \(response.peakCombinedBytes) bytes")
    let summary = try await engine.answer(AssistantContext(note: note, question: ""))
    precondition(!summary.text.isEmpty)
    print("Summary: \(summary.text)")
    print("Summary worker: \(summary.peakModelBytes), client + worker: \(summary.peakCombinedBytes) bytes")
    let inFlight = Task { try await engine.answer(excerpt) }
    try await Task.sleep(for: .milliseconds(100))
    do {
      _ = try await engine.answer(excerpt)
      fatalError("A second inference process was allowed")
    } catch AssistantFailure.busy {}
    inFlight.cancel()
    do {
      _ = try await inFlight.value
      fatalError("Cancelled generation unexpectedly returned")
    } catch is CancellationError {}
    let speculative = Task {
      try await engine.nextWords(before: String(repeating: "Test the beam and record the load. ", count: 25),
                                 paragraph: "We measured the")
    }
    let startLimit = ContinuousClock.now.advanced(by: .seconds(5))
    while !(await engine.runningInBackground) && ContinuousClock.now < startLimit {
      try await Task.sleep(for: .milliseconds(5))
    }
    let started = await engine.runningInBackground
    precondition(started, "Background suggestion did not start")
    let foreground = ContinuousClock.now
    let restarted = try await engine.answer(AssistantContext(note: "The ink is violet.", question: "What colour is the ink?"))
    do {
      _ = try await speculative.value
      fatalError("Background suggestion did not yield")
    } catch AssistantFailure.busy {}
    print("Foreground answer preempted speculative typing and finished in \(foreground.duration(to: .now)).")
    precondition(restarted.text.localizedCaseInsensitiveContains("violet"))
    print("Single-worker gate, cancellation and restart passed.")

    let circuit = try await engine.sketchPlan(subject: "A battery powers a lamp through a closed circuit.")
    let mechanics = try await engine.sketchPlan(subject: "A resultant force changes the acceleration of a mass.")
    precondition(Set(circuit.split(separator: "\n")) == ["battery|Battery", "bulb|Lamp", "link|Closed circuit"])
    precondition(Set(mechanics.split(separator: "\n")) == ["force|Resultant force", "mass|Mass", "motion|Acceleration"])
    let unrelated = "1. Passage: The filament carries current. Reference: Forest canopies. Tall trees receive sunlight."
    let supporting = "2. Passage: The filament carries current. Reference: Closed circuit. A complete path allows current to flow through the lamp."
    let chosen = try await engine.pickReference(examples: unrelated + "\n" + supporting, count: 2)
    let abstained = try await engine.pickReference(examples: unrelated, count: 1)
    precondition(chosen == 2 && abstained == nil)
    print("Grounded circuit and mechanics illustrations and a contextual reference passed.")
  }
}
