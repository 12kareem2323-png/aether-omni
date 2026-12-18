import Foundation

/// Values for a search sheet, not a second copy of lecture data on disk.
struct ClassMatch: Identifiable, Equatable, Sendable {
  enum Kind: String, Sendable { case recording = "Recording", script = "Script", mark = "Marked moment" }
  let id = UUID()
  let page: URL
  let title: String
  let lecture: UUID
  let date: Date
  let kind: Kind
  let excerpt: String
  let query: String
  let seconds: Double?
  let stamp: CatalogFileStamp

  var label: String {
    if let seconds { return kind.rawValue + " · " + LectureDocument.time(seconds) }
    return kind.rawValue
  }

  func validate(in vault: URL) throws {
    try NoteFiles.validate(page, in: vault)
    guard CatalogFileStamp(page) != nil else { throw NoteFileError.changed }
    let url = try LectureFiles(note: page).file("session.json", for: lecture)
    guard CatalogFileStamp(url) == stamp else { throw NoteFileError.changed }
  }
}

/// A search sheet owns one worker. Scan for class folders once, cache a bounded
/// number of frequently searched segments, and discard the buffer on dismissal.
/// Audio never needs to be decoded to search a transcript.
actor ClassSearch {
  private struct Entry {
    let page: URL
    let title: String
    let id: UUID
    let file: URL
  }

  private struct Passage {
    let kind: ClassMatch.Kind
    let body: String
    let start: Double?
  }

  private struct Text {
    let date: Date
    let stamp: CatalogFileStamp
    let passages: [Passage]
    let cost: Int
  }

  private var entries = [Entry]()
  private var cache = [URL: Text]()
  private var bytes = 0
  private let maximumBytes = 16 * 1024 * 1024

  func discover(_ pages: [NoteFile], vault: URL) throws {
    var found: [Entry] = []
    for page in pages {
      try Task.checkCancellation()
      let assets = page.url.deletingPathExtension().appendingPathExtension("assets")
      guard FileManager.default.fileExists(atPath: assets.path),
            (try? NoteFiles.validate(page.url, in: vault)) != nil else { continue }
      let files = LectureFiles(note: page.url)
      for id in (try? files.list()) ?? [] {
        guard let url = try? files.file("session.json", for: id) else { continue }
        found.append(Entry(page: page.url, title: page.title, id: id, file: url))
      }
    }
    entries = found
    cache.removeAll()
    bytes = 0
  }

  private func data(for entry: Entry) -> Text? {
    guard let checked = try? LectureFiles(note: entry.page).file("session.json", for: entry.id),
          checked == entry.file, let stamp = CatalogFileStamp(checked) else {
      if let old = cache.removeValue(forKey: entry.file) { bytes -= old.cost }
      return nil
    }
    if let existing = cache[checked], existing.stamp == stamp { return existing }
    if let old = cache.removeValue(forKey: checked) { bytes -= old.cost }
    guard let doc = try? LectureFiles(note: entry.page).load(entry.id), CatalogFileStamp(checked) == stamp else { return nil }
    var rows = (doc.moments ?? []).map { Passage(kind: .mark, body: $0.title, start: $0.seconds) }
    let voice = doc.transcript.isEmpty ? doc.checkpoint?.transcript ?? [] : doc.transcript
    rows += LectureDocument.passages(voice).map { Passage(kind: .recording, body: $0.text, start: $0.start) }
    for line in doc.script.split(whereSeparator: \.isNewline) {
      rows.append(Passage(kind: .script, body: String(line), start: nil))
    }
    let cost = rows.reduce(0) { $0 + 96 + $1.body.utf8.count }
    let result = Text(date: doc.started, stamp: stamp, passages: rows, cost: cost)
    if bytes + cost <= maximumBytes {
      bytes += cost
      cache[checked] = result
    }
    return result
  }

  func find(_ query: String, in vault: URL, limit: Int = 80) throws -> [ClassMatch] {
    let phrase = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !phrase.isEmpty, phrase.utf8.count <= 4096, limit > 0 else { return [] }
    var matches: [ClassMatch] = []
    for entry in entries {
      try Task.checkCancellation()
      guard (try? NoteFiles.validate(entry.page, in: vault)) != nil,
            CatalogFileStamp(entry.page) != nil, let text = data(for: entry) else { continue }
      for row in text.passages {
        try Task.checkCancellation()
        guard let range = row.body.range(of: phrase, options: [.caseInsensitive, .diacriticInsensitive]) else { continue }
        let left = row.body[..<range.lowerBound].suffix(54)
        let right = row.body[range.lowerBound...].prefix(176)
        let snippet = (left.startIndex == row.body.startIndex ? "" : "…") + left + right + (right.endIndex == row.body.endIndex ? "" : "…")
        matches.append(ClassMatch(page: entry.page, title: entry.title, lecture: entry.id, date: text.date,
                                  kind: row.kind, excerpt: String(snippet), query: phrase, seconds: row.start, stamp: text.stamp))
        if matches.count >= limit { return matches }
      }
    }
    return matches
  }
}
