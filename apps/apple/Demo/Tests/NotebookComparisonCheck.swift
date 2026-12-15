import Foundation

@main struct NotebookComparisonCheck {
  static func main() throws {
    let fm = FileManager.default
    let root = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString, isDirectory: true)
    let a = root.appendingPathComponent("Current", isDirectory: true)
    let b = root.appendingPathComponent("Cloud", isDirectory: true)
    let out = root.appendingPathComponent("Saved", isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    for folder in [a, b, out] {
      try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    func write(_ name: String, _ value: String, at folder: URL) throws {
      let url = folder.appendingPathComponent(name)
      try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(value.utf8).write(to: url)
    }
    func check(_ dir: URL, _ name: String, _ value: String) throws {
      let bytes = try Data(contentsOf: dir.appendingPathComponent(name))
      precondition(bytes == Data(value.utf8))
    }
    for folder in [a, b] {
      try write("Shared.md", "Hello 🌍\r\n", at: folder)
      try write(".aether/Private.md", "hidden", at: folder)
    }
    try write("Student.md", "school", at: a)
    try write("Class/Force.md", "A\r\n", at: a)
    try write("Class/Force.md", "B\r\n", at: b)
    try write("Class/Force (other).md", "existing", at: b)
    try write("Extra.md", "second", at: b)
    let plan = try NotebookComparison(a, with: b)
    precondition(plan.total == 6 && plan.unchanged == 1 && plan.changes.count == 4)
    precondition(plan.changes.first?.alternate == "Class/Force (other 2).md")
    do { _ = try plan.combine(in: b); fatalError("Nested copy") } catch StorageIssue.nested {}
    let saved = try plan.combine(in: out)
    try check(saved, "Class/Force.md", "A\r\n")
    try check(saved, "Class/Force (other).md", "existing")
    try check(saved, "Class/Force (other 2).md", "B\r\n")
    try check(a, "Class/Force.md", "A\r\n")
    try check(b, "Class/Force.md", "B\r\n")
    precondition(!fm.fileExists(atPath: saved.appendingPathComponent(".aether").path))
    try write("Shared.md", "modified", at: b)
    do { _ = try plan.combine(in: out); fatalError("Stale comparison") } catch StorageIssue.changed {}
    let left = try fm.contentsOfDirectory(atPath: out.path)
    precondition(left.count == 1)
    do { _ = try NotebookComparison(a, with: a); fatalError("Self-comparison") } catch StorageIssue.nested {}
    print("Two independently edited replicas preserved with matching files, conflicts, collisions and interrupted-copy checks.")
  }
}
