import Foundation

@main
enum WritingAssetsCheck {
  static func main() throws {
    let manager = FileManager.default
    let vault = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
      .appendingPathComponent("Aether writing test " + UUID().uuidString, isDirectory: true)
    try manager.createDirectory(at: vault, withIntermediateDirectories: false)
    defer { try? manager.removeItem(at: vault) }
    let note = vault.appendingPathComponent("Forces and moments.md")
    try Data("# Forces and moments".utf8).write(to: note)
    let original = vault.appendingPathComponent("Fixture (v1).txt")
    try Data("Example source".utf8).write(to: original)
    let first = try NoteFiles.attach(original, to: note, in: vault)
    let second = try NoteFiles.attach(original, to: note, in: vault)
    precondition(first.contains("Fixture%20%28v1%29.txt") && second != first)

    var lecture = LectureDocument()
    lecture.script = "Submit the diagram on Friday."
    lecture.points = LectureDocument.brief(note: "We used a lever.", script: lecture.script, voice: [])
    let files = LectureFiles(note: note)
    try files.save(lecture)
    let alternate = URL(fileURLWithPath: "/tmp", isDirectory: true)
      .appendingPathComponent(vault.lastPathComponent).appendingPathComponent(note.lastPathComponent)
    let loaded = try LectureFiles(note: alternate).load(lecture.id)
    precondition(loaded.script == lecture.script)
    let brief = try String(contentsOf: files.file("Brief.md", for: lecture.id), encoding: .utf8)
    precondition(brief.contains("Friday") && brief.contains("We used a lever."))
    print("Attachments, class brief storage and equivalent temporary vault paths passed.")
  }
}
