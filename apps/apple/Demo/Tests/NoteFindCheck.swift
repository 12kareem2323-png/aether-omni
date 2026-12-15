import Foundation

@main enum NoteFindCheck {
  static func main() throws {
    let md = "\u{FEFF}---\r\ntitle: Café\r\n---\r\n# Café CAFÉ\r\n- [x] café 🍎 cafeTest and cafe_4.\n👩🏽‍🔧 and more café!"
    let page = PageSnapshot(md)
    let query = NoteFindQuery(text: "cafe", revision: 91)
    let results = query.matches(in: page.rows)
    precondition(results.hits.count == 6)
    let words = NoteFindQuery(text: "Cafe", revision: 91, wholeWords: true).matches(in: page.rows)
    precondition(words.hits.count == 4)
    let literal = NoteFindQuery(text: "Café", revision: 91, matchCase: true).matches(in: page.rows)
    precondition(literal.hits.count == 1)
    precondition(literal.hits.first?.block == page.rows.first?.id)
    for hit in results.hits {
      let row = hit.inPage(page, revision: 91)!
      let value = (row.source as NSString).substring(with: hit.range)
      precondition(value.compare("cafe", options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame)
      let raw = (md as NSString).substring(with: .init(location: row.id + hit.range.location, length: hit.range.length))
      precondition(raw.utf8.elementsEqual(value.utf8))
      precondition(hit.inPage(page, revision: 92) == nil)
    }
    precondition(results.stepping(from: 0, by: -1) == 5)
    precondition(results.stepping(from: 5, by: 1) == 0)
    precondition(results.stepping(from: 3, by: 1) == 4)
    precondition(!results.clipped)
    let clipped = query.matches(in: page.rows, limit: 2)
    precondition(clipped.clipped && clipped.hits.count == 2)
    precondition(NoteFindQuery(text: "🍎", revision: 1).matches(in: page.rows).hits.count == 1)
    precondition(NoteFindQuery(text: "👩", revision: 1).matches(in: page.rows).hits.isEmpty)
    precondition(NoteFindQuery(text: "👩🏽‍🔧", revision: 1).matches(in: page.rows).hits.count == 1)
    precondition(NoteFindQuery(text: "", revision: 1).matches(in: page.rows).hits.isEmpty)
    precondition(WorkspaceCommand.findHere.symbol == "magnifyingglass")
    let large = PageSnapshot(String(repeating: "A trolley moves along a ramp in our experiment.\n", count: 10000))
    let timer = ContinuousClock()
    let elapsed = timer.measure {
      precondition(NoteFindQuery(text: "experiment", revision: 0).matches(in: large.rows).clipped)
      precondition(NoteFindQuery(text: "nowhere", revision: 0).matches(in: large.rows).hits.isEmpty)
    }
    print("Find in note passed. Accents, whole words, emoji, wrapping, offsets, stale text and bounded results. 10,000 rows took \(elapsed).")
  }
}
