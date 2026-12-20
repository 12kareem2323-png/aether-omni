import Foundation

/// Compare just the selection kernel, on identical precomputed scores.
/// Compile with the app's RankedPrefix.swift and MinMax.swift, Partition.swift
/// and Rotate.swift from the pinned swift-algorithms revision.
private struct Candidate {
  let score: Double
  let path: String
  let id: Int

  static func ahead(_ a: Candidate, _ b: Candidate) -> Bool {
    a.score == b.score ? a.path < b.path : a.score > b.score
  }
}

private enum Selector: String, CaseIterable {
  case full, bounded, algorithms

  @inline(never)
  func select(_ candidates: [Candidate], _ count: Int) -> [Int] {
    guard count > 0 else { return [] }
    switch self {
    case .full: return candidates.sorted(by: Candidate.ahead).prefix(count).map(\.id)
    case .algorithms: return candidates.min(count: count, sortedBy: Candidate.ahead).map(\.id)
    case .bounded:
      var result = RankedPrefix<Candidate>(limit: count, estimate: candidates.count, by: Candidate.ahead)
      for candidate in candidates { result.insert(candidate) }
      return result.ordered().map(\.id)
    }
  }
}

@main struct RankTrial {
  static func main() throws {
    let trials = Selector.allCases
    var rows = [[String: Any]]()
    var seed: UInt64 = 39
    for n in [20, 250, 2500, 10000, 25000] {
      var data = [Candidate]()
      for i in 0..<n {
        seed = seed &* 6_364_136_223_846_793_005 &+ 1
        let path = "Lab \(i % 41)/Chapter \(i) α.md"
        data.append(.init(score: Double((seed >> 32) % 47), path: path, id: i))
      }
      for count in [0, 1, 3, 8, 64, 70, n + 1] {
        let expected = Selector.full.select(data, count)
        for algorithm in trials {
          precondition(algorithm.select(data, count) == expected)
        }
      }
      let expected = Selector.full.select(data, 8)
      for run in 0..<9 {
        for k in trials.indices {
          let algorithm = trials[(run+k) % trials.count]
          let start = DispatchTime.now().uptimeNanoseconds
          let repeats = max(4, 50000 / n)
          var total = 0
          for _ in 0..<repeats {
            let result = algorithm.select(data, 8)
            precondition(result == expected)
            total += result[0]
          }
          let time = Double(DispatchTime.now().uptimeNanoseconds - start) / 1000 / Double(repeats)
          rows.append(["size": n, "trial": run, "method": algorithm.rawValue, "us": time, "checksum": total])
        }
      }
    }
    FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys]))
  }
}
