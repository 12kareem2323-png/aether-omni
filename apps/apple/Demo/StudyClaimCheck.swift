import Foundation

/// This rejects unsupported literal claims. It does not verify the meaning of
/// a paraphrase. Writing in this mode is always labelled as a generated aid.
enum StudyClaimCheck {
  private static let amount = try! NSRegularExpression(
    pattern: #"(?<![\p{L}\p{N}])([+−-]?(?:(?:\d{1,3}(?:,\d{3})+|\d+)(?:[.,]\d+)?|[.,]\d+)(?:[eE][+−-]?\d+)?(?:[/⁄]\d+)?)(?:([ \t\u00a0\u202f]*)(°[CF]|%|°|(?:k?N[ ]mm?\b|[A-Za-zµμΩ]+)(?:\^[+−-]?\d+|[⁺⁻]?[⁰¹²³⁴⁵⁶⁷⁸⁹]+)?(?:[·⋅/][A-Za-zµμΩ]+(?:\^[+−-]?\d+|[⁺⁻]?[⁰¹²³⁴⁵⁶⁷⁸⁹]+)?)*))?"#)
  private static let units: Set<String> = [
    "N","mN","kN","MN","Nm","Pa","kPa","MPa","GPa","bar","m","mm","cm","km","µm","μm","nm",
    "in","ft","m/s","km/h","N/m","N/mm","ms","s","min","h","kg","mg","g","kg/m","L","mL","mol",
    "A","mA","µA","V","mV","kV","W","kW","MW","J","kJ","MJ","Wh","kWh","K","°C","°F","°","%",
    "Hz","kHz","MHz","GHz","H","mH","F","uF","µF","Ω","ohm","ohms","rpm","rad","rad/s","dB",
    "mph","km/s","N/cm","kN/m","kg/m","g/cm","N·m","mA","μA","μF","pF","MΩ","kΩ","kWh","rpm","lb","lbs",
    "newton","newtons","joule","joules","metre","metres","meter","meters","volts","grams","kilograms",
    "days","day","weeks","week","hours","hour","seconds","second","minutes","minute","percent"
  ]

  static func amounts(in text: String) -> [String] {
    let str = text as NSString
    return amount.matches(in: text, range: NSRange(location: 0, length: str.length)).map { item in
      let number = str.substring(with: item.range(at: 1))
      guard item.range(at: 3).location != NSNotFound else { return number }
      let suffix = str.substring(with: item.range(at: 3))
      let root = suffix.replacingOccurrences(of: #"\^[+\-−]?\d+|[⁺⁻]?[⁰¹²³⁴⁵⁶⁷⁸⁹]+"#, with: "", options: .regularExpression)
      guard item.range(at: 2).length == 0 || units.contains(root)
          || suffix.contains(where: { "/·⋅ ".contains($0) }) else { return number }
      return number + suffix
    }
  }

  /// Stop only at a source sentence boundary, never at the dot of a decimal.
  /// Inspect the following character in the original even at the byte limit.
  static func passage(_ text: String, budget: Int) -> String {
    guard budget > 0 else { return "" }
    if text.utf8.count <= budget { return text }
    var last = text.startIndex
    var used = 0
    for i in text.indices {
      let value = text[i]
      used += value.utf8.count
      guard used <= budget else { break }
      let next = text.index(after: i)
      if value.isNewline || (".?!".contains(value) && next < text.endIndex && text[next].isWhitespace) {
        last = next
      }
    }
    return String(text[..<last])
  }

  static func accepts(_ output: String, context: String) -> Bool {
    guard !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    let available = Set(amounts(in: context))
    guard amounts(in: output).allSatisfy(available.contains) else { return false }
    // Do not let a model supply its own source numbers or fabricated quotes.
    if output.range(of: #"\[\s*\d+(?:[\s,–-]+\d+)*\s*\]|\[[^\]]+\]\(|(?i:https?://|www\.|file://|<\|)"#, options: .regularExpression) != nil {
      return false
    }
    var closer: Character?
    var start = output.startIndex
    for index in output.indices {
      let mark = output[index]
      if let end = closer {
        if mark == end {
          let part = String(output[start..<index])
          guard !part.isEmpty, context.range(of: part, options: .literal) != nil else { return false }
          closer = nil
        }
      } else if mark == "\"" || mark == "“" || mark == "‘" || mark == "«" || mark == "'" {
        if mark == "'", index != output.startIndex, output[output.index(before: index)].isLetter { continue }
        closer = mark == "“" ? "”" : mark == "‘" ? "’" : mark == "«" ? "»" : mark
        start = output.index(after: index)
      } else if mark == "”" || mark == "»" {
        return false
      }
    }
    return closer == nil
  }
}

/// Read exact facts from the original. A value occurring in a passage is no
/// guarantee that the model assigned it to the right trial or the right person.
/// This English-language routing rule is deliberately separate from ranking.
enum StudyLookup: String, Sendable {
  case quantity, wording, attribution, date, identifier

  init?(_ question: String) {
    let words = question.prefix(440).lowercased().split { !$0.isLetter && !$0.isNumber }
    let tokens = Set(words)
    let line = " " + words.joined(separator: " ") + " "
    func includes(_ phrases: String...) -> Bool {
      phrases.contains { line.contains(" " + $0 + " ") }
    }
    if includes("quote", "quotation", "verbatim", "word for word", "exact words", "original words",
                "exact phrase", "exact wording", "copy exactly", "exact sentence", "direct speech") {
      self = .wording
    } else if includes("what year", "which year", "which date", "what date", "date of publication",
                       "when was", "when did", "publication date", "date recorded") {
      self = .date
    } else if includes("who wrote", "who composed", "who published", "who said", "who reported",
                       "who is the author", "name the author", "who was the author", "written by whom") {
      self = .attribution
    } else if includes("part number", "serial number", "model number", "reference number", "isbn", "doi") {
      self = .identifier
    } else if includes("how many", "how much", "how long", "how far", "how fast", "how wide", "how deep",
                       "how tall", "how heavy", "what value", "which value", "exact value", "measured value",
                       "recorded value", "reading on", "reading of", "what reading", "what percentage",
                       "including units", "with units", "same precision", "just the value", "in rpm") {
      self = .quantity
    } else {
      // "What is voltage?" is conceptual. "What voltage was recorded?" asks
      // for a specific reading. A numerical answer should be checked in situ.
      let dimensions: Set<Substring> = ["acceleration", "angle", "area", "capacity", "current", "density",
        "depth", "diameter", "distance", "duration", "efficiency", "extension", "force", "frequency", "height",
        "length", "limit", "load", "mass", "measurement", "moment", "period", "power", "pressure", "rate",
        "reading", "resistance", "slope", "speed", "temperature", "thickness", "time", "torque", "velocity",
        "voltage", "volume", "weight", "width"]
      guard !tokens.isDisjoint(with: dimensions),
            !tokens.isDisjoint(with: ["measured", "recorded", "read", "used", "was", "were", "actual",
                                       "listed", "permitted", "allowed", "maximum", "minimum", "written", "exact", "test"]),
            !tokens.isDisjoint(with: ["what", "which", "give", "state", "find", "show", "was", "were", "report"])
      else { return nil }
      self = .quantity
    }
  }

  var heading: String {
    switch self {
    case .quantity: "Check the reading"
    case .wording: "Original wording"
    case .attribution: "Attribution"
    case .date: "Dates in the sources"
    case .identifier: "Original references"
    }
  }

  func guidance(passages: [String]) -> String {
    guard !passages.isEmpty else { return "Open the matches to check the original. I couldn’t verify a passage to quote." }
    if self == .quantity && !passages.contains(where: { !StudyClaimCheck.amounts(in: $0).isEmpty }) {
      return "I found related text, but I couldn’t find a numerical reading in these passages."
    }
    if self == .date && !passages.contains(where: { $0.contains(where: \.isNumber) }) {
      return "I couldn’t find a numbered date in these passages. Check the original for a date written in words."
    }
    if self == .wording { return "These are the original passages. Use Copy with source to keep the wording and location together." }
    return "Check the original passages below. A related result may mention a different example or leave out the detail you need."
  }
}
