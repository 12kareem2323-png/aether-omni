import Foundation

@main struct MemoryCheck {
  static func denied(_ action: () throws -> Void) {
    do { try action(); fatalError("An over-budget worker was allowed") }
    catch AssistantFailure.memory {}
    catch { fatalError("Unexpected capacity error \(error)") }
  }

  static func main() async throws {
    let budget = LocalModelBudget()
    denied { _ = try budget.reserve(.speech, editorBytes: nil) }
    denied { _ = try budget.reserve(.tutor, editorBytes: 2_300_000_000) }
    denied { _ = try budget.reserve(.speech, editorBytes: UInt64.max) }
    let tutor = try budget.reserve(.tutor, editorBytes: 420_000_000)
    // Each reservation alone would fit. Together they would not.
    denied { _ = try budget.reserve(.speech, editorBytes: 1_600_000_000) }
    let speech = try budget.reserve(.speech, editorBytes: 420_000_000)
    let appOnly = try budget.sample(tutor, bytes: 810_000_000, editorBytes: 420_000_000)
    precondition(appOnly == 1_230_000_000)
    let both = try budget.sample(speech, bytes: 530_000_000, editorBytes: 420_000_000)
    precondition(both == 1_760_000_000 && budget.running == 2)
    denied { _ = try budget.sample(tutor, bytes: 1_970_000_000, editorBytes: 125_000_000) }
    denied { _ = try budget.sample(tutor, bytes: 810_000_000, editorBytes: 1_660_000_000) }
    denied { _ = try budget.sample(speech, bytes: 2_000_000_000, editorBytes: 350_000_000) }
    budget.release(speech)
    denied { _ = try budget.sample(speech, bytes: 100, editorBytes: 100) }
    let afterStop = try budget.sample(tutor, bytes: 810_000_000, editorBytes: 1_660_000_000)
    precondition(afterStop == 2_470_000_000)
    budget.release(tutor)
    let tickets = await withTaskGroup(of: UUID?.self, returning: [UUID].self) { group in
      for _ in 0..<18 { group.addTask { try? budget.reserve(.tutor, editorBytes: 445_000_000) } }
      var grants = [UUID]()
      for await ticket in group { if let ticket { grants.append(ticket) } }
      return grants
    }
    precondition(tickets.count == 2 && budget.running == tickets.count)
    for ticket in tickets { budget.release(ticket) }
    precondition(budget.running == 0)
    print("Combined worker limits, one editor, start-up races and clean release passed.")
  }
}
