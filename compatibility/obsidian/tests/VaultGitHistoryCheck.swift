import Foundation

@main
enum VaultGitHistoryCheck {
  static func main() throws {
    let fm = FileManager.default
    let area = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    let vault = area.appendingPathComponent("My Vault", isDirectory: true)
    try fm.createDirectory(at: vault, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: area) }
    let store = try VaultGitHistory(vault: vault, storage: area.appendingPathComponent("App Support"))
    let topic = vault.appendingPathComponent("Études", isDirectory: true)
    try fm.createDirectory(at: topic, withIntermediateDirectories: false)
    let note = topic.appendingPathComponent("-Datum [1] \"A\"\nwork.md")
    let other = vault.appendingPathComponent("Second.MD")
    let first = Data([0xef, 0xbb, 0xbf]) + Data("# Mechanics\r\n\r\n- [ ] Observe τ\r\n".utf8)
    try first.write(to: note)
    let second = Data("# Second note\n".utf8)
    try second.write(to: other)
    let outside = area.appendingPathComponent("outside.md")
    try Data("Personal".utf8).write(to: outside)
    try fm.createSymbolicLink(at: vault.appendingPathComponent("Alias.md"), withDestinationURL: outside)
    let assets = vault.appendingPathComponent("Sketch.assets")
    try fm.createDirectory(at: assets, withIntermediateDirectories: false)
    let attachment = assets.appendingPathComponent("Private.md")
    try Data("attachment".utf8).write(to: attachment)

    // The owner already uses Git in this vault and has staged an unrelated file.
    func git(_ args: [String]) throws {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
      process.arguments = ["-C", vault.path] + args
      process.standardOutput = FileHandle.nullDevice
      try process.run()
      process.waitUntilExit()
      precondition(process.terminationStatus == 0)
    }
    try git(["init", "-q"])
    let unrelated = vault.appendingPathComponent("draft.txt")
    try Data("staged copy".utf8).write(to: unrelated)
    try git(["add", "--", "draft.txt"])
    let indexURL = vault.appendingPathComponent(".git/index")
    let staging = try Data(contentsOf: indexURL)
    try Data("unstaged edit".utf8).write(to: unrelated)

    let none = try store.revisions(for: note)
    precondition(none.isEmpty)
    let one = try store.snapshot(message: "Before class")
    precondition(one.changed)
    let same = try store.snapshot(message: "Duplicate")
    precondition(!same.changed && same.id == one.id)
    let early = try store.text(at: one.id, note: note)
    precondition(Data(early.utf8) == first)
    let changed = Data("# Typed after class\n".utf8)
    try changed.write(to: note)
    let two = try store.snapshot(message: "After class")
    precondition(two.changed && two.id != one.id)
    let history = try store.revisions(for: note)
    precondition(history.map(\.message) == ["After class", "Before class"])
    let unchanged = try store.revisions(for: other)
    precondition(unchanged.map(\.id) == [one.id])
    let latest = Data("# New edits not yet in a snapshot\n".utf8)
    try latest.write(to: note)
    do {
      try store.restore(note: note, revision: one.id, expected: changed)
      fatalError("A changed live note was overwritten")
    } catch NoteFileError.changed {}
    try store.restore(note: note, revision: one.id, expected: latest)
    let restored = try Data(contentsOf: note)
    let unaffected = try Data(contentsOf: other)
    precondition(restored == first && unaffected == second)
    let recovery = try store.revisions(for: note)
    let recoveryText = try store.text(at: recovery[0].id, note: note)
    precondition(Data(recoveryText.utf8) == latest)
    do {
      _ = try store.text(at: one.id, note: attachment)
      fatalError("An asset folder note appeared in history")
    } catch NoteFileError.outsideVault {}
    do {
      _ = try store.text(at: one.id, note: vault.appendingPathComponent("Alias.md"))
      fatalError("Linked file outside vault appeared in history")
    } catch NoteFileError.outsideVault {}
    let finalIndex = try Data(contentsOf: indexURL)
    let finalUnrelated = try Data(contentsOf: unrelated)
    precondition(finalIndex == staging && finalUnrelated == Data("unstaged edit".utf8))
    print("PASS obsidian-git vault snapshots, note history, conflict refusal, pre-restore recovery and untouched owner staging")
  }
}
