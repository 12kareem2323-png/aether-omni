import Foundation

// These small lessons have reviewed equations, SI units and conditions. The
// language model helps find a topic. It never marks a numerical answer.
struct StudyChallenge: Sendable {
  let prompt: String
  let choices: [String]
  let answer: Int
  let hint: String
  let working: String

  init(_ prompt: String, _ choices: [String], _ answer: Int, _ hint: String, _ working: String) {
    self.prompt = prompt
    self.choices = choices
    self.answer = answer
    self.hint = hint
    self.working = working
  }
}

struct Lesson: Sendable {
  let title: String
  let symbol: String
  let formula: String
  let explanation: String
  let example: String
  let variable: String
  let output: String
  let start: Int
  let domain: ClosedRange<Int>
  let reference: String
  let challenges: [StudyChallenge]

  var textbook: URL? {
    URL(string: "https://openstax.org/books/college-physics-2e/pages/" + reference)
  }
}

enum TutorSubject: String, CaseIterable, Sendable, Identifiable {
  case newton, potential, angular, resistance, kinetic, torque, power, waves
  var id: Self { self }

  var lesson: Lesson {
    switch self {
    case .newton:
      Lesson(title: "Newton’s second law", symbol: "arrow.right.circle.fill", formula: "Fₙₑₜ = ma",
        explanation: "A push changes how fast a trolley moves. Add all the forces, including friction, with their directions. For constant mass, the acceleration points along the net force. Double the mass with the same net force and the acceleration halves.",
        example: "A 2 kg trolley accelerates at 3 m/s². It needs a net force of 2 × 3 = 6 N.",
        variable: "Mass (kg)", output: "Acceleration (m/s²) with 6 N", start: 2, domain: 1...12,
        reference: "4-3-newtons-second-law-of-motion-concept-of-a-system",
        challenges: [
          .init("The same net force pushes a heavier trolley. What happens to its acceleration?",
                ["It rises", "It falls", "It stays the same"], 1, "Divide the same force by a bigger mass.",
                "a = Fₙₑₜ ÷ m. A larger mass gives a smaller acceleration for the same net force."),
          .init("A 4 kg trolley accelerates at 2 m/s². What is the net force?",
                ["2 N", "6 N", "8 N"], 2, "Multiply mass by acceleration.", "Fₙₑₜ = 4 × 2 = 8 N."),
          .init("A moving trolley has zero net force. What happens next?",
                ["Constant velocity", "It must stop", "It speeds up"], 0, "Zero acceleration means velocity is unchanged.",
                "With zero net force it keeps the same speed and direction in an inertial frame.")
        ])
    case .potential:
      Lesson(title: "Gravitational potential energy", symbol: "arrow.up.to.line", formula: "ΔEₚ = mgΔh",
        explanation: "Lifting a bag stores energy in the bag–Earth system. Near Earth’s surface, multiply mass in kg by gravitational field strength (about 9.81 N/kg) and vertical height gained in metres. The change is in joules. A drop gives a negative change.",
        example: "Lift a 2 kg bag 3 m. Its gain is 2 × 9.81 × 3 = 58.86 J. A longer ramp to the same height gives the same gain.",
        variable: "Height gained (m)", output: "Energy gained (J) for 2 kg", start: 3, domain: 0...12,
        reference: "7-3-gravitational-potential-energy",
        challenges: [
          .init("Which distance goes into Δh for a bag carried up a ramp?",
                ["Ramp length", "Horizontal distance", "Vertical rise"], 2, "Imagine measuring from the floor with a plumb line.",
                "Use the change in vertical height. The shape of the path does not affect the change in gravitational potential energy."),
          .init("Use g = 10 N/kg. A 3 kg mass rises 2 m. How much energy does it gain?",
                ["60 J", "15 J", "6 J"], 0, "Multiply all three values.", "ΔEₚ = 3 × 10 × 2 = 60 J.")
        ])
    case .angular:
      Lesson(title: "Angular speed", symbol: "arrow.trianglehead.2.clockwise.rotate.90", formula: "ω = 2πf",
        explanation: "Lower-case omega tells you how fast an angle changes. One full turn covers 2π radians. For steady rotation, multiply turns per second (Hz) by 2π to find angular speed in rad/s. For rpm, divide by 60 first.",
        example: "A wheel at 120 rpm makes 2 turns per second. Its angular speed is 2π × 2 = 4π ≈ 12.57 rad/s.",
        variable: "Frequency (Hz)", output: "Angular speed (rad/s)", start: 2, domain: 0...10,
        reference: "6-1-rotation-angle-and-angular-velocity",
        challenges: [
          .init("A wheel makes one turn each second. What is its angular speed?",
                ["2π rad/s", "1 rad/s", "π rad/s"], 0, "How many radians are in one turn?", "One turn is 2π radians, so ω = 2π × 1 = 2π rad/s."),
          .init("A motor turns at 180 rpm. What is its frequency?",
                ["180 Hz", "3 Hz", "60 Hz"], 1, "A minute contains 60 seconds.", "180 turns divided by 60 seconds gives 3 turns per second.")
        ])
    case .resistance:
      Lesson(title: "Ohm’s law", symbol: "bolt.horizontal.circle.fill", formula: "V = IR",
        explanation: "For an ohmic resistor at constant temperature, double the voltage and the current doubles too. V is potential difference in volts, I is current in amperes and R is resistance in ohms. Capital omega (Ω) is the unit symbol for ohms.",
        example: "A 6 Ω resistor carries 2 A. The potential difference across it is 2 × 6 = 12 V.",
        variable: "Resistance (Ω)", output: "Current (A) at 12 V", start: 6, domain: 1...24,
        reference: "20-2-ohms-law-resistance-and-simple-circuits",
        challenges: [
          .init("Resistance doubles at a fixed voltage. What happens to the current?",
                ["It doubles", "It stays the same", "It halves"], 2, "Rearrange to I = V ÷ R.", "With twice the resistance, the same voltage drives half the current."),
          .init("A 3 Ω resistor has 12 V across it. What is the current?",
                ["36 A", "4 A", "9 A"], 1, "Divide the potential difference by resistance.", "I = 12 ÷ 3 = 4 A.")
        ])
    case .kinetic:
      Lesson(title: "Kinetic energy", symbol: "figure.run", formula: "Eₖ = ½mv²",
        explanation: "A moving object carries kinetic energy. For ordinary speeds, use mass in kilograms and speed in metres per second to get joules. Speed is squared, so doubling the speed gives four times as much translational kinetic energy.",
        example: "A 2 kg trolley moves at 3 m/s. Eₖ = ½ × 2 × 3² = 9 J.",
        variable: "Speed (m/s)", output: "Kinetic energy (J) for 2 kg", start: 3, domain: 0...12,
        reference: "7-2-kinetic-energy-and-the-work-energy-theorem",
        challenges: [
          .init("A trolley doubles its speed. How much kinetic energy does it have now?",
                ["Twice as much", "Four times as much", "The same"], 1, "Square the change in speed.", "2² = 4. The mass stays the same."),
          .init("How much kinetic energy does a 4 kg object have at 3 m/s?",
                ["18 J", "12 J", "36 J"], 0, "Square 3, then multiply by half of 4.", "Eₖ = ½ × 4 × 3² = 18 J.")
        ])
    case .torque:
      Lesson(title: "Turning moment", symbol: "wrench.adjustable.fill", formula: "M = Fd⊥",
        explanation: "A force can turn an object about a pivot. Use the perpendicular distance from the pivot to the force’s line of action. Multiplying newtons by metres gives a moment in N·m. Clockwise and anticlockwise moments act in opposite directions.",
        example: "Push a door with 10 N at right angles, 0.8 m from its hinge. The moment is 10 × 0.8 = 8 N·m.",
        variable: "Perpendicular distance (cm)", output: "Moment (N·m) with 10 N", start: 80, domain: 0...100,
        reference: "9-2-the-second-condition-for-equilibrium",
        challenges: [
          .init("Where should you push at right angles to open a door most easily?",
                ["At the hinge", "Halfway along", "At the far edge"], 2, "A larger distance increases the turning effect.",
                "The greatest perpendicular distance gives the greatest moment for the same force."),
          .init("A 5 N force acts with a perpendicular distance of 20 cm. What is the moment?",
                ["1 N·m", "25 N·m", "100 N·m"], 0, "Convert centimetres to metres first.", "20 cm = 0.2 m. M = 5 × 0.2 = 1 N·m.")
        ])
    case .power:
      Lesson(title: "Electrical power", symbol: "lightbulb.fill", formula: "P = VI",
        explanation: "Power is the rate at which energy is transferred. In a steady DC circuit, multiply the potential difference in volts by the current in amperes to find the power in watts. Each watt is one joule per second.",
        example: "A lamp draws 2 A from a 6 V supply. It transfers 6 × 2 = 12 J each second, so its power is 12 W.",
        variable: "Current (A)", output: "Power (W) at 6 V DC", start: 2, domain: 0...10,
        reference: "20-4-electric-power-and-energy",
        challenges: [
          .init("What is one watt equivalent to?", ["One joule", "One joule per second", "One volt"], 1,
                "Power measures a rate.", "One watt means one joule of energy is transferred each second."),
          .init("A 12 V DC lamp draws 0.5 A. Find its power.", ["24 W", "12 W", "6 W"], 2,
                "Take half of twelve.", "P = 12 × 0.5 = 6 W.")
        ])
    case .waves:
      Lesson(title: "Wave speed", symbol: "waveform", formula: "v = fλ",
        explanation: "A repeating wave moves one wavelength during each cycle. Multiply cycles per second (Hz) by wavelength in metres to get speed in m/s. Lambda (λ) is the distance between corresponding points, such as adjacent crests.",
        example: "A wave has frequency 4 Hz and wavelength 2 m. It travels at 4 × 2 = 8 m/s.",
        variable: "Wavelength (m)", output: "Wave speed (m/s) at 4 Hz", start: 2, domain: 1...12,
        reference: "16-9-waves",
        challenges: [
          .init("Which distance is a full wavelength?", ["Crest to next crest", "Crest to next trough", "Height of one crest"], 0,
                "Start and finish at the same point in two adjacent cycles.", "The distance from one crest to the next is one full wavelength."),
          .init("A wave travels at 12 m/s with a wavelength of 3 m. What is its frequency?", ["36 Hz", "9 Hz", "4 Hz"], 2,
                "Divide speed by wavelength.", "f = v ÷ λ = 12 ÷ 3 = 4 Hz.")
        ])
    }
  }

  func output(for step: Int) -> Double {
    let x = Double(min(lesson.domain.upperBound, max(lesson.domain.lowerBound, step)))
    switch self {
    case .newton: return 6 / x
    case .potential: return 2 * 9.81 * x
    case .angular: return 2 * .pi * x
    case .resistance: return 12 / x
    case .kinetic: return x * x
    case .torque: return 10 * x / 100
    case .power: return 6 * x
    case .waves: return 4 * x
    }
  }
}
