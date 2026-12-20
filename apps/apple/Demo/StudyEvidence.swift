import CryptoKit
import Foundation

/// A search snippet is formatted by the index. Only a contiguous slice read
/// from the current document can enter the user's clipboard as a quotation.
struct StudyEvidence: Equatable, Sendable {
  struct Asset: Equatable, Sendable {
    let url: URL
    let stamp: CatalogFileStamp
  }
  let text: String
  let locator: String
  let assets: [Asset]
  var pdf: URL? { assets.first { $0.url.pathExtension == "pdf" }?.url }

  func validate(in vault: URL) throws {
    for asset in assets {
      try NoteFiles.validate(asset.url, in: vault)
      guard CatalogFileStamp(asset.url) == asset.stamp else { throw NoteFileError.changed }
    }
  }

  private static func clip(_ text: Substring, match: Range<String.Index>) -> Substring? {
    // Keep a bounded, literal range. Never splice fragments or invent ellipses.
    // An arbitrary character cutoff can turn −19.815 into 9.815 or 19.8.
    // Shorten at whitespace on both sides, or decline an overlong token.
    var start = text[..<match.lowerBound].suffix(160).startIndex
    if start != text.startIndex && !text[text.index(before: start)].isWhitespace {
      guard let boundary = text[start..<match.lowerBound].firstIndex(where: \.isWhitespace) else {
        return nil
      }
      start = text.index(after: boundary)
    }
    var piece = text[start...].prefix(520)
    if piece.endIndex < text.endIndex && !text[piece.endIndex].isWhitespace {
      guard let boundary = piece.lastIndex(where: \.isWhitespace) else { return nil }
      piece = piece[..<boundary]
    }
    guard !piece.isEmpty, piece.endIndex >= match.upperBound, piece.utf8.count <= 4096 else { return nil }
    return piece
  }

  private static func lineNumber(in text: String, at index: String.Index) -> Int {
    var count = 1
    var cr = false
    for byte in text[..<index].utf8 {
      if byte == 13 || byte == 10 && !cr { count += 1 }
      cr = byte == 13
    }
    return count
  }

