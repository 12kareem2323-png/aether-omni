import Foundation

enum AtlasArrangement: String, CaseIterable, Sendable {
  case brain = "Brain", network = "Network"
  var symbol: String { self == .brain ? "brain" : "point.3.connected.trianglepath.dotted" }
}

enum AtlasDepth: String, CaseIterable, Sendable {
  case all = "Whole vault", first = "1 hop", second = "2 hops"
  var distance: Int { self == .all ? 0 : self == .first ? 1 : 2 }
}

/// Runs once off the UI thread. Seed components on a spiral, relax the
/// actual links as springs and repel nearby points using a grid. No timer
/// keeps the simulation alive after the layout settles.
enum AtlasLayout {
  typealias Point = SIMD2<Double>
  struct Edge: Sendable {
    let a, b: Int
  }
  private static let turn = Double.pi * (3 - sqrt(5.0))

  static func place(count n: Int, components: [Range<Int>], edges: [Edge],
                    shape: AtlasArrangement) -> [CGPoint] {
    guard n > 1 else { return n == 1 ? [CGPoint(x: 0.5, y: 0.5)] : [] }
    let root = sqrt(Double(n))
    let step = min(1, 1.62 / root)
    var points = [Point](repeating: .zero, count: n)
    var targets = points
    var degree = [Int](repeating: 0, count: n)
    for edge in edges { degree[edge.a] += 1; degree[edge.b] += 1 }
    if Task.isCancelled { return [] }

    let connected = components.last?.upperBound ?? 0
    let bySize = components.sorted { a, b in a.count == b.count ? a.lowerBound < b.lowerBound : a.count > b.count }
    for (i, group) in bySize.enumerated() {
      let phase = (Double(i) + 0.5) * turn + 1.4
      let distance = bySize.count <= 1 ? 0 : 0.87 * sqrt((Double(i) + 0.4) / Double(bySize.count))
      let hub = Point(cos(phase) * 1.16, sin(phase)) * distance
      let extent = min(0.96, sqrt(Double(group.count) / Double(n)))
      for index in group {
        let rank = Double(index - group.lowerBound)
        let angle = phase + turn * rank
        let radius = extent * sqrt(rank / Double(group.count))
        targets[index] = hub
        points[index] = hub + Point(cos(angle) * 1.12, sin(angle)) * radius
      }
    }
    // Isolated notes remain visible around connected components. They never
    // gain decorative edges and can still be opened or found by title.
    for i in connected..<n {
      let phase = Double(i) * turn + 0.37
      let radius = sqrt((Double(i) + 0.5) / Double(n))
      points[i] = Point(cos(phase) * 1.18, sin(phase)) * radius
      targets[i] = points[i]
    }

    if !edges.isEmpty {
      let passes = n > 6500 ? 7 : n > 850 ? 17 : n > 150 ? 35 : 64
      let range = step * 1.85
      let width = Int(ceil(6 / range)) + 5
      var heads = [Int](repeating: -1, count: width * width)
      var previous = [Int](repeating: -1, count: n)
      var force = [Point](repeating: .zero, count: n)
      for pass in 0..<passes {
        if Task.isCancelled { return [] }
        let cooling = 1.0 - Double(pass) / Double(passes)
        for i in heads.indices { heads[i] = -1 }
        for i in points.indices {
          force[i] = (targets[i] - points[i]) * (i < connected ? 0.034 : 0.1)
          let cell = Int((points[i].x + 3) / range) + 2 + (Int((points[i].y + 3) / range) + 2) * width
          for row in -1...1 {
            for col in -1...1 {
              var other = heads[cell + row * width + col]
              var encounters = 0
              while other >= 0 && encounters < 30 {
                let delta = points[i] - points[other]
                let length = max((delta * delta).sum().squareRoot(), 0.000_001)
                if length < range {
                  let needed = step * (0.9 + 0.035 * Double(min(8, degree[i] + degree[other])))
                  let magnitude = 0.2 * max(0, needed - length) + 0.025 * (range - length)
                  let push = delta * (magnitude / length)
                  force[i] += push; force[other] -= push
                }
                other = previous[other]
                encounters += 1
              }
            }
          }
          previous[i] = heads[cell]
          heads[cell] = i
        }
        for edge in edges {
          let delta = points[edge.a] - points[edge.b]
          let length = max((delta * delta).sum().squareRoot(), 0.000_001)
          let optimal = step * (0.95 + 0.03 * Double(min(14, max(degree[edge.a], degree[edge.b]))))
          let pull = delta * (0.16 * (length - optimal) / length)
          force[edge.a] -= pull / sqrt(Double(degree[edge.a]))
          force[edge.b] += pull / sqrt(Double(degree[edge.b]))
        }
        for i in points.indices {
          let speed = max(0.000_001, (force[i] * force[i]).sum().squareRoot())
          points[i] += force[i] * min(1, step * (0.016 + 0.26 * cooling) / speed)
          points[i].x = max(-2.9, min(2.9, points[i].x))
          points[i].y = max(-2.9, min(2.9, points[i].y))
        }
      }
    }

    let left = points.map(\.x).min() ?? 0, top = points.map(\.y).min() ?? 0
    let right = points.map(\.x).max() ?? 0, bottom = points.map(\.y).max() ?? 0
    let middle = Point((left + right) / 2, (top + bottom) / 2)
    let width = max(0.1, right - left), height = max(width * 0.34, bottom - top)
    return points.enumerated().map { i, value in
      let offset = (value - middle) / Point(width, height)
      let x = offset.x, y = offset.y
      if shape == .network {
        return CGPoint(x: 0.5 + x * 0.89, y: 0.5 + y * (n == 2 ? 0.16 : 0.83))
      }
      // Preserve proximity within each half and leave a central fissure.
      // This is a visual layout only. The two halves have no diagnostic meaning.
      let sign: Double = x == 0 ? (i.isMultiple(of: 2) ? -1 : 1) : (x < 0 ? -1 : 1)
      let vertical = n == 2 ? y * 0.2 : y * 0.75
      let extent = 0.397 - 0.74 * vertical * vertical
      let horizontal = 0.046 + abs(x) * 2 * extent
      return CGPoint(x: 0.5 + sign * horizontal, y: 0.501 + vertical)
    }
  }
}
