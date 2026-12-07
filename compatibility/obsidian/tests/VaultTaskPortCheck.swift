import Foundation

@main
enum VaultTaskPortCheck {
  static func main() throws {
    let fm = FileManager.default
    let area = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: area, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: area) }
    let first = area.appendingPathComponent("First.md")
    let second = area.appendingPathComponent("Second.md")
    let contents = "---\r\ntitle: One\r\n---\r\n# First\r\n\r\n🙂 preceding\r\n- [ ] Test load\r\n~~~txt\r\n- [x] Not a task\r\n~~~\r\n"
    try contents.write(to: first, atomically: true, encoding: .utf8)
    try "# Second\n* [x] Record number.\n".write(to: second, atomically: true, encoding: .utf8)
    let catalog = try NoteFiles.catalog(area)
    let tasks = VaultTaskItem.scan(in: area, notes: catalog.notes, current: second, draft: "# Second\n* [x] Record revised number.\n")
    precondition(tasks.count == 2 && tasks.contains(where: { $0.title == "Record revised number." && $0.checked }))
    guard let firstTask = tasks.first(where: { $0.title == "Test load" }) else { fatalError("Expected task") }
    precondition(firstTask.path == "First.md" && !firstTask.checked)
    let (source, base) = try NoteFiles.read(first, in: area)
    let changed = try firstTask.toggled(in: source)
    precondition(changed == contents.replacingOccurrences(of: "- [ ] Test load", with: "- [x] Test load"))
    _ = try NoteFiles.save(first, in: area, text: changed, expected: base)
    let roundTrip = try NoteFiles.read(first, in: area)
    precondition(roundTrip.0 == changed)
    do {
      _ = try firstTask.toggled(in: changed)
      fatalError("Old task row should not overwrite new text")
    } catch NoteFileError.changed {}
    do {
      _ = try NoteFiles.save(first, in: area, text: source, expected: base)
      fatalError("Old base should be rejected")
    } catch NoteFileError.changed {}
    print("PASS obsidian-tasks-plugin vault scan, draft, retained Markdown and stale row checks")
  }
}
