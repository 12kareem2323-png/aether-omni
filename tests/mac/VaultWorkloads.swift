// Compare full scans and unchanged rescans using the same synthetic vault
// shape. All files are private to this process, including transcript probes.
@testable import AetherBenchSubject
import Foundation

@main struct VaultWorkloads {
  static func main() async throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory)
      .appendingPathComponent("AetherVault-" + UUID().uuidString, isDirectory: true)
    let files = FileManager.default
    try files.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: root) }
    let count = 10_000
    let group = 100
    let fixed = Date(timeIntervalSince1970: 1_700_000_000)
    for index in 0..<count {
      let dir = root.appendingPathComponent("Topic \(index / group)", isDirectory: true)
      if index.isMultiple(of: group) { try files.createDirectory(at: dir, withIntermediateDirectories: false) }
      let file = dir.appendingPathComponent("Experiment \(index).md")
      let body = "# Lab \(index)\n\nTrolley velocity and acceleration. [[Experiment \(index / 2)]]\n\n- [ ] Plot #motion\n"
      try Data(body.utf8).write(to: file)
      // A bulk import or a Git checkout may assign many notes one date.
      try files.setAttributes([.modificationDate: fixed], ofItemAtPath: file.path)
    }
    func time<T>(_ label: String, _ work: () throws -> T) rethrows -> T {
      let start = ProcessInfo.processInfo.systemUptime
      let value = try work()
      print(String(format: "%@ ms=%.2f", label, (ProcessInfo.processInfo.systemUptime - start) * 1000))
      return value
    }
    let first = try time("catalog-initial") { try NoteFiles.catalog(root) }
    precondition(first.notes.count == count && first.folders.count == count / group)
    precondition(first.notes.allSatisfy { $0.tasks.total == 1 && $0.wikiLinks.count == 1 })
    for (index, note) in first.notes.enumerated() {
      precondition(note.title == "Lab \(index)")
    }
    let previous = Dictionary(uniqueKeysWithValues: first.notes.map { ($0.url, $0) })
    for _ in 1...3 {
      let next = try time("catalog-unchanged") { try NoteFiles.catalog(root, previous: previous) }
      precondition(next.notes.map(\.url) == first.notes.map(\.url))
    }
    let classes = ClassSearch()
    let start = ProcessInfo.processInfo.systemUptime
    try await classes.discover(first.notes, vault: root)
    print(String(format: "class-discovery ms=%.2f", (ProcessInfo.processInfo.systemUptime - start) * 1000))
    let replaced = first.notes[count / 2].url
    try Data("# Same time, new content\n".utf8).write(to: replaced, options: .atomic)
    try files.setAttributes([.modificationDate: fixed], ofItemAtPath: replaced.path)
    let final = try time("catalog-one-change") { try NoteFiles.catalog(root, previous: previous) }
    precondition(final.notes[count / 2].title == "Same time, new content")
    print("Verified \(count) ordered notes, \(first.folders.count) folders, unchanged and replaced records.")
  }
}
