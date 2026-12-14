import Foundation

@main struct ClassSearchCheck {
  static func main() async throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let note = root.appendingPathComponent("Course.md")
    try "# Dynamics".write(to: note, atomically: true, encoding: .utf8)
    let store = LectureFiles(note: note)
    var doc = LectureDocument()
    doc.transcript = [.init(start: 61, text: "The flywheel stores kinetic energy.")]
    doc.script = "A swing\nA pendulum swings in an arc."
    doc.moments = [.init(at: 100, label: "Diagram at the café")]
    try store.save(doc)
    let search = ClassSearch()
    try await search.discover(NoteFiles.catalog(root).notes, vault: root)
    let clips = try await search.find("KINETIC", in: root)
    precondition(clips.count == 1 && clips[0].seconds == 61 && clips[0].label.contains("01:01"))
    try clips[0].validate(in: root)
    let scripts = try await search.find("swing", in: root, limit: 1)
    precondition(scripts.count == 1 && scripts.first?.kind == .script && scripts.first?.seconds == nil)
    let marks = try await search.find("cafe", in: root)
    precondition(marks.count == 1 && marks[0].seconds == 100 && marks[0].kind == .mark)
    doc.transcript = [.init(start: 45, text: "The paper has been revised.")]
    try store.save(doc)
    do { try clips[0].validate(in: root); fatalError("Stale match was accepted") }
    catch NoteFileError.changed {}
    let old = try await search.find("kinetic", in: root)
    let new = try await search.find("revised", in: root)
    precondition(old.isEmpty && new.count == 1)
    try FileManager.default.removeItem(at: note)
    let deleted = try await search.find("revised", in: root)
    precondition(deleted.isEmpty)
    print("Class transcript, script, accents, marks, limits, update and removal passed.")
  }
}
