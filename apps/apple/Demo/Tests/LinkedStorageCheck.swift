import Foundation

@main struct LinkedStorageCheck {
  static func main() async throws {
    let fm = FileManager.default, id = UUID().uuidString
    let suite = "local.aether.Test." + id
    let settings = UserDefaults(suiteName: suite)!
    let base = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(id, isDirectory: true)
    let notebook = base.appendingPathComponent("Term one", isDirectory: true)
    let drives = base.appendingPathComponent("Library/CloudStorage", isDirectory: true)
    let one = drives.appendingPathComponent("OneDrive-Study", isDirectory: true)
    let google = drives.appendingPathComponent("GoogleDrive-student", isDirectory: true)
    let myDrive = google.appendingPathComponent("My Drive", isDirectory: true)
    for u in [one, myDrive, notebook] { try fm.createDirectory(at: u, withIntermediateDirectories: true) }
    defer { try? fm.removeItem(at: base); settings.removePersistentDomain(forName: suite) }
    for value in [myDrive.path, myDrive.absoluteString, myDrive.path + "/../My Drive"] {
      precondition(NotebookTransfer.localPath(value)?.path == myDrive.path)
    }
    for invalid in ["https://example.com/note", "file://server/share", "relative.md", "//host/drive", "", "/bad\0name"] {
      precondition(NotebookTransfer.localPath(invalid) == nil)
    }
    let accounts = StorageProvider.locations(home: base)
    precondition(accounts.count == 2)
    precondition(StorageProvider.source(of: myDrive, in: accounts) == .google)
    precondition(StorageProvider.source(of: drives.appendingPathComponent("OneDrive-StudyOther"), in: accounts) == .other)
    for folder in [one, google, myDrive] {
      do { _ = try NotebookTransfer.checkFolder(folder, locations: accounts); fatalError("Whole drive") }
      catch StorageIssue.root {}
    }
    _ = try NotebookTransfer.checkFolder(one, locations: accounts, destination: true)
    func write(_ value: String, _ relative: String) throws {
      let url = notebook.appendingPathComponent(relative)
      try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(value.utf8).write(to: url)
    }
    try write("private", ".aether/index.sqlite")
    try write("old text", ".trash/old.md")
    try write("private", "Lesson.assets/Lectures/notes.md")
    try write("private", "Lesson.assets/Lectures/clip.wav")
    try write("unrelated", "stuff.pdf")
    try write("drawing", "_assets/Whiteboards/frame.engboard")
    try write("image", "Class/_assets/图.png")
    try write("raw", "_assets/other.md")
    let body = "---\r\ntitle: Test\r\n---\r\n\r\n⚡ energy\r\n"
    try write(body, "Class/Intro.md")
    try write("hello", "Lesson.md")
    try fm.createSymbolicLink(at: notebook.appendingPathComponent("skip.md"), withDestinationURL: notebook.appendingPathComponent("Lesson.md"))
    let md = try NotebookTransfer.review(notebook)
    precondition(md.notes == 2 && md.files.count == 2)
    let rich = try NotebookTransfer.review(notebook, assets: true)
    precondition(rich.files.count == 4 && rich.notes == 2)
    do { _ = try rich.copy(to: notebook.appendingPathComponent("Class")); fatalError("Nested copy") }
    catch StorageIssue.nested {}
    let first = try rich.copy(to: one)
    let second = try md.copy(to: one)
    precondition(first != second)
    let incoming = try NotebookTransfer.review(first, assets: true)
    precondition(incoming.files.count == 4)
    precondition(!fm.fileExists(atPath: second.appendingPathComponent("_assets").path))
    let bytes = try Data(contentsOf: first.appendingPathComponent("Class/Intro.md"))
    precondition(bytes == Data(body.utf8))
    precondition(!fm.fileExists(atPath: first.appendingPathComponent("Lesson.assets").path))
    let entry = LinkedNotebook(first, provider: StorageProvider.source(of: first, in: accounts))
    try LinkedNotebook.save([entry,entry], in: settings)
    let items = LinkedNotebook.all(in: settings)
    let resolved = try items[0].resolve()
    precondition(items.count == 1 && items.first?.provider == .oneDrive && resolved.path == first.path)
    try LinkedNotebook.save([], in: settings)
    precondition(LinkedNotebook.all(in: settings).isEmpty && fm.fileExists(atPath: first.path))
    try write("new", "Lesson.md")
    do { _ = try rich.copy(to: one); fatalError("Stale copy") } catch StorageIssue.changed {}
    let remaining = try fm.contentsOfDirectory(atPath: one.path)
    precondition(remaining.count == 2)
    try write("placeholder", ".Future.md.icloud")
    do { _ = try NotebookTransfer.review(notebook); fatalError("Cloud placeholder") } catch StorageIssue.placeholder {}
    print("Linked folder review, offline requirement, two simulated providers, bookmark reopening, byte preservation, opt-in assets, duplicate destinations and changed files passed.")
  }
}
