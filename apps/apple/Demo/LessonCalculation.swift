import Foundation

/// A small SI calculator alongside the tutor. The language model can route
/// the question, but it never calculates, silently selects a unit or marks work.
/// Each supported relationship has one result and a product of input terms.
struct LessonCalculation: Equatable, Sendable {
  enum Quantity: String, CaseIterable, Sendable {
    case force, mass, acceleration, energy, height, gravity, angular, frequency
    case voltage, current, resistance, speed, moment, distance, power, wavelength

    var label: String {
      switch self {
      case .force: "Force"
      case .mass: "Mass"
      case .acceleration: "Acceleration"
      case .height: "Vertical rise"
      case .energy: "Energy"
      case .gravity: "Field strength"
      case .angular: "Angular speed"
      case .frequency: "Frequency"
      case .voltage: "Voltage"
      case .current: "Current"
      case .resistance: "Resistance"
      case .speed: "Speed"
      case .moment: "Moment"
      case .distance: "Lever arm"
      case .power: "Power"
      case .wavelength: "Wavelength"
      }
    }
    var unit: String {
      switch self {
      case .force: "N"
      case .mass: "kg"
      case .acceleration: "m/s²"
      case .height, .distance, .wavelength: "m"
      case .energy: "J"
      case .gravity: "N/kg"
      case .angular: "rad/s"
      case .frequency: "Hz"
      case .voltage: "V"
      case .current: "A"
      case .resistance: "Ω"
      case .speed: "m/s"
      case .moment: "N·m"
      case .power: "W"
      }
    }
    var symbol: String {
      switch self {
      case .force: "F"
      case .mass: "m"
      case .acceleration: "a"
      case .height: "Δh"
      case .energy: "E"
      case .gravity: "g"
      case .angular: "ω"
      case .frequency: "f"
      case .voltage: "V"
      case .current: "I"
      case .resistance: "R"
      case .speed: "v"
      case .moment: "M"
      case .distance: "d⊥"
      case .wavelength: "λ"
      case .power: "P"
      }
    }
    var spokenNames: [String] {
      var names = [label.lowercased()]
      switch self {
      case .height: names += ["height", "rise"]
      case .distance: names += ["distance", "lever length"]
      case .force: names += ["net force", "resultant force", "push"]
      case .angular: names.append("angular velocity")
      case .gravity: names += ["gravity", "gravitational field strength"]
      case .voltage: names.append("potential difference")
      case .energy: names += ["kinetic energy", "potential energy"]
      default: break
      }
      return names
    }

    func accepts(_ value: Double, subject: TutorSubject) -> Bool {
      guard value.isFinite, abs(value) <= 1e15, value == 0 || abs(value) >= 1e-15 else { return false }
      switch self {
      case .mass, .gravity, .wavelength: return value > 0
      case .energy: return subject == .potential || value >= 0
      case .height, .acceleration, .moment, .force, .voltage, .current, .power: return true
      default: return value >= 0
      }
    }
  }

  struct Working: Equatable, Sendable {
    let equation: String
    let substitution: String
    let result: String
    let value: Double
    var text: String { [equation, substitution, result].joined(separator: "\n") }
  }
  enum Result: Equatable {
    case missing(Quantity), invalid(Quantity), cannotDivide, outOfRange, solved(Working)
  }

  let subject: TutorSubject
  let terms: [Quantity]
  var unknown: Quantity
  var fields: [Quantity: String] = [:]
  private(set) var conversions: [Quantity: String] = [:]
  private(set) var fromQuestion = false
  var given: [Quantity] { terms.filter { $0 != unknown } }

