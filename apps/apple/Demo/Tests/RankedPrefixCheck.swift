import Foundation

@main struct RankedPrefixCheck {
  struct Candidate: Equatable {
    let score: Int
    let path: String
    let ordinal: Int
    static func ahead(_ a: Self, _ b: Self) -> Bool {
      a.score == b.score ? a.path < b.path : a.score > b.score
    }
  }

  static func main() {
    // Repeated scores AND paths detect accidental instability at the cutoff.
    let input = (0..<425).map { i in
      Candidate(score: i % 4, path: "Class \(i % 9) 🧲/Café.md", ordinal: i)
    }
    let oracle = input.sorted(by: Candidate.ahead)
    for limit: Int? in [nil, -1, 0, 1, 2, 8, 12, 64, 65, 425, Int.max] {
      for estimate: Int? in [nil, 0, 10, input.count] {
        var result = RankedPrefix<Candidate>(limit: limit, estimate: estimate, by: Candidate.ahead)
        precondition(result.ordered().isEmpty)
        for element in input { result.insert(element) }
        let expected = Array(oracle.prefix(max(0, limit ?? input.count)))
        precondition(result.ordered() == expected)
        precondition(result.ordered() == expected)
      }
    }
    print("Stable rank order for ties, empty, partial and unlimited results.")
  }
}
