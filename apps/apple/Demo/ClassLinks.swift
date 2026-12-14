import Foundation

/// Only short, attributable class excerpts belong in the semantic catalogue.
/// A lecture can produce useful links even if the student only wrote a title.
struct ClassPassage: Sendable, Equatable {
  let session: UUID
  let date: Date
  let file: URL
  let stamp: CatalogFileStamp
  let label: String
  let words: String
  let seconds: Double?

  func isCurrent(note: URL) -> Bool {
    let url = try? LectureFiles(note: note).file("session.json", for: session)
    return file == url && CatalogFileStamp(file) == stamp
  }

  /// Reuse the search destination so playback stays paused at the quoted
  /// moment. A class edited since the map was built must be looked up again.
  func destination(page: URL, title: String, vault: URL) throws -> ClassMatch {
    let match = ClassMatch(page: page, title: title, lecture: session, date: date,
                           kind: seconds == nil ? .script : .recording, excerpt: words,
                           query: words, seconds: seconds, stamp: stamp)
    try match.validate(in: vault)
    guard isCurrent(note: page) else { throw NoteFileError.changed }
    return match
  }

  static func recent(note: URL, startingWith preferred: UUID? = nil) -> [Self] {
    let store = LectureFiles(note: note)
    let folder = note.deletingPathExtension().appendingPathExtension("assets")
    guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
    var sessions = (try? store.list()) ?? []
    if let preferred {
      sessions.removeAll { $0 == preferred }
      sessions.insert(preferred, at: 0)
    }
    var samples: [Self] = []
    var seen: Set<String> = []
    for id in sessions.prefix(3) {
      guard !Task.isCancelled, let url = try? store.file("session.json", for: id),
            let stamp = CatalogFileStamp(url), let doc = try? store.load(id),
            doc.transcriptionPending != true, CatalogFileStamp(url) == stamp else { continue }
      for point in doc.points where point.topic == .account {
        let source = point.source
        guard source.id.hasPrefix("V") || source.id.hasPrefix("S"),
              let words = MarkdownBlock.parse(source.body).first?.ideaText,
              !KnowledgeConnections.words(words).isEmpty,
              seen.insert(words).inserted else { continue }
        samples.append(Self(session: id, date: doc.started, file: url, stamp: stamp, label: source.label,
                            words: words, seconds: source.seconds))
        if samples.count >= 8 { return samples }
      }
    }
    return samples
  }
}

extension NoteFile {
  var searchableIdeas: [String] { ideaPassages + classPassages.map(\.words) }
}

extension IdeaMatch {
  func evidenceIsCurrent(from note: URL) -> Bool {
    (sourceClass?.isCurrent(note: note) ?? true) && (targetClass?.isCurrent(note: page.url) ?? true)
  }
}

extension ContextLinkChoice {
  /// Use the original paragraph for ordinary notes. Class-only evidence has
  /// no line to attach to, so put its reference at the end, outside fences.
  static func placement(for match: IdeaMatch, in blocks: [MarkdownBlock]) -> MarkdownBlock? {
    if let line = MarkdownBlock.ideaBlocks(in: blocks).first(where: { $0.ideaText == match.source }) { return line }
    guard match.sourceClass != nil, let last = blocks.last, !last.isCode else { return nil }
    return last
  }

  /// Resolve each destination against the live catalogue at commit time.
  /// Apply edits from bottom to top to preserve original UTF-16 positions.
  static func joined(_ choices: [Self], source: String, current: URL, index: WikiLinkIndex,
                     protecting caretBlock: Int? = nil) -> String {
    var output = source
    var footer: [String] = []
    for choice in choices.reversed().sorted(by: { $0.passage.id > $1.passage.id }) {
      let reference = WikiCompletion.link(to: choice.target, from: current, in: index)
      guard index.resolveGenerated(reference, from: current) == choice.target.url else { continue }
      if let caretBlock, choice.passage.id < caretBlock {
        // Inserting before a live NSTextView changes its Markdown offset and
        // would close it. Keep the source paragraphs in place and put the
        // reference below the writing area. Why? still shows the exact evidence.
        let marker = choice.idea == nil ? MarkdownBlock.referenceMarker : MarkdownBlock.semanticMarker
        footer.append(marker + reference)
      } else {
        output = choice.materialize(in: output, link: reference)
      }
    }
    if !footer.isEmpty, MarkdownBlock.parse(output).last?.isCode == false {
      let eol = output.first(where: \.isNewline).map(String.init) ?? "\n"
      let pad = output.hasSuffix(eol + eol) ? eol : eol + eol
      output += pad + footer.reversed().joined(separator: eol + eol) + eol
    }
    return output
  }
}
