import Foundation

@main struct TutorCheck {
  @MainActor static func main() async throws {
    for question in ["A short question to check understanding would be, \"What happens next?\"",
                     "Quick check: What happens next?", "“What happens next?”", "What happens next?"] {
      let split = TutorTurn.separate("One value is 9.81. " + question)
      precondition(split.answer == "One value is 9.81." && split.check == "What happens next?", String(describing: split))
    }
    let compare = "Which idea connects these two passages?"
    let generic = "What is the main idea of the two passages?"
    precondition(TutorTurn.practiceCheck(generic, prompt: compare, previous: nil).contains("first passage"))
    let specific = "What do the leaves make from sunlight?"
    precondition(TutorTurn.practiceCheck(specific, prompt: compare, previous: nil) == specific)
    let clarification = TutorTurn.separate("Which wheel do you mean?")
    precondition(clarification.answer.isEmpty && clarification.check == "Which wheel do you mean?")
    let paragraph = "📝 A formula. Use F = ma for constant mass."
    let picked = (paragraph as NSString).range(of: "F = ma")
    let selection = TutorRequest.selection(picked, in: paragraph)!
    precondition(selection.selectedPassage == "F = ma" && selection.comparison == nil)
    let selectedTopic = await TutorRoute.route(selection.prompt, context: selection.selectedPassage!)
    precondition(selectedTopic == .lesson(.newton))
    precondition(TutorRequest.selection(NSRange(location: 0, length: 1), in: paragraph) == nil)
    precondition(TutorRequest.selection(NSRange(location: 2, length: 1), in: paragraph) == nil)
    precondition(TutorRequest.selection(NSRange(location: NSNotFound, length: 1), in: paragraph) == nil)
    let assets = URL(fileURLWithPath: CommandLine.arguments[1])
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let model = SemanticNotebook(vault: root, resources: assets, cacheRoot: nil)
    let app = NotesSession(modelResources: assets)
    let cases: [(String, TutorRoute)] = [
      ("Why is the second Newton’s law useful?", .lesson(.newton)),
      ("Explain Newton’s second law", .lesson(.newton)),
      ("What is gravitational potential energy law?", .lesson(.potential)),
      ("omega law", .chooseOmega), ("What is ω?", .lesson(.angular)), ("Ω in a circuit", .lesson(.resistance)),
      ("What is Ohm’s law?", .lesson(.resistance)), ("How do you write a conclusion?", .writing),
      ("How do I calculate turning moment?", .lesson(.torque)), ("v = fλ", .lesson(.waves))
    ]
    for (q, route) in cases {
      let actual = await TutorRoute.route(q, local: model)
      precondition(actual == route, q)
    }
    precondition(WorkspaceCommand.ranked("what is omega law?", in: app).first == .tutor("what is omega law?"))
    precondition(WorkspaceCommand.ranked("ask How does a wheel rotate?", in: app).first == .tutor("How does a wheel rotate?"))
    precondition(WorkspaceCommand.ranked("theme", in: app).first == .themed)
    precondition(WorkspaceCommand.ranked("theme koi", in: app).first == .applyTheme(.koi))
    precondition(WorkspaceCommand.ranked("copper dusk", in: app).first == .applyTheme(.dusk))
    precondition(WorkspaceCommand.ranked("theme", in: app).filter { if case .applyTheme = $0 { return true }; return false }.count == NoteTheme.allCases.count)
    precondition(WorkspaceCommand.ranked("find rust", in: app).first == .find("rust"))
    let fallback = await TutorRoute.route("What did they decide about the soup?", local: model)
    precondition(fallback == .ask)
    let natural = await TutorRoute.route("Why is a heavy trolley harder to accelerate than a light trolley with the same push?", local: model)
    print("Model question route \(natural)")
    precondition(natural == .lesson(.newton))
    let explain = await TutorRoute.route("What is this for?", context: "# Speed\nAngular velocity is measured in radians per second.", local: model)
    precondition(explain == .lesson(.angular))
    for topic in TutorSubject.allCases {
      let lesson = topic.lesson
      precondition(lesson.textbook?.host == "openstax.org" && lesson.challenges.count > 1)
      for challenge in lesson.challenges { precondition(challenge.choices.indices.contains(challenge.answer)) }
      for point in lesson.domain { precondition(topic.output(for: point).isFinite) }
    }
    precondition(TutorSubject.newton.output(for: 2) == 3)
    precondition(abs(TutorSubject.potential.output(for: 3) - 58.86) < 0.001)
    precondition(abs(TutorSubject.angular.output(for: 2) - 4 * .pi) < 0.001)
    precondition(TutorSubject.resistance.output(for: 6) == 2)
    precondition(TutorSubject.kinetic.output(for: 3) == 9)
    precondition(TutorSubject.torque.output(for: 80) == 8)
    precondition(TutorSubject.power.output(for: 2) == 12)
    precondition(TutorSubject.waves.output(for: 2) == 8)
    let context = "Light from the sun supplies energy to the plant. Photosynthesis in the leaves uses that energy to make sugar from carbon dioxide and water."
    let mismatch = try await TutorStudyNotes.missingTopic(question: "How much force does this take?", context: context, notebook: model)
    let grounded = try await TutorStudyNotes.missingTopic(question: "How does vegetation get sunlight?", context: context, notebook: model)
    precondition(mismatch && !grounded)
    let reply = try await TutorTurn.make(question: "What supplies energy to the plant?", context: context, previous: nil,
                                          grounded: true, engine: AssistantEngine(package: assets))
    print("Tutor response to synthetic lesson \(reply.answer) · \(reply.check)")
    precondition(!reply.answer.contains("Student:") && !reply.answer.contains("Answer:") && !reply.answer.contains("?"))
    precondition(!reply.excerpts.isEmpty && reply.fromModel && reply.check.hasSuffix("?"))
    precondition(reply.answer.localizedCaseInsensitiveContains("sun") || reply.answer.localizedCaseInsensitiveContains("light"))
    let followUp = try await TutorTurn.make(question: "I think the answer is light from the sun.", context: context,
                                            previous: reply, grounded: true, engine: AssistantEngine(package: assets))
    precondition(followUp.fromModel && followUp.check.hasSuffix("?") && !followUp.excerpts.contains("I think"))
    print("Tutor follow-up \(followUp.answer) · \(followUp.check)")
    print("Tutor lessons, keyboard commands, source handling, SI calculations and Qwen3 offline follow-up passed.")
  }
}
