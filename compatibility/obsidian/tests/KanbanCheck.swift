import Foundation

@main struct KanbanCheck {
  static func main() throws {
    let src = "---\r\nkanban-plugin: board\r\nother: yes\r\n---\r\n## To do\r\n- [ ] First\r\n  Extra\r\n- [x] Second\r\n\r\n## Done\r\n- [ ] Third\r\n\r\n%% kanban:settings\r\n{}\r\n%%"
    let board = KanbanDocument(src)!
    let a = board.columns[0], b = board.columns[1]
    let moved = board.moving(a.cards[0].id, to: b.id, before: b.cards[0].id)!
    let reopened = KanbanDocument(moved)!
    precondition(reopened.columns[0].cards.map(\.title) == ["Second"] && reopened.columns[0].cards[0].done)
    precondition(reopened.columns[1].cards.map(\.title) == ["First","Third"])
    precondition(moved.contains("- [ ] First\r\n  Extra\r\n- [ ] Third") && moved.hasSuffix("%% kanban:settings\r\n{}\r\n%%"))
    let eof = KanbanDocument("---\nkanban-plugin: basic\n---\n## A\n- [ ] One\n## B")!
    let end = eof.moving(eof.columns[0].cards[0].id, to: eof.columns[1].id)!
    precondition(KanbanDocument(end)!.columns[1].cards[0].title == "One")
    precondition(KanbanDocument("## To do\n- [ ] Not a board") == nil)
    let added = board.addingCard("Fourth", to: a.id)!
    precondition(KanbanDocument(added)!.columns[0].cards.last?.title == "Fourth")
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(moved.utf8).write(to: url); let disk = try String(contentsOf: url, encoding: .utf8)
    precondition(KanbanDocument(disk)!.columns[1].cards.map(\.title) == ["First","Third"])
    print("PASS obsidian-kanban cross-column move, position, nested content, persistence, CRLF and settings")
  }
}