  init(_ subject: TutorSubject, question: String = "") {
    self.subject = subject
    switch subject {
    case .newton: terms = [.force, .mass, .acceleration]
    case .potential: terms = [.energy, .mass, .gravity, .height]
    case .angular: terms = [.angular, .frequency]
    case .resistance: terms = [.voltage, .current, .resistance]
    case .kinetic: terms = [.energy, .mass, .speed]
    case .torque: terms = [.moment, .force, .distance]
    case .power: terms = [.power, .voltage, .current]
    case .waves: terms = [.speed, .frequency, .wavelength]
    }
    unknown = terms[0]
    if subject == .potential { fields[.gravity] = "9.81" }
    // Never repurpose a number from a different paragraph, combine multiple
    // examples, or treat an unrecognised unit as SI. Leave it to the student.
    let samples = Self.quantities(in: question)
    guard !samples.isEmpty else { return }
    var identified: [Quantity: String] = [:]
    var notes: [Quantity: String] = [:]
    for sample in samples {
      guard let entry = terms.first(where: { $0.unit == sample.unit }), identified[entry] == nil,
            entry.accepts(sample.si, subject: subject) else { return }
      let value = Self.display(sample.si, digits: 12)
      identified[entry] = value
      if sample.originalUnit != sample.unit {
        notes[entry] = "\(sample.raw) \(sample.originalUnit) = \(value) \(sample.unit)"
      }
    }
    var combined = fields
    combined.merge(identified) { _, value in value }
    let missing = terms.filter { combined[$0] == nil }
    guard missing.count == 1, let target = missing.first else { return }
    unknown = target
    fields = combined
    conversions = notes
    fromQuestion = true
  }

  private struct Sample {
    let raw: String
    let originalUnit: String
    let si: Double
    let unit: String
  }

