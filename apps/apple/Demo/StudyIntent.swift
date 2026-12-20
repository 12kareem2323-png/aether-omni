import Foundation

/// A shared ranking signal for a question about a document, transcript or web
/// selection. Only boost an explanation when it names the things being asked
/// about. Similar-sounding statements still remain available as other results.
struct StudyIntent: Sendable {
  private enum Kind { case relationship, contrast, reason, general }
  private let kind: Kind
  let terms: [String]

  init(_ question: String) {
    let all = StudySearch.terms(question)
    // Interrogative words can otherwise become the only hit ("how long"
    // matching "a long wire" in a question about the duration of a race).
    let raw: [String]
    if StudyLookup(question) == .quantity {
      let topic = all.filter { !["many", "long", "much", "far", "take", "took", "give", "actually"].contains($0) }
      raw = topic.isEmpty ? all : topic
    } else {
      raw = all
    }
    let words = Set(question.lowercased().split { !$0.isLetter }.map(String.init))
    let relationship = ["related","relationship","relate","relates","depends","depend","affect","affects",
                        "proportional","link","linked","connection","equation","formula","calculate"]
    let contrast = ["different","difference","differences","compare","compared","comparing","differs","differ","versus","vs"]
    let reason = ["why","because","causes","cause","caused","reason"]
    let core = raw.filter { !relationship.contains($0) && !contrast.contains($0) && !reason.contains($0)
      && !["between","each","other","using"].contains($0) }
    if core.count >= 2 && !words.isDisjoint(with: contrast) {
      kind = .contrast
    } else if !core.isEmpty && !words.isDisjoint(with: relationship) {
      kind = .relationship
    } else if !core.isEmpty && !words.isDisjoint(with: reason) {
      kind = .reason
    } else {
      kind = .general
    }
    // Keep single-topic searches specific (e.g. "formula for area").
    terms = kind == .general || (kind == .relationship && core.count < 2) ? raw : core
  }

  func relevance(_ passage: String) -> Double {
    guard kind != .general, !passage.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?") else { return 0 }
    let tokens = passage.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    let lexemes = Set(tokens)
    guard terms.prefix(6).filter({ lexemes.contains($0) }).count >= min(2, terms.count) else { return 0 }
    let text = " " + tokens.joined(separator: " ") + " "
    func mentions(_ expressions: [String]) -> Bool {
      expressions.contains { text.contains(" " + $0 + " ") }
    }
    switch kind {
    case .relationship:
      if passage.contains("=") || passage.contains("∝") ||
          mentions(["equals", "equal to", "product of", "ratio of", "multiplied by", "divided by",
                    "proportional to", "inversely", "per unit"]) { return 0.88 }
      if mentions(["depends on", "increases", "decreases", "doubles", "halves", "results in", "causes", "leads to"]) {
        return 0.46
      }
    case .contrast:
      if mentions(["whereas", "unlike", "in contrast", "but", "while", "differs", "instead of", "compared with",
                   "higher than", "lower than", "greater than", "less than"]) { return 0.76 }
    case .reason:
      if mentions(["because", "due to", "is caused by", "results from", "leads to", "therefore", "as a result", "causes"]) {
        return 0.63
      }
    case .general: break
    }
    return 0
  }
}
