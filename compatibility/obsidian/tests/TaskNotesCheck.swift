import Foundation

@main struct TaskNotesCheck {
  static func main() throws {
    let vault = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: vault) }
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let url = try TaskNoteRecord.create(title: "Check dial", due: start, vault: vault)
    let (raw, bytes) = try NoteFiles.read(url, in: vault)
    let record = TaskNoteRecord(raw)!
    precondition(record.due == TaskNoteRecord.day(start) && !record.running)
    let running = try record.togglingTimer(in: raw, at: start)
    _ = try NoteFiles.save(url, in: vault, text: running, expected: bytes)
    let (reopened, updatedBytes) = try NoteFiles.read(url, in: vault)
    let active = TaskNoteRecord(reopened)!
    precondition(active.running && active.elapsed(at: start + 70) == 70)
    let finished = try active.togglingTimer(in: reopened, at: start + 71)
    _ = try NoteFiles.save(url, in: vault, text: finished, expected: updatedBytes)
    let reread = try NoteFiles.read(url, in: vault).0
    let stopped = TaskNoteRecord(reread)!
    precondition(!stopped.running && stopped.elapsed(at: start + 250) == 71 && NoteFiles.body(raw) == NoteFiles.body(reread))
    let again = try stopped.togglingTimer(in: reread, at: start + 300)
    precondition(TaskNoteRecord(again)!.elapsed(at: start + 305) == 76)
    do { _ = try record.togglingTimer(in: raw + "external edit"); fatalError("Accepted stale task") }
    catch NoteFileError.changed {}
    let external = "---\r\ntags:\r\n  - task\r\ndue: 2026-12-08\r\ntimeEntries: [custom]\r\n---\r\nBody"
    precondition(TaskNoteRecord(external)?.canTrack == false)
    print("PASS tasknotes due date, timer, disk reopen, preservation, second interval and stale task")
  }
}
