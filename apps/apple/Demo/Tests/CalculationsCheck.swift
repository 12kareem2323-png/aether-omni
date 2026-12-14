import Foundation

@main struct CalculationsCheck {
  static func main() {
    typealias Q = LessonCalculation.Quantity
    let cases: [(TutorSubject, String, Q, Double)] = [
      (.newton, "12 newtons on a 4 kilogram trolley", .acceleration, 3),
      (.newton, "2 kilogrammes at 3 metres per second squared", .force, 6),
      (.angular, "Angular speed at 120 revolutions per minute", .angular, 4 * .pi),
      (.torque, "5 newtons at 20 centimetres", .moment, 1),
      (.kinetic, "4 kilograms travelling at 3 meters per second", .energy, 18),
      (.newton, "A 4 kg trolley is acted on by a resultant force of 12 N.", .acceleration, 3),
      (.newton, "m = 250 g, a = −2.5 m/s²", .force, -0.625),
      (.newton, "Resultant force 12N, acceleration 1.2 m/s^2", .mass, 10),
      (.potential, "A mass of 2 kg rises 3 m", .energy, 58.86),
      (.potential, "g = 10 N/kg. A 3 kg mass rises 2 m.", .energy, 60),
      (.potential, "A 12 kg object changes height by -50 cm.", .energy, -58.86),
      (.angular, "Speed of a wheel at 120 rpm", .angular, 4 * .pi),
      (.angular, "A wheel turns at 3.14159265359 rad/s", .frequency, 0.5),
      (.resistance, "12 V across a 6 Ω resistor", .current, 2),
      (.resistance, "Current 100 mA, voltage 24 V", .resistance, 240),
      (.resistance, "1.2 kΩ with 5 mA", .voltage, 6),
      (.kinetic, "4 kg travelling at 3 m/s", .energy, 18),
      (.kinetic, "4 kg has 18 J", .speed, 3),
      (.torque, "5 N with perpendicular distance 20 cm", .moment, 1),
      (.torque, "2 N·m from a force of 10 N", .distance, 0.2),
      (.power, "A 0.5 A lamp at 12 V", .power, 6),
      (.power, "1 mW from 2 V", .current, 0.0005),
      (.power, "1 MW from 2 V", .current, 500000),
      (.waves, "4 Hz and wavelength 2 m", .speed, 8),
      (.waves, "Speed 12 m/s at 4 Hz", .wavelength, 3),
      (.waves, "10 m/s with wavelength 25000 mm", .frequency, 0.4)
    ]
    for (topic, text, quantity, expected) in cases {
      let calculation = LessonCalculation(topic, question: text)
      precondition(calculation.fromQuestion && calculation.unknown == quantity, text)
      guard case .solved(let answer) = calculation.answer else { fatalError(text) }
      precondition(abs(answer.value - expected) < 1e-8 && answer.result.hasSuffix(quantity.unit), "\(text) \(answer)")
      precondition(calculation.markdown(for: answer).contains(answer.text))
      for quantity in calculation.given {
        guard let experiment = LessonCalculation.Experiment(calculation, varying: quantity) else { fatalError(text) }
        precondition(experiment.variable == quantity && experiment.original == calculation && experiment.points.count >= 2)
        var last: Double?
        for point in experiment.points {
          guard let x = Double(point.calculation.fields[quantity]!) else { fatalError(text) }
          if let last { precondition(x > last) }
          last = x
          precondition(point.result.value.isFinite && point.calculation.answer == .solved(point.result))
          for fixed in calculation.given where quantity != fixed {
            precondition(point.calculation.fields[fixed] == calculation.fields[fixed])
          }
        }
      }
      if let hint = calculation.suggestedFollowUp {
        guard let next = calculation.revising(hint), case .solved = next.answer else { fatalError(hint) }
        precondition(calculation.unknown == next.unknown && calculation.fields != next.fields)
      }
    }
    precondition(TutorRoute.explicit("What acceleration does 12 N give a 4 kg trolley?") == .lesson(.newton))
    precondition(TutorRoute.explicit("Find the current with 12 V and 4 Ω.") == .lesson(.resistance))
    for sample in ["6 N, 6 N, 2 kg", "12 N with 1,500 kg", "12 N with 2e-3 kg", "12 N 2 kg 1 V",
                   "6 N and 250mg", "12 N for -4 kg", "6 N for 1/2 kg", "6 N and 0 kg"] {
      precondition(!LessonCalculation(.newton, question: sample).fromQuestion, sample)
    }
    var draft = LessonCalculation(.newton)
    draft.unknown = .acceleration
    draft.update(.force, text: "10")
    draft.update(.mass, text: "6")
    guard case .solved(let answer) = draft.answer else { fatalError("unsolved") }
    precondition(answer.result == "a ≈ 1.66667 m/s²", answer.result)
    for raw in ["0", "-2", "n/a", "1e38", "1e-24", "nan", "inf", "1,2", "∞"] {
      draft.update(.mass, text: raw)
      precondition(draft.answer == .invalid(.mass), raw)
    }
    let trolley = LessonCalculation(.newton, question: "What acceleration does 12 N give a 4 kg trolley?")
    let rearranged = trolley.solving(for: .force)
    guard case .solved(let net) = rearranged.answer else { fatalError("rearrange for net force") }
    precondition(net.value == 12 && rearranged.fields[.force] == nil && rearranged.fields[.acceleration] == "3")
    var modified = rearranged
    modified.update(.mass, text: "5")
    let back = modified.solving(for: .acceleration)
    precondition(back.fields[.force] == "15" && back.fields[.mass] == "5" && back.fields[.acceleration] == nil)
    let chart = LessonCalculation.Experiment(trolley)!
    precondition(chart.variable == .mass && chart.points[chart.origin].result.value == 3)
    precondition(chart.points.first?.result.value == 6 && chart.points.last?.result.value == 1.5)
    let next = trolley.revising("What if the mass was 8 kg?")!
    guard case .solved(let changed) = next.answer else { fatalError("follow-up") }
    precondition(changed.value == 1.5 && next.fields[.force] == "12")
    for words in ["Double the mass", "What happens if I double the mass?", "What if the mass doubled?",
                  "What if the mass was doubled?", "What if the mass doubles?", "Change the mass to 8 kilograms"] {
      precondition(trolley.revising(words)?.fields[.mass] == "8", words)
    }
    precondition(next.revising("Halve the mass")?.fields == trolley.fields)
    precondition(trolley.revising("What if we halve the push?")?.fields[.force] == "6")
    precondition(trolley.revising("Why does the force double?") == nil)
    precondition(trolley.revising("Double the acceleration") == nil)
    precondition(!LessonCalculation(.newton, question: "12 newtons and 2 kilograms per second").fromQuestion)
    let metric = trolley.revising("Try 500 g instead")!
    precondition(metric.conversions[.mass] == "500 g = 0.5 kg" && metric.fields[.mass] == "0.5")
    precondition(metric.revising("set the net force to 6 N")?.fields[.force] == "6")
    for invalid in ["3", "change force to 8 kg", "What if the mass was -8 kg?", "Try 2 kg + 9",
                    "Tell me what 20 kg means", "use 4 kg and 10 N", "Try 1/2 kg", "Use 3 m/s²", "what if 1,000 kg",
                    "Try 4 kg per second", "What if 2 kg for 12 minutes?", "Try 3 kg/min"] {
      precondition(trolley.revising(invalid) == nil, invalid)
    }
    var zero = LessonCalculation(.newton, question: "Mass 2 kg at 0 m/s²")
    precondition(LessonCalculation.Experiment(zero, varying: .acceleration)?.points.first?.result.value == -2)
    zero.update(.mass, text: "bad")
    precondition(LessonCalculation.Experiment(zero) == nil)
    let impossible = LessonCalculation(.resistance, question: "A resistor with 0 Ω and 10 V")
    precondition(impossible.answer == .cannotDivide)
    let variable = LessonCalculation(.torque, question: "5 N and a 20 cm lever arm")
    guard case .solved(let worked) = variable.answer else { fatalError("lever arm") }
    precondition(variable.markdown(for: worked).contains("20 cm = 0.2 m"))
    print("Eight formula tools, \(cases.count) SI examples, live plot, follow-ups, rearranging, unit conversions, ambiguous and invalid input checks passed.")
  }
}
