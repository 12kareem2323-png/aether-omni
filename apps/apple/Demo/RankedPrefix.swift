/// Keep only what the caller can display. Equal values keep their original
/// order, just as they do in Swift's stable sort. A nil limit requests every
/// match (for the map and link discovery). A large window uses the full sort.
struct RankedPrefix<Element> {
  private var values: [Element] = []
  private let limit: Int?
  private let keepSorted: Bool
  private let precedes: (Element, Element) -> Bool

  init(limit: Int?, estimate: Int? = nil, by precedes: @escaping (Element, Element) -> Bool) {
    let bound = limit.map { max(0, $0) }
    self.limit = bound
    self.precedes = precedes
    let size = max(0, estimate ?? .max)
    keepSorted = bound.map { $0 <= 64 && $0 < size } ?? false
    if let bound, keepSorted { values.reserveCapacity(bound) }
    else if let estimate, estimate > 0 { values.reserveCapacity(min(estimate, 4096)) }
  }

  mutating func insert(_ candidate: Element) {
    guard limit != 0 else { return }
    guard keepSorted, let limit else {
      values.append(candidate)
      return
    }
    if values.count == limit {
      guard precedes(candidate, values[limit - 1]) else { return }
      values.removeLast()
    }
    let index = values.firstIndex { precedes(candidate, $0) } ?? values.endIndex
    values.insert(candidate, at: index)
  }

  mutating func ordered() -> [Element] {
    if !keepSorted { values.sort(by: precedes) }
    if let limit, values.count > limit { return Array(values.prefix(limit)) }
    return values
  }
}
