import Foundation

@main struct ClaudianCheck {
  static func main() async throws {
    let draft = "---\r\ntitle: hidden\r\n---\r\n# Lab\r\n## Clearance\r\nThe bearing clearance was 0.20 mm.\r\n### Method\r\nWe used a feeler gauge.\r\n## Other\r\nCode ORCHID.\r\n"
    let original = Data(draft.utf8), scope = ClaudianScope(draft)
    let selected = scope.source(section: scope.sections.first { $0.heading == "Clearance" }!.id)
    let context = AssistantContext(note: selected, question: "What was the bearing clearance?")
    precondition(selected.contains("Method") && !selected.contains("ORCHID") && !context.prompt.contains("hidden"))
    precondition(scope.source(section: nil).contains("ORCHID") && scope.source(section: -12).isEmpty)
    if CommandLine.arguments.count == 2 {
      let engine = AssistantEngine(package: URL(fileURLWithPath: CommandLine.arguments[1]))
      let interrupted = Task { try await engine.answer(context) }
      interrupted.cancel()
      do { _ = try await interrupted.value; fatalError("Canceled request produced an answer") }
      catch is CancellationError {}
      let reply = try await engine.answer(context)
      precondition(!reply.text.isEmpty && !reply.text.contains("ORCHID"))
      print("PASS on-device selected-note reply: \(reply.text.prefix(130))")
    }
    precondition(Data(draft.utf8) == original)
    print("PASS realclaudian note and section isolation, source selection, unchanged draft")
  }
}
