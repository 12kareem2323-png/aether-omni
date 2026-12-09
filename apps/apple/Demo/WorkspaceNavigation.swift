import Foundation

struct WorkspaceNavigation {
  enum Place: Equatable {
    case library(folder: URL?)
    case page(URL, folder: URL?)
  }

  private(set) var places: [Place] = [.library(folder: nil)]
  private(set) var index = 0

  mutating func visit(_ place: Place) {
    guard places[index] != place else { return }
    places.removeSubrange((index + 1)..<places.count)
    places.append(place)
    if places.count > 100 { places.removeFirst() }
    index = places.count - 1
  }

  func next(_ direction: Int, available: (Place) -> Bool) -> Int? {
    guard direction == -1 || direction == 1 else { return nil }
    var candidate = index + direction
    while places.indices.contains(candidate) {
      if available(places[candidate]) { return candidate }
      candidate += direction
    }
    return nil
  }

  mutating func select(_ destination: Int) { index = destination }
}
