import Foundation

@main
enum WorkspaceNavigationCheck {
  static func main() {
    let a = URL(fileURLWithPath: "/vault/A.md")
    let b = URL(fileURLWithPath: "/vault/Lab/B.md")
    let lab = b.deletingLastPathComponent()
    var trail = WorkspaceNavigation()
    trail.visit(.page(a, folder: nil))
    trail.visit(.library(folder: lab))
    trail.visit(.page(b, folder: lab))
    trail.visit(.page(b, folder: lab))
    precondition(trail.places.count == 4)
    precondition(trail.next(1) { _ in true } == nil)
    let back = trail.next(-1) { _ in true }!
    precondition(trail.places[back] == .library(folder: lab))
    trail.select(back)
    precondition(trail.next(1) { $0 != .page(b, folder: lab) } == nil)
    trail.visit(.page(a, folder: nil))
    precondition(trail.next(1) { _ in true } == nil)
    for n in 0..<130 {
      trail.visit(.page(URL(fileURLWithPath: "/vault/Note-\(n).md"), folder: nil))
    }
    precondition(trail.places.count == 100 && trail.index == 99)
    print("Workspace history passed folder restoration, duplicate visits, missing pages, branching and the size limit.")
  }
}