  /// FTS locates the paragraph, sometimes a multiline one. Select the line
  /// with the requested word, not a line containing it as a substring.
  private static func noteMatch(_ needle: String, in window: Substring,
                                indexed: Bool) -> Range<String.Index>? {
    guard indexed else { return window.range(of: needle, options: .literal) }
    func token(_ ch: Character) -> Bool {
      guard let scalar = ch.unicodeScalars.first else { return false }
      switch scalar.properties.generalCategory {
      case .lowercaseLetter, .uppercaseLetter, .titlecaseLetter, .modifierLetter,
           .otherLetter, .decimalNumber, .letterNumber, .otherNumber, .privateUse,
           .otherSymbol, .modifierSymbol: return true
      default: return false
      }
    }
    let atStart = needle.first.map(token) == true
    let atEnd = needle.last.map(token) == true
    var rest = window
    while !rest.isEmpty, let match = rest.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) {
      guard !match.isEmpty else { return nil }
      let left = !atStart || match.lowerBound == window.startIndex || !token(window[window.index(before: match.lowerBound)])
      let right = !atEnd || match.upperBound == window.endIndex || !token(window[match.upperBound])
      if left && right { return match }
      rest = window[window.index(after: match.lowerBound)...]
    }
    return nil
  }

  static func note(_ source: StudySource, text: String, in vault: URL) throws -> Self? {
    guard source.offset >= 0,
          let utf16 = text.utf16.index(text.utf16.startIndex, offsetBy: source.offset, limitedBy: text.utf16.endIndex),
          let start = String.Index(utf16, within: text) else { return nil }
    let needle = source.lookup ?? source.excerpt
    guard !needle.isEmpty else { return nil }
    // The search index supplies a *paragraph* offset. A match can be on a
    // wrapped line, in a table or in an OCR fence. Never look in the next
    // paragraph to repair an unmatched normalised search.
    let area = text[start...].prefix(32_768)
    let windowEnd = area.range(of: #"\R[ \t]*\R"#, options: .regularExpression)?.lowerBound ?? area.endIndex
    let window = text[start..<windowEnd]
    guard let match = noteMatch(needle, in: window, indexed: source.lookup != nil) else { return nil }
    let lower = text[..<match.lowerBound].lastIndex(where: \.isNewline).map({ text.index(after: $0) }) ?? text.startIndex
    let upper = text[match.upperBound...].firstIndex(where: \.isNewline) ?? text.endIndex
    guard let literal = clip(text[lower..<upper], match: match) else { return nil }
    let line = lineNumber(in: text, at: literal.startIndex)
    let lastLine = line + literal.filter(\.isNewline).count
    let location = line == lastLine ? "Line \(line)" : "Lines \(line)–\(lastLine)"
    let dir = source.page.deletingLastPathComponent().appendingPathComponent("_assets", isDirectory: true)
    let mapURL = dir.appendingPathComponent("page-map.json")
    if text.contains("[Original PDF](_assets/original.pdf)") {
      // If a document changed after import, do not guess its PDF location.
      guard let associated = try? PDFLocator.find(literal, in: text, mapURL: mapURL, vault: vault) else { return nil }
      let label = associated.ocr ? "OCR · verify on PDF p. \(associated.page)" : "PDF extraction · p. \(associated.page)"
      return .init(text: String(literal), locator: label + " · " + location, assets: associated.assets)
    }
    return .init(text: String(literal), locator: location, assets: [])
  }

  static func lecture(_ match: ClassMatch, in vault: URL) throws -> Self? {
    try match.validate(in: vault)
    let file = try LectureFiles(note: match.page).load(match.lecture)
    let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
    guard !match.query.isEmpty else { return nil }
    let date = match.date.formatted(date: .abbreviated, time: .shortened)
    switch match.kind {
    case .recording:
      let voice = file.transcript.isEmpty ? file.checkpoint?.transcript ?? [] : file.transcript
      // A display sentence can span Whisper segments. Never join those
      // segments and present the resulting string as one original segment.
      guard let time = match.seconds, time.isFinite, time >= 0 else { return nil }
      let rows = voice.filter { $0.start == time && $0.text.range(of: match.query, options: options) != nil }
      guard rows.count == 1, let text = rows.first?.text, let range = text.range(of: match.query, options: options),
            let literal = clip(text[...], match: range) else { return nil }
      return .init(text: String(literal),
        locator: "Auto-transcript · \(LectureDocument.time(time)) · \(date)", assets: [])
    case .mark:
      let rows = (file.moments ?? []).filter {
        $0.seconds == match.seconds && $0.title.range(of: match.query, options: options) != nil
      }
      guard rows.count == 1, let row = rows.first, row.seconds >= 0, row.seconds.isFinite else { return nil }
      return .init(text: row.title, locator: "Bookmark · \(LectureDocument.time(row.seconds)) · \(date)", assets: [])
    case .script:
      let rows = file.script.split(whereSeparator: \.isNewline).filter {
        $0.range(of: match.query, options: options) != nil
      }
      guard rows.count == 1, let line = rows.first, let range = line.range(of: match.query, options: options),
            let literal = clip(line, match: range) else { return nil }
      let number = lineNumber(in: file.script, at: literal.startIndex)
      return .init(text: String(literal), locator: "Script · line \(number) · \(date)", assets: [])
    }
  }

  private struct PDFLocator: Decodable {
    struct Span: Decodable { let page, start, end: Int; let ocr: Bool }
    let version: Int
    let note_sha256, original_sha256: String
    let pages: [Span]

    private static func hex(_ data: SHA256.Digest) -> String {
      data.map { String(format: "%02x", $0) }.joined()
    }
    static func find(_ piece: Substring, in text: String, mapURL: URL, vault: URL) throws
      -> (page: Int, ocr: Bool, assets: [Asset]) {
      let original = mapURL.deletingLastPathComponent().appendingPathComponent("original.pdf")
      try NoteFiles.validate(original, in: vault)
      try NoteFiles.validate(mapURL, in: vault)
      guard let pdf = CatalogFileStamp(original), let map = CatalogFileStamp(mapURL),
            map.size <= 2_000_000, pdf.size <= 128 * 1024 * 1024 else { throw NoteFileError.changed }
      let index = try JSONDecoder().decode(Self.self, from: NoteFiles.readBytes(mapURL, in: vault))
      guard index.version == 1, index.pages.count <= 16_384,
            index.note_sha256 == hex(SHA256.hash(data: Data(text.utf8))) else { throw NoteFileError.changed }
      let lower = text.utf8.distance(from: text.startIndex, to: piece.startIndex)
      let upper = lower + piece.utf8.count
      var priorPage = 0, priorEnd = 0
      var found: Span?
      for span in index.pages {
        guard span.page > 0, span.page >= priorPage, span.start >= priorEnd, span.end > span.start,
              span.end <= text.utf8.count else { throw NoteFileError.changed }
        if span.start <= lower && span.end >= upper { found = span }
        priorPage = span.page
        priorEnd = span.end
      }
      guard let span = found else { throw NoteFileError.changed }
      let file = try FileHandle(forReadingFrom: original)
      defer { try? file.close() }
      var digest = SHA256()
      var size = 0
      while let bytes = try file.read(upToCount: 256 * 1024), !bytes.isEmpty {
        try Task.checkCancellation()
        size += bytes.count
        guard size <= pdf.size else { throw NoteFileError.changed }
        digest.update(data: bytes)
      }
      guard size == pdf.size, hex(digest.finalize()) == index.original_sha256,
            CatalogFileStamp(original) == pdf, CatalogFileStamp(mapURL) == map else { throw NoteFileError.changed }
      return (span.page, span.ocr, [.init(url: original, stamp: pdf), .init(url: mapURL, stamp: map)])
    }
  }
}

extension StudySource {
  /// Re-read immediately before copy. The display snapshot is never the
  /// clipboard authority, including when a file has moved or been edited.
  func citation(in vault: URL) throws -> String {
    try validate(in: vault)
    guard let evidence else { throw NoteFileError.changed }
    let current: StudyEvidence?
    if let lesson {
      current = try StudyEvidence.lecture(lesson, in: vault)
    } else {
      current = try StudyEvidence.note(self, text: NoteFiles.read(page, in: vault).0, in: vault)
    }
    guard let current, current == evidence,
          current.text.utf8.elementsEqual(evidence.text.utf8) else { throw NoteFileError.changed }
    try validate(in: vault)
    return current.text + "\n\n— " + path + " · " + current.locator
  }
}
