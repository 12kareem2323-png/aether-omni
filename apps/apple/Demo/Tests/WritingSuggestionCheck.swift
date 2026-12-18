import Foundation

@main
struct WritingSuggestionCheck {
  static func main() async throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let locale = Locale(identifier: "en_GB")
    let today = now.formatted(Date.FormatStyle(date: .long, time: .omitted).locale(locale))
    func check(_ input: String, _ expected: String?) {
      let suggestion = WritingSuggestion.instant(input, now: now, locale: locale)
      precondition(suggestion?.accepting(in: input) == expected, "Unexpected suggestion for \(input)")
      precondition(suggestion?.accepting(in: input + "x") == nil)
    }
    check("/today", today)
    check("📓 Class /", "📓 Class " + today)
    check("/date", today)
    check("/", nil)
    check("assets/date", nil)
    check("unrelated/today", nil)
    check("Total 14 + 3 measurements", nil)
    check("https://example.org/", nil)
    check("Calculate 10 plus 5", "Calculate 10 plus 5 = 15")
    check("10+5=", "10+5= 15")
    check("0.1 + 0.2", "0.1 + 0.2 = 0.3")
    check("-3 times -2", "-3 times -2 = 6")
    check("12 divided by 0", nil)
    check("1 + 2 + 3", nil)
    check("1/3", "1/3 ≈ 0.33333333")
    check("1 / 3 = ", "1 / 3 ≈ 0.33333333")
    check("12,000 + 1", nil)
    precondition(!WritingSuggestion.wantsWords("Short "))
    precondition(WritingSuggestion.wantsWords("The force acts in the "))
    precondition(WritingSuggestion.proposedWords("The force acts in the opposite direction.",
      after: "The force acts in the ")?.insertion == "opposite direction.")
    precondition(WritingSuggestion.local("The force ", context: ["The force causes acceleration. Next line."])?.insertion == "causes acceleration.")
    precondition(WritingSuggestion.local("accel", context: ["The force causes acceleration."])?.accepting(in: "accel") == "acceleration")
    precondition(WritingSuggestion.local("/accel", context: ["acceleration"]) == nil)
    precondition(WritingSuggestion.local("https://accel", context: ["acceleration"]) == nil)
    guard CommandLine.arguments.count > 1 else { print("Writing suggestion rules passed."); return }
    let model = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
    let text = "The three primary colours are red, yellow and "
    let output = try await AssistantEngine(package: model).nextWords(before: "Painting with primary colours", paragraph: text)
    guard let words = WritingSuggestion.proposedWords(output, after: text) else {
      fatalError("Expected a usable suggestion for the synthetic writing sample: \(output)")
    }
    print("Dates, arithmetic, slash-menu fallback, stale edits and real offline inference passed.")
    print("Model completion for synthetic note: \(words.insertion)")
  }
}
