import Foundation

@main struct StudyFlowCheck {
  static func numeric(_ step: TutorStep, _ expected: Double, topic: TutorSubject = .newton) -> LessonCalculation {
    guard step.route == .lesson(topic), let example = step.calculation, case .solved(let answer) = example.answer else {
      fatalError("A numerical question reached the language model: \(step)")
    }
    precondition(abs(answer.value - expected) < 1e-8 && step.guidance == nil, "\(answer)")
    return example
  }

  static func main() async {
    let link = await TutorStep.next("Which idea connects these two passages?", comparing: true)
    precondition(link.route == .ask && link.calculation == nil)
    let question = "What acceleration does 12 N give a 4 kg trolley?"
    for comparing in [false, true] {
      let first = await TutorStep.next(question, previousRoute: .ask, hasAnswer: true, comparing: comparing)
      let cart = numeric(first, 3)
      let next = await TutorStep.next("What if the mass was 8 kg?", current: cart, previousRoute: first.route, comparing: comparing)
      let heavier = numeric(next, 1.5)
      precondition(next.previous == "a = 3 m/s²" && heavier.fields[.force] == "12")
      let natural = await TutorStep.next("What happens if I halve the mass?", current: heavier, previousRoute: next.route, comparing: comparing)
      precondition(numeric(natural, 3).fields == cart.fields && natural.previous == "a = 1.5 m/s²")
      for invalid in ["What if the mass was 8?", "Double it", "What if the mass is 8 N?", "Try -9 kilograms",
                      "What if the mass was 1/2 kg?", "Try 4 inches", "8", "Change mass to 8 kg and voltage to 6 V"] {
        let checked = await TutorStep.next(invalid, current: cart, previousRoute: next.route, comparing: comparing)
        precondition(checked.route == first.route && checked.calculation == cart && checked.guidance != nil, invalid)
      }
      let different = await TutorStep.next("What is the GPE of 2 kilograms lifted 3 metres?", current: cart,
                                           previousRoute: first.route, comparing: comparing)
      let raised = numeric(different, 58.86, topic: .potential)
      let lower = await TutorStep.next("Change the height to 50 centimetres", current: raised,
                                      previousRoute: different.route, comparing: comparing)
      precondition(numeric(lower, 9.81, topic: .potential).fields[.height] == "0.5")
    }
    let fromCoach = await TutorStep.next("What acceleration does 12 newtons give a 4 kilogram trolley?", previousRoute: .writing)
    let carton = numeric(fromCoach, 3)
    let aside = await TutorStep.next("Why does the direction matter?", current: carton, previousRoute: fromCoach.route)
    precondition(aside.route == .ask)
    let excerpt = "The trolley has a mass of 2 kg and a net force of 6 N."
    let reading = await TutorStep.next("Explain this", selection: excerpt, context: excerpt)
    precondition(numeric(reading, 3).fields[.force] == "6")
    let initialQuiz = await TutorStep.next("Quiz me", current: carton)
    precondition(initialQuiz.route == .review)
    let localOnly = await TutorStep.next("Quiz me", hasAnswer: true, comparing: true)
    precondition(localOnly.route == .review)
    let pair = PassagePair(firstTitle: "Lift", first: "The mass rises through a height of 6 m.",
                           secondTitle: "Travel", second: "A crate is raised to a height of 9 m.")
    let cards = pair.cards()
    precondition(cards.count == 3 && cards[0].answer == pair.context && !cards[0].isGap)
    precondition(cards[1].label == "Lift" && cards[1].answer == "6")
    precondition(cards[2].label == "Travel" && cards[2].answer == "9")
    let linked = PassagePair(firstTitle: "Dynamics after class",
      first: "If the same push acts on a more massive cart, it accelerates less quickly.",
      secondTitle: "Trolley test", second: "A heavier trolley gains speed more slowly when the push stays the same.")
    let gaps = linked.cards().dropFirst()
    precondition(gaps.map(\.answer) == ["accelerates", "speed"], String(describing: gaps.map(\.answer)))
    precondition(gaps.allSatisfy { !$0.label.localizedCaseInsensitiveContains($0.answer) })
    let visibleAnswer = ReviewCard.gap("The container started at 20 degrees in the laboratory.",
                                        source: .note, label: "20 degrees")
    precondition(visibleAnswer?.answer != "20")
    let quiz = await TutorStep.next("Quiz these passages", current: carton, hasAnswer: true, comparing: true)
    precondition(quiz.route == .review)
    print("PASS mind map and selection calculator routing, follow-ups, named units, new topics and unclear changes")
  }
}
