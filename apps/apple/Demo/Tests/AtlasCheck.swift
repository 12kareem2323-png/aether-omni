import Foundation
import CoreGraphics

@main struct AtlasCheck {
  static func main() throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let sections = [
      ("F", "[[V]]\n[[V|speed]]\n[[F]]\n[[Unknown]]"),
      ("V", "[[F]]\n[[A]]"),
      ("A", "Acceleration"),
      ("B", "[[C]]"),
      ("C", "Mass"),
      ("D", "Temperature")
    ]
    for (name, body) in sections {
      try NoteFiles.create(root, in: root, name: name, text: "# " + name + "\n\n" + body)
    }
    let pages = try NoteFiles.catalog(root).notes
    let layout = AtlasLinks(vault: root, pages: pages)
    let repeatLayout = AtlasLinks(vault: root, pages: pages.reversed())
    precondition(layout.groups == 2 && layout.orphans == 1 && layout.edges == 3)
    precondition(layout.positions == repeatLayout.positions && layout.positions.count == sections.count)
    precondition(layout.neighbours[root.appendingPathComponent("V.md")]?.count == 2)
    let brain = AtlasLinks(vault: root, pages: pages, arrangement: .brain)
    precondition(brain.neighbours == layout.neighbours && brain.edges == layout.edges)
    precondition(brain.positions != layout.positions && brain.positions.values.allSatisfy { abs($0.x - 0.5) >= 0.045 })
    precondition(brain.positions == AtlasLinks(vault: root, pages: pages.reversed(), arrangement: .brain).positions)
    let f = root.appendingPathComponent("F.md"), v = root.appendingPathComponent("V.md")
    let a = root.appendingPathComponent("A.md"), d = root.appendingPathComponent("D.md")
    let one = brain.neighbourhood(of: f, depth: .first)
    let two = brain.neighbourhood(of: f, depth: .second)
    precondition(Set(one.positions.keys) == [v,f] && Set(two.positions.keys) == [f,v,a])
    let ideasOnly = brain.neighbourhood(of: f, depth: .first, topics: [d], saved: false)
    precondition(Set(ideasOnly.positions.keys) == [f,d] && ideasOnly.edges == 0)
    precondition(brain.neighbourhood(of: d, depth: .second).positions[d] == CGPoint(x: 0.5, y: 0.5))
    let transform = CGAffineTransform(a: 350, b: 0, c: 0, d: 190, tx: -35, ty: 4)
    for (url, point) in layout.positions {
      precondition(layout.nearest(point.applying(transform), transform: transform) == url)
      precondition((0...1).contains(point.x) && (0...1).contains(point.y))
    }
    precondition(layout.nearest(CGPoint(x: -100, y: 0), transform: transform) == nil)
    let single = AtlasLinks(vault: root, pages: [pages[0]])
    precondition(single.edges == 0 && single.orphans == 1 && single.positions[pages[0].url] == CGPoint(x: 0.5,y: 0.5))
    let large = (0..<25_000).map { i in
      NoteFile(url: root.appendingPathComponent("\(i).md"), title: String(i), summary: "", modified: .distantPast, wikiLinks: [])
    }
    for n in [2,3,7,51,149,800] {
      let star = (0..<n).map { i in
        NoteFile(url: root.appendingPathComponent("\(i).md"), title: String(i), summary: "", modified: .distantPast,
                 wikiLinks: i == 0 ? [] : [WikiLink("0")])
      }
      let spread = AtlasLinks(vault: root, pages: star, arrangement: .brain)
      precondition(spread.edges == n-1 && spread.groups == 1 && spread.orphans == 0)
      precondition(Set(spread.positions.values).count == n)
      precondition(spread.positions.values.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
    }
    let viewport = CGRect(x: 0, y: 0, width: 400, height: 180)
    let origin = CGPoint(x: 112, y: 86)
    let below = AtlasMarker.place(origin, width: 100, in: viewport, blocked: [])!
    let above = AtlasMarker.place(origin, width: 100, in: viewport, blocked: [below])!
    precondition(below.minY > origin.y && above.maxY < origin.y && !below.intersects(above))
    precondition(AtlasMarker.place(origin, width: 100, in: viewport, blocked: [viewport]) == nil)
    let started = Date()
    let many = AtlasLinks(vault: root, pages: large)
    precondition(many.positions.count == large.count && many.orphans == large.count)
    let zoom = CGAffineTransform(a: 2100, b: 0, c: 0, d: 900, tx: -40, ty: -220)
    let found = Set(many.visible(in: viewport, transform: zoom))
    let expected = Set(many.positions.compactMap { viewport.contains($0.value.applying(zoom)) ? $0.key : nil })
    precondition(found == expected && found.count > 100)
    precondition(many.visible(in: viewport, transform: zoom, limit: 8).count == 8)
    print("Vault map groups, duplicate links, isolates, transformed hit testing and \(large.count) synthetic positions passed in", Date().timeIntervalSince(started))
  }
}