  // Negative lookbehind rejects the tail of fractions, exponents, ranges and
  // comma-grouped values. SI symbols are deliberately case sensitive.
  private static let matcher = try? NSRegularExpression(pattern:
    #"(?<![\p{L}\p{N}_.,+\-/–])([+-]?(?:\d+(?:\.\d+)?|\.\d+))\h*(m/s\^?2|m/s²|rad/s|m/s|N/kg|N·m|N m|Nm|kg|g|km|mm|cm|m|N|J|kJ|kHz|Hz|rpm|RPM|mV|V|mA|A|kΩ|Ω|mW|kW|MW|W|(?i:met(?:re|er)s? per second(?: squared)?|newton[- ]met(?:re|er)s?|ohms?|kilogram(?:me)?s?|kilos?|grams?|newtons?|volts?|amperes?|amps?|watts?|joules?|metres?|meters?|centimetres?|centimeters?|millimetres?|millimeters?|hertz|revolutions per minute|radians per second))(?![\p{L}\p{N}_/·^²³]|\h+(?i:per)\b|\h*[/·^])"#)
  private static let namedUnits: [String: String] = {
    let groups = [
      "kg": ["kilogram","kilogramme","kilo"], "g": ["gram"], "N": ["newton"],
      "V": ["volt"], "A": ["amp","ampere"], "W": ["watt"], "J": ["joule"], "Ω": ["ohm"],
      "m": ["metre","meter"], "cm": ["centimetre","centimeter"], "mm": ["millimetre","millimeter"]
    ]
    var names = ["revolutions per minute": "rpm", "radians per second": "rad/s", "hertz": "Hz"]
    for noun in ["metre","metres","meter","meters"] {
      names[noun + " per second squared"] = "m/s²"
      names[noun + " per second"] = "m/s"
      names["newton " + noun] = "N·m"
      names["newton-" + noun] = "N·m"
    }
    for (symbol, words) in groups {
      for word in words { names[word] = symbol; names[word + "s"] = symbol }
    }
    return names
  }()

  private static func quantities(in text: String) -> [Sample] {
    guard let matcher, text.utf8.count <= 1_200, text.contains(where: \.isNumber) else { return [] }
    let string = text.replacingOccurrences(of: "−", with: "-")
    let found = matcher.matches(in: string, range: NSRange(string.startIndex..., in: string))
    var samples: [Sample] = []
    for match in found {
      guard let number = Range(match.range(at: 1), in: string), let unitRange = Range(match.range(at: 2), in: string),
            let value = Double(string[number]), value.isFinite else { return [] }
      let token = String(string[unitRange])
      // A dictated unit name can be title-cased. SI symbols such as MW
      // and mW must keep their exact spelling.
      let canonical = namedUnits[token.lowercased()] ?? token
      let (scale, unit): (Double, String) = switch canonical {
      case "g": (0.001, "kg")
      case "mm": (0.001, "m")
      case "cm": (0.01, "m")
      case "km": (1000, "m")
      case "m/s^2", "m/s2": (1, "m/s²")
      case "ohm", "ohms": (1, "Ω")
      case "kΩ": (1000, "Ω")
      case "kHz": (1000, "Hz")
      case "rpm", "RPM": (1.0 / 60.0, "Hz")
      case "mV": (0.001, "V")
      case "mA": (0.001, "A")
      case "kJ": (1000, "J")
      case "kW": (1000, "W")
      case "mW": (0.001, "W")
      case "MW": (1_000_000, "W")
      case "N m", "Nm": (1, "N·m")
      default: (1, canonical)
      }
      samples.append(Sample(raw: String(string[number]), originalUnit: token, si: value * scale, unit: unit))
    }
    return samples
  }

  static func topic(for text: String) -> TutorSubject? {
    let inputs = quantities(in: text)
    guard !inputs.isEmpty else { return nil }
    let names = Set(inputs.map(\.unit))
    if names.contains("kg") && !names.isDisjoint(with: ["N", "m/s²"]) { return .newton }
    if names.contains("kg") && names.contains("m/s") { return .kinetic }
    if names.contains("Ω") { return .resistance }
    if names.contains("rad/s") || inputs.contains(where: { ["rpm", "revolutions per minute"].contains($0.originalUnit.lowercased()) }) { return .angular }
    if names.contains("W") && !names.isDisjoint(with: ["A","V"]) { return .power }
    if names.contains("Hz") && !names.isDisjoint(with: ["m", "m/s"]) { return .waves }
    if names.contains("N·m") { return .torque }
    return nil
  }

  private static func display(_ x: Double, digits: Int = 6) -> String {
    String(format: "%.*g", locale: Locale(identifier: "en_US_POSIX"), digits, x == 0 ? 0.0 : x)
  }

  /// Continue an existing calculation only if the new request clearly changes
  /// one known value. Never infer a unit or silently change what we solve for.
  func revising(_ request: String) -> Self? {
    guard case .solved = answer, request.utf8.count <= 200 else { return nil }
    let text = request.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "−", with: "-")
    if let scaled = scaling(text) { return scaled }
    let samples = Self.quantities(in: text)
    guard samples.count == 1, let sample = samples.first,
          let input = given.first(where: { $0.unit == sample.unit }),
          input.accepts(sample.si, subject: subject),
          let match = Self.matcher?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
          let range = Range(match.range, in: text)
    else { return nil }
    let before = text[..<range.lowerBound].lowercased().trimmingCharacters(in: .whitespaces)
    let after = text[range.upperBound...].lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    guard ["", "instead", "now", "this time"].contains(after) else { return nil }
    let aliases = input.spokenNames + [input.symbol.lowercased()]
    let simple = ["what if", "what about", "how about", "try", "use", "now try", "now use", "what if it was", "what if it is"]
    let commands = ["what if ", "what about ", "how about ", "set ", "change ", "make ", "try ", "use ", "now ", ""]
    var recognised = simple.contains(before) || (before.isEmpty && after == "instead")
    if !recognised {
      for prefix in commands where before.hasPrefix(prefix) {
        let phrase = String(before.dropFirst(prefix.count))
        let property = phrase.hasPrefix("the ") ? String(phrase.dropFirst(4)) : phrase
        if aliases.contains(where: { alias in
          [" is", " was", " were", " becomes", " to", " =", " of", "="].contains { property == alias + $0 }
        }) { recognised = true; break }
      }
    }
    guard recognised else { return nil }
    var result = self
    let value = Self.display(sample.si, digits: 12)
    result.update(input, text: value)
    if sample.originalUnit != sample.unit {
      result.conversions[input] = "\(sample.raw) \(sample.originalUnit) = \(value) \(sample.unit)"
    }
    result.fromQuestion = true
    return result
  }

