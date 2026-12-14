import Foundation

@main struct VoiceConcurrentCheck {
  static func main() async throws {
    let package = URL(fileURLWithPath: CommandLine.arguments[1])
    let wav = URL(fileURLWithPath: CommandLine.arguments[2])
    let gate = LocalModelBudget.shared
    precondition(gate.running == 0)
    let engine = AssistantEngine(package: package)
    let context = AssistantContext(note: "Plants absorb light energy from the sun. They use this energy to make sugar in their leaves.",
                                   question: "What supplies energy to the plant?")
    let generating = Task { try await engine.teach(context, grounded: true) }
    defer { generating.cancel() }
    let deadline = ContinuousClock.now.advanced(by: .seconds(5))
    while gate.running == 0 && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    let transcribing = Task { try await LectureTranscriber.read(wav, package: package) { _ in } }
    defer { transcribing.cancel() }
    while gate.running < 2 && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    let overlap = gate.running == 2
    let spoken = try await transcribing.value
    let lesson = try await generating.value
    precondition(overlap && gate.running == 0)
    precondition(!spoken.isEmpty && !lesson.text.isEmpty)
    precondition(lesson.peakCombinedBytes < LocalModelBudget.totalLimit)
    print("Concurrent local tutoring and speech passed. Sampled app and worker peak \(lesson.peakCombinedBytes) bytes.")
  }
}
