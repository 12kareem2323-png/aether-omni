import Foundation

@main struct DailyNotesCalendarCheck {
  static func main() async throws {
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let calendar = try DailyNotesCalendar(vault: root)
    let day = ISO8601DateFormatter().date(from: "2024-02-29T00:15:00Z")!
    precondition(calendar.filename(for: day, timeZone: TimeZone(identifier: "UTC")!) == "2024-02-29")
    precondition(calendar.filename(for: day, timeZone: TimeZone(identifier: "America/Los_Angeles")!) == "2024-02-28")
    let pages = try await withThrowingTaskGroup(of: URL.self) { group in
      for _ in 0..<8 { group.addTask { try calendar.openOrCreate(day) } }
      var result = Set<URL>()
      for try await url in group { result.insert(url) }
      return result
    }
    precondition(pages == [calendar.page(for: day)])
    let file = calendar.page(for: day)
    let body = Data("# My own title\r\n\r\n- [x] Keep this\r\n".utf8)
    try body.write(to: file)
    _ = try calendar.openOrCreate(day)
    let retained = try Data(contentsOf: file)
    let names = try FileManager.default.contentsOfDirectory(atPath: calendar.folder.path)
    precondition(retained == body && names == [file.lastPathComponent])
    let config = root.appendingPathComponent(".obsidian", isDirectory: true)
    try FileManager.default.createDirectory(at: config, withIntermediateDirectories: false)
    let settings = config.appendingPathComponent("daily-notes.json")
    try Data(#"{"folder":"Journal/Daily","format":"YYYY-MM-DD"}"#.utf8).write(to: settings)
    let custom = try DailyNotesCalendar(vault: root)
    let nested = try custom.openOrCreate(day)
    precondition(nested.path.contains("/Journal/Daily/"))
    try Data(#"{"folder":"../outside"}"#.utf8).write(to: settings)
    do { _ = try DailyNotesCalendar(vault: root); fatalError("Accepted an outside folder") }
    catch DailyNotesCalendar.ConfigurationError.invalidFolder {}
    try Data(#"{"format":"dddd"}"#.utf8).write(to: settings)
    do { _ = try DailyNotesCalendar(vault: root); fatalError("Created a duplicate under another date format") }
    catch DailyNotesCalendar.ConfigurationError.customFormat {}
    print("PASS calendar local date, concurrent creation, preserved edits, Obsidian folder and unsupported configuration")
  }
}
