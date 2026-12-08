import Foundation

struct DailyNotesCalendar {
  let vault: URL
  let folder: URL

  private struct Settings: Decodable {
    let folder: String?
    let format: String?
  }

  enum ConfigurationError: LocalizedError {
    case customFormat(String)
    case invalidFolder
    var errorDescription: String? {
      switch self {
      case .customFormat(let format): "This vault uses the daily-note filename format “\(format)”. Aether Calendar currently opens YYYY-MM-DD notes."
      case .invalidFolder: "Choose a daily-note folder inside the vault in Obsidian’s Daily notes settings."
      }
    }
  }

  init(vault: URL) throws {
    self.vault = NoteFiles.canonical(vault)
    let obsidian = self.vault.appendingPathComponent(".obsidian", isDirectory: true)
    let settings = obsidian.appendingPathComponent("daily-notes.json")
    var directory = FileManager.default.fileExists(atPath: obsidian.path) ? "" : "Daily Notes"
    if FileManager.default.fileExists(atPath: settings.path) {
      try NoteFiles.validate(settings, in: self.vault)
      let options = try JSONDecoder().decode(Settings.self, from: Data(contentsOf: settings))
      if let format = options.format, !format.isEmpty && format != "YYYY-MM-DD" {
        throw ConfigurationError.customFormat(format)
      }
      directory = options.folder ?? ""
    }
    let components = directory.split(separator: "/")
    guard !directory.hasPrefix("/"), !components.contains(where: {
      $0.hasPrefix(".") || $0 == "_assets" || $0.hasSuffix(".assets")
    }) else { throw ConfigurationError.invalidFolder }
    self.folder = components.reduce(self.vault) { $0.appendingPathComponent(String($1), isDirectory: true) }
    try NoteFiles.validate(folder, in: self.vault)
  }

  func filename(for date: Date, timeZone: TimeZone = .current) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
  }

  func page(for date: Date) -> URL {
    folder.appendingPathComponent(filename(for: date) + ".md")
  }

  func openOrCreate(_ date: Date) throws -> URL {
    let url = page(for: date)
    try NoteFiles.validate(url, in: vault)
    if FileManager.default.fileExists(atPath: url.path) {
      _ = try NoteFiles.read(url, in: vault)
      return url
    }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let name = filename(for: date)
    return try NoteFiles.create(vault, in: folder, name: name, text: "# \(name)\n\n", useExisting: true)
  }
}