  /// Relative changes name the actual input. “Double it” is ambiguous and
  /// asking “why does it double?” must never change any field.
  private func scaling(_ request: String) -> Self? {
    let question = request.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    let starts = ["what would happen if ", "what happens if ", "what if ", "how about ", "now ", "please "]
    let prefix = starts.first(where: { question.hasPrefix($0) }) ?? ""
    let rest = String(question.dropFirst(prefix.count))
    for input in given {
      for name in input.spokenNames {
        for noun in [name, "the " + name] {
          for (verb, past, present, factor) in [("double","doubled","doubles",2.0), ("halve","halved","halves",0.5)] {
            let match = ["\(verb) \(noun)", "i \(verb) \(noun)", "we \(verb) \(noun)", "\(noun) \(present)",
                         "\(noun) \(past)", "\(noun) is \(past)", "\(noun) was \(past)", "\(noun) were \(past)"]
            guard match.contains(rest),
                  let raw = fields[input], let value = Double(raw.trimmingCharacters(in: .whitespaces)),
                  input.accepts(value * factor, subject: subject) else { continue }
            var revised = self
            revised.update(input, text: Self.display(value * factor, digits: 12))
            revised.fromQuestion = true
            return revised
          }
        }
      }
    }
    return nil
  }

  var suggestedFollowUp: String? {
    guard case .solved = answer, let input = defaultVariable,
          let raw = fields[input], let start = Double(raw.trimmingCharacters(in: .whitespaces)) else { return nil }
    let doubled = start == 0 ? 1 : start * 2
    let quantity = Self.display(doubled, digits: 12)
    let prompt = "What if the \(input.label.lowercased()) was \(quantity) \(input.unit)?"
    guard let changed = revising(prompt), case .solved = changed.answer else { return nil }
    return prompt
  }

  private var defaultVariable: Quantity? {
    let preferred: Quantity = switch subject {
    case .newton: .mass
    case .potential: .height
    case .angular: .frequency
    case .resistance: .resistance
    case .kinetic: .speed
    case .torque: .distance
    case .power: .current
    case .waves: .frequency
    }
    return given.contains(preferred) ? preferred : given.first
  }

  /// The graph samples the exact SI calculator, including rearrangements.
  /// Freeze this range while dragging. Keeping the centre point unmodified
  /// means Reset restores the student's original precision and unit notes.
  struct Experiment: Sendable {
    struct Point: Sendable {
      let calculation: LessonCalculation
      let result: Working
    }
    let variable: Quantity
    let points: [Point]
    let origin: Int
    var original: LessonCalculation { points[origin].calculation }
    var range: ClosedRange<Double> { 0...Double(points.count - 1) }

    init?(_ source: LessonCalculation, varying selected: Quantity? = nil) {
      guard case .solved(let originalResult) = source.answer else { return nil }
      let preferred = selected ?? source.defaultVariable
      guard let input = source.given.first(where: { $0 == preferred }) ?? source.given.first,
            let text = source.fields[input],
            let start = Double(text.trimmingCharacters(in: .whitespaces))
      else { return nil }
      variable = input
      let increment = start == 0 ? 0.1 : abs(start) / 20
      let offsets = start < 0 ? -20...10 : -10...20
      var samples = [Point]()
      var baseline = 0
      for n in offsets {
        if n == 0 {
          baseline = samples.count
          samples.append(Point(calculation: source, result: originalResult))
          continue
        }
        var next = source
        next.update(input, text: LessonCalculation.display(start + Double(n) * increment, digits: 12))
        guard case .solved(let result) = next.answer else {
          // Never bridge undefined values with a line on the chart.
          if n > 0 { break }
          samples.removeAll(keepingCapacity: true)
          continue
        }
        samples.append(Point(calculation: next, result: result))
      }
      guard samples.count > 1 else { return nil }
      points = samples
      origin = baseline
    }
  }

