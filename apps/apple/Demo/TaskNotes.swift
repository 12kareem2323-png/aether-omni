import Foundation

struct TaskNoteRecord {
  struct Issue: LocalizedError {
    let reason: String
    init(_ reason: String) { self.reason = reason }
    var errorDescription: String? { reason }
  }
  private struct Entry {
    let start: Date
    var end: Date?
    let startLine: Int
  }
  let due: String
  let done: Bool
  private let lines: [Substring]
  private let closing: Int
  private let timerKey: Int?
  private let statusKey: Int?
  private let entries: [Entry]
  private let editableTimer: Bool
  var canTrack: Bool { editableTimer && (!done || running) }
  var running: Bool { entries.last.map { $0.end == nil } ?? false }

  static func day(_ date: Date) -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = Calendar(identifier: .gregorian); f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"
    return f.string(from: date)
  }

  static func create(title raw: String, due: Date, vault: URL) throws -> URL {
    let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, title.utf8.count <= 150, !title.hasPrefix("."),
      !title.contains(where: { "/\\:".contains($0) || $0.isNewline || $0.isASCII && $0.asciiValue! < 32 })
    else { throw Issue("Use a short task name without slashes, colons or line breaks.") }
    let folder = vault.appendingPathComponent("Tasks", isDirectory: true)
    try NoteFiles.validate(folder, in: vault)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return try NoteFiles.create(vault, in: folder, name: title,
      text: "---\ntags: [task]\nstatus: open\ndue: \(day(due))\ntimeEntries: []\n---\n\n# \(title)\n\n")
  }

  init?(_ text: String) {
    guard text.hasPrefix("---") || text.hasPrefix("\u{feff}---") else { return nil }
    let rows = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    guard rows.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff} ")) == "---",
          let close = rows.indices.dropFirst().first(where: { rows[$0] == "---" || rows[$0] == "..." }) else { return nil }
    func value(_ s: Substring) -> String {
      s.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
    }
    func childLines(_ index: Int) -> Range<Int> {
      let start = index + 1
      let stop = (start..<close).first { !rows[$0].isEmpty && rows[$0].first?.isWhitespace != true && !rows[$0].hasPrefix("- ") } ?? close
      return start..<stop
    }
    let keys = 1..<close
    guard let tags = keys.first(where: { rows[$0].hasPrefix("tags:") }) else { return nil }
    let topTags = rows[tags].dropFirst(5).trimmingCharacters(in: CharacterSet(charactersIn: " []\t"))
      .split(separator: ",").map(value)
    guard topTags.contains("task") || childLines(tags).contains(where: {
      rows[$0].trimmingCharacters(in: .whitespaces).firstMatch(of: /^- ["']?task["']?$/) != nil
    }) else { return nil }
    let date = keys.first(where: { rows[$0].hasPrefix("due:") }).map { value(rows[$0].dropFirst(4)) } ?? ""
    due = String(date.prefix(10))
    statusKey = keys.first { rows[$0].hasPrefix("status:") }
    done = statusKey.map { ["done","completed"].contains(value(rows[$0].dropFirst(7))) } ?? false
    timerKey = keys.first { rows[$0].hasPrefix("timeEntries:") }
    var parsed: [Entry] = [], editable = true
    if let timerKey {
      let rest = value(rows[timerKey].dropFirst(12))
      editable = rest.isEmpty || rest == "[]"
      let iso = ISO8601DateFormatter(), fractional = ISO8601DateFormatter()
      fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      func stamp(_ field: Substring) -> Date? { iso.date(from: value(field)) ?? fractional.date(from: value(field)) }
      for i in childLines(timerKey) {
        let field = rows[i].trimmingCharacters(in: .whitespaces)
        if field.hasPrefix("- startTime:"), let start = stamp(field.dropFirst(12)) {
          parsed.append(Entry(start: start, end: nil, startLine: i))
        } else if field.hasPrefix("endTime:"), let j = parsed.indices.last,
                  parsed[j].end == nil, let end = stamp(field.dropFirst(8)) {
          parsed[j].end = end
        } else if !field.isEmpty && !field.hasPrefix("#") { editable = false }
      }
      editable = editable && parsed.dropLast().allSatisfy { $0.end != nil }
    }
    self.lines = rows; closing = close; entries = parsed
    editableTimer = editable && keys.filter { rows[$0].hasPrefix("timeEntries:") }.count <= 1
  }

  func elapsed(at now: Date) -> TimeInterval {
    entries.reduce(0) { $0 + max(0, ($1.end ?? now).timeIntervalSince($1.start)) }
  }

  func togglingTimer(in text: String, at now: Date = .now) throws -> String {
    guard canTrack else { throw Issue("This task is complete or uses a timer format Aether cannot edit.") }
    // Ranges belong to the same immutable snapshot from which this record was read.
    guard let base = lines.first?.base, base.utf8.elementsEqual(text.utf8) else { throw NoteFileError.changed }
    let newline = text.first(where: \.isNewline).map(String.init) ?? "\n"
    let stamp = ISO8601DateFormatter().string(from: now)
    var result = text
    if running, let last = entries.last {
      guard now >= last.start else { throw Issue("The clock is earlier than the start of this timer.") }
      let line = lines[last.startLine]
      let indent = line.prefix(while: \.isWhitespace)
      result.insert(contentsOf: newline + indent + "  endTime: " + stamp, at: line.endIndex)
    } else if let timerKey {
      let row = lines[timerKey]
      let indentation = entries.first.map { String(lines[$0.startLine].prefix(while: \.isWhitespace)) } ?? "  "
      let entry = indentation + "- startTime: " + stamp
      if row.dropFirst(12).trimmingCharacters(in: .whitespaces) == "[]" {
        result.replaceSubrange(row.startIndex..<row.endIndex, with: "timeEntries:" + newline + entry)
      } else {
        var after = timerKey + 1
        while after < closing && (lines[after].isEmpty || lines[after].first?.isWhitespace == true || lines[after].hasPrefix("- ")) { after += 1 }
        result.insert(contentsOf: entry + newline, at: lines[after].startIndex)
      }
    } else {
      result.insert(contentsOf: "timeEntries:" + newline + "  - startTime: " + stamp + newline, at: lines[closing].startIndex)
    }
    return result
  }
}