  /// Keep the same physical example when solving for a different quantity.
  /// A hidden, older field value must never replace today's calculated value.
  func solving(for target: Quantity) -> Self {
    guard terms.contains(target), target != unknown else { return self }
    var next = self
    if case .solved(let previous) = answer {
      next.fields[unknown] = String(previous.value)
      // Drop .0 for whole numbers without reducing precision.
      if let decimal = next.fields[unknown], decimal.hasSuffix(".0") {
        next.fields[unknown] = String(decimal.dropLast(2))
      }
    }
    next.unknown = target
    next.fields[target] = nil
    next.conversions[target] = nil
    return next
  }

  mutating func update(_ quantity: Quantity, text: String) {
    fields[quantity] = String(text.prefix(38))
    conversions[quantity] = nil
  }

  var answer: Result {
    var values: [Quantity: Double] = [:]
    for item in given {
      let field = (fields[item] ?? "").trimmingCharacters(in: .whitespaces)
      if field.isEmpty { return .missing(item) }
      guard let value = Double(field), item.accepts(value, subject: subject) else { return .invalid(item) }
      values[item] = value
    }
    let result = terms[0]
    let factor: Double = subject == .kinetic ? 0.5 : subject == .angular ? 2 * .pi : 1
    let squared: Quantity? = subject == .kinetic ? .speed : nil
    var product = factor
    var symbols: [String] = [], numbers: [String] = []
    if factor != 1 {
      let label = subject == .kinetic ? "½" : "2π"
      symbols.append(label)
      numbers.append(label)
    }
    for term in terms.dropFirst() where term != unknown {
      guard let amount = values[term] else { return .missing(term) }
      let exponent = term == squared ? "²" : ""
      product *= term == squared ? amount * amount : amount
      symbols.append(term.symbol + exponent)
      let token = Self.display(amount, digits: 12)
      numbers.append((amount < 0 ? "(" + token + ")" : token) + exponent)
    }
    var formula = symbols.joined(separator: " × "), expression = numbers.joined(separator: " × ")
    var value = product
    if unknown != result {
      guard let known = values[result] else { return .missing(result) }
      guard product != 0 else { return .cannotDivide }
      value = known / product
      if symbols.count > 1 {
        formula = "(" + formula + ")"
        expression = "(" + expression + ")"
      }
      formula = result.symbol + " ÷ " + formula
      expression = Self.display(known, digits: 12) + " ÷ " + expression
      if unknown == squared {
        guard value >= 0 else { return .outOfRange }
        value = sqrt(value)
        formula = "√(" + formula + ")"
        expression = "√(" + expression + ")"
      }
    }
    guard unknown.accepts(value, subject: subject) else { return .outOfRange }
    let rounded = Self.display(value)
    let sign = Double(rounded) == value ? "=" : "≈"
    return .solved(Working(equation: "\(unknown.symbol) = " + formula, substitution: "\(unknown.symbol) = " + expression,
                           result: "\(unknown.symbol) \(sign) \(rounded) \(unknown.unit)", value: value))
  }

  func markdown(for working: Working) -> String {
    let inputs = given.map { "\($0.symbol) = \(fields[$0] ?? "") \($0.unit)" }.joined(separator: ", ")
    let converted = given.compactMap { conversions[$0] }
    return (["### " + subject.lesson.title, inputs] + converted + [working.text]).joined(separator: "\n\n")
  }
}
