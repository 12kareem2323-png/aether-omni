import Foundation

extension Notification.Name {
  static let lectureFilesDidSave = Notification.Name("Aether.LectureFilesDidSave")
}


struct LectureUtterance: Codable, Sendable {
  let start: Double
  let text: String
}

struct LectureEvidence: Codable, Identifiable, Sendable, Equatable {
  let id: String
  let label: String
  let text: String
  let seconds: Double?
}

enum LectureTopic: String, CaseIterable, Codable, Sendable {
  case account = "What happened"
  case expectation = "Instructions and expectations"
  case action = "Next actions"

  /// Shared by the lecture timeline and note recap. The matcher only labels
  /// a passage. It never creates reminders or changes a task on its own.
  static func classify(_ words: String) -> Self {
    let key = words.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if key.firstMatch(of: /^(?:[-+*]|\d+[.)])\s+\[x\]/) != nil { return .account }
    if key.firstMatch(of: /^(?:[-+*]|\d+[.)])\s+\[ \]\s*\S/) != nil { return .action }
    let content = key.replacingOccurrences(of: #"^(?:[-+*]|\d+[.)])\s+"#, with: "", options: .regularExpression)
    if content.firstMatch(of: /^(?:please\s+)?(?:submit|complete|read|review|prepare|write|check|bring|practise|practice|revise|finish|hand in|remember to|upload|measure|calculate|email|send|compare|summarise|summarize|collect|schedule|book a|follow up|return the|draft the|research the|print the|todo)\b|\b(?:action item|homework|next step|(?:we|you|i) (?:need|have) to)\b/) != nil {
      return .action
    }
    if key.firstMatch(of: /\b(?:should|must|required|expect|expects|expected|deadline|due|will be on|criteria|remember|you will need)\b/) != nil {
      return .expectation
    }
    return .account
  }
}

struct LecturePoint: Codable, Identifiable, Sendable, Equatable {
  let topic: LectureTopic
  let source: LectureEvidence
  var id: String { source.id }
}

extension LectureEvidence {
  /// Preserve the raw text and IDs for transcript playback and reminder
  /// deduplication. Do not show two list markers for a Markdown task.
  var body: String {
    text.replacingOccurrences(of: #"^[-*]\s+(\[[ xX]\]\s+)?"#, with: "", options: .regularExpression)
  }
}

struct LectureMoment: Codable, Sendable, Identifiable, Equatable {
  let id: UUID
  let seconds: Double
  let title: String

  init(at seconds: Double, label: String) {
    id = UUID()
    self.seconds = seconds.isFinite ? max(0, min(86_400, seconds)) : 0
    let words = label.prefix(500).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    title = String((words.isEmpty ? "Review this part" : words).prefix(120))
  }
}

struct LectureCheckpoint: Codable, Sendable {
  let fingerprint: String
  let nextFrame: Int64
  let transcript: [LectureUtterance]
}

struct LectureDocument: Codable, Identifiable, Sendable {
  var id = UUID()
  var started = Date()
  var script = ""
  var transcript: [LectureUtterance] = []
  var points: [LecturePoint] = []
  var reminderIDs: [String: String] = [:]
  var audioSeconds: Double = 0
  // Optional so older session.json files remain readable.
  var moments: [LectureMoment]?
  var transcriptionPending: Bool?
  var checkpoint: LectureCheckpoint?
  var recordingIssue: String?
  var importedAudioName: String?
  var usesRecoveredAudio: Bool?
  var needsAudioRecovery: Bool { transcriptionPending == true && audioSeconds == 0 }
  var noteSnapshot = ""
  var synopsis: LectureSynopsis?
  var summaryIssue: String?

  static func time(_ seconds: Double) -> String {
    let value = Int(max(0, min(60 * 60 * 24, seconds)))
    return String(format: "%02d:%02d", value / 60, value % 60)
  }

  /// Whisper cuts at acoustic boundaries, including the middle of a sentence.
  /// Join adjacent fragments for analysis only. Keep raw lines for playback,
  /// and attach each sentence to the chunk containing its first spoken words.
  static func passages(_ voice: [LectureUtterance]) -> [LectureUtterance] {
    var results: [LectureUtterance] = []
    var buffer = ""
    // Offsets, not string indices, survive mutation of the buffer.
    var times: [(Int, Double)] = []
    func flush() {
      guard !buffer.isEmpty else { return }
      var offset = 0
      let source = buffer as NSString
      for line in sentences(buffer) {
        let range = source.range(of: line, options: .literal, range: NSRange(location: offset, length: source.length - offset))
        guard range.location != NSNotFound else { continue }
        offset = NSMaxRange(range)
        // An English instruction after a comma can belong to the next topic.
        // Split at the command, leaving the original numerical values intact.
        let slices = line.split(separator: /,\s+(?=(?:remember to|you need to|we need to|please submit|please bring)\b)/.ignoresCase())
        var start = range.location
        for part in slices {
          let clean = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
          guard !clean.isEmpty else { continue }
          let found = source.range(of: clean, options: .literal, range: NSRange(location: start, length: offset - start))
          let at = found.location == NSNotFound ? start : found.location
          let begin = times.last(where: { $0.0 <= at })?.1 ?? 0
          results.append(.init(start: begin, text: clean))
          start = min(offset, at + clean.utf16.count)
        }
      }
      times.removeAll(keepingCapacity: true)
      buffer.removeAll(keepingCapacity: true)
    }
    for chunk in voice {
      let value = chunk.text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !value.isEmpty, chunk.start.isFinite, chunk.start >= 0 else { continue }
      if let prior = times.last, chunk.start - prior.1 > 15 || chunk.start < prior.1 ||
        buffer.utf8.count + value.utf8.count > 700 || buffer.last.map({ ".!?。！？".contains($0) }) == true {
        flush()
      }
      if !buffer.isEmpty { buffer += " " }
      times.append((buffer.utf16.count, chunk.start))
      buffer += value
    }
    flush()
    return results
  }

  static func brief(note: String, script: String, voice: [LectureUtterance]) -> [LecturePoint] {
    struct Candidate {
      let evidence: LectureEvidence
      let score: Double
      let phase: Int
      let source: String
      let progress: Double
    }

    // Score topic-specific vocabulary in two streaming passes. Permanent storage is bounded
    // by vocabulary size and by three time windows per topic and source.
    let stop: Set<String> = ["this", "that", "than", "then", "with", "from", "they", "their", "have", "will", "about", "into", "some", "today", "there", "your", "what", "when", "been", "were", "which", "next"]
    func terms(_ text: String) -> Set<String> {
      Set(text.lowercased().split { !$0.isLetter }.lazy.filter { $0.count >= 4 }.map(String.init)).subtracting(stop)
    }
    typealias Visit = (String, String, String, String, Double?, Double) -> Void
    let spoken = passages(voice)
    // Ignore navigation rows and the blank Quick Class scaffold. A wiki-link,
    // date or a "submit" inside a code block is not a teacher instruction.
    // Retain one newline per omitted line so source numbers remain useful.
    let raw = MarkdownBlock.parse(note)
    let scaffold = MarkdownBlock.classScaffold(in: raw)
    var inComment = false
    let workingNote = raw.map { block -> String in
      let clean = block.source.trimmingCharacters(in: .whitespaces)
      guard !block.isCode, block.generatedReference == nil else { return "" }
      if inComment || clean.contains("<!--") {
        inComment = !clean.contains("-->")
        return ""
      }
      if scaffold.contains(block.id) { return "" }
      return block.source
    }.joined(separator: "\n")
    func visit(_ action: @escaping Visit) {
      func lines(_ text: String, prefix: String, name: String) {
        var n = 0
        let size = max(1, text.utf8.count)
        var location = 0
        text.enumerateLines { raw, _ in
          n += 1
          let fraction = min(1, Double(location) / Double(size))
          location += raw.utf8.count + 1
          let line = raw.trimmingCharacters(in: .whitespaces)
          guard !line.hasPrefix("#"), !line.hasPrefix("!["), !line.hasPrefix("```") else { return }
          for (part, sentence) in sentences(line).enumerated() {
            action(prefix, "\(prefix)\(n).\(part + 1)", "\(name) · line \(n)", sentence, nil, fraction)
          }
        }
      }
      let first = spoken.first?.start ?? 0
      let duration = max(0, (spoken.last?.start ?? 0) - first)
      for (n, phrase) in spoken.enumerated() {
        let fraction = duration > 0 ? (phrase.start - first) / duration : Double(n) / Double(max(1, spoken.count - 1))
        action("V", "V\(n + 1).1", "Recording · \(time(phrase.start))", phrase.text, phrase.start, min(1, max(0, fraction)))
      }
      lines(script, prefix: "S", name: "Script")
      lines(workingNote, prefix: "N", name: "Note")
    }
    var frequency: [String: Int] = [:]
    visit { _, _, _, text, _, _ in
      for term in terms(text) where frequency[term] != nil || frequency.count < 8192 {
        frequency[term, default: 0] += 1
      }
    }
    var candidates: [LectureTopic: [String: Candidate]] = [:]
    visit { source, id, label, text, time, position in
      let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !words.isEmpty, words.rangeOfCharacter(from: .letters) != nil else { return }
      let key = words.lowercased()
      let topic = LectureTopic.classify(key)
      let vocabulary = terms(words)
      var score = vocabulary.reduce(0.0) { $0 + 1 / sqrt(Double(frequency[$1] ?? 1)) } / sqrt(Double(max(1, vocabulary.count)))
      let phase = min(2, Int(position * 3))
      if topic == .account {
        score += 0.2 * (1 - abs(position - (Double(phase) + 0.5) / 3))
      } else {
        score += position * 0.8
        if key.range(of: #"\b(deadline|due|before|by|friday|thursday|wednesday|tuesday|monday|tomorrow|assignment|homework|submit)\b"#, options: .regularExpression) != nil { score += 2 }
      }
      let slot = source + String(phase)
      if let existing = candidates[topic]?[slot], existing.score > score { return }
      let citation = LectureEvidence(id: id, label: label, text: String(words.prefix(700)), seconds: time)
      candidates[topic, default: [:]][slot] = Candidate(evidence: citation, score: score, phase: phase, source: source, progress: position)
    }
    return LectureTopic.allCases.flatMap { topic in
      let all = Array(candidates[topic, default: [:]].values)
      var chosen: [Candidate] = []
      func pick(_ available: [Candidate]) {
        let ranked = available.sorted {
          $0.score == $1.score ? $0.evidence.id < $1.evidence.id : $0.score > $1.score
        }
        guard let match = ranked.first(where: { candidate in
          !chosen.contains(where: { $0.evidence.text.caseInsensitiveCompare(candidate.evidence.text) == .orderedSame })
        }) else { return }
        chosen.append(match)
      }
      for phase in [1, 2, 0] {
        // Keep chronological coverage in the principal lecture source.
        let primary = all.contains(where: { $0.source == "V" }) ? "V" : all.contains(where: { $0.source == "S" }) ? "S" : "N"
        pick(all.filter { $0.phase == phase && $0.source == primary })
      }
      for source in ["V", "S", "N"] where !chosen.contains(where: { $0.source == source }) {
        pick(all.filter { $0.source == source })
      }
      return chosen.sorted { a, b in
        a.source == b.source ? a.progress < b.progress : a.source == "V" || (a.source == "S" && b.source == "N")
      }.map { LecturePoint(topic: topic, source: $0.evidence) }
    }
  }

  private static func sentences(_ text: String) -> [String] {
    guard !text.isEmpty else { return [] }
    var result: [String] = []
    text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .bySentences) {
      substring, _, _, _ in if let substring { result.append(substring) }
    }
    return result.isEmpty ? [text] : result
  }

  func markdown() -> String {
    var output = "# Lecture brief\n"
    var included = Set<String>()
    if let synopsis {
      // Actions and instructions get their own sections below, even when
      // selected by the model. A fact appears once in the exported document.
      let accounts = Set(points.filter { $0.topic == .account }.map(\.id))
      let lead = synopsis.sources.filter { accounts.contains($0.id) }
      if !lead.isEmpty {
        output += "\n## Summary\n\n"
        for source in lead {
          output += "- \(source.body) (\(source.label))\n"
          included.insert(source.id)
        }
      }
    }
    if let moments, !moments.isEmpty {
      output += "\n## Marked moments\n\n"
      for moment in moments { output += "- [\(Self.time(moment.seconds))] \(moment.title)\n" }
    }
    for group in LectureTopic.allCases {
      let extra = points.filter { $0.topic == group && !included.contains($0.id) }
      guard !extra.isEmpty else { continue }
      output += "\n## \(group.rawValue)\n\n"
      for point in extra {
        let source = point.source
        let marker = group == .action ? "- [ ] " : "- "
        output += marker + source.body + " (\(source.label))\n"
      }
    }
    return output
  }
}

struct LectureFiles {
  let note: URL
  private func checked(_ components: [String] = []) throws -> URL {
    // Resolve the existing directory just once. A newly-created asset path may use a
    // different spelling of /private/tmp than its already-existing parent on macOS.
    var checked = note.deletingLastPathComponent().resolvingSymlinksInPath()
    let assets = note.deletingPathExtension().lastPathComponent + ".assets"
    for component in [assets, "Lectures"] + components {
      guard !component.contains("/"), !component.isEmpty, component != ".", component != ".."
      else { throw CocoaError(.fileWriteInvalidFileName) }
      checked.appendPathComponent(component)
      var item = stat()
      if lstat(checked.path, &item) == 0 {
        if (item.st_mode & S_IFMT) == S_IFLNK { throw CocoaError(.fileWriteNoPermission) }
      } else if errno != ENOENT { throw CocoaError(.fileReadNoPermission) }
    }
    return checked
  }

  func file(_ name: String, for id: UUID) throws -> URL {
    guard ["session.json", "audio.wav", "Recovered audio.wav", ".capture.lock", "Brief.md"].contains(name) else { throw CocoaError(.fileWriteInvalidFileName) }
    return try checked([id.uuidString, name])
  }

  func playableAudio(for doc: LectureDocument) throws -> URL {
    try file(doc.usesRecoveredAudio == true ? "Recovered audio.wav" : "audio.wav", for: doc.id)
  }

  func save(_ doc: LectureDocument, progressOnly: Bool = false) throws {
    let path = try file("session.json", for: doc.id)
    try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(doc)
    guard data.count <= 16_000_000 else { throw CocoaError(.fileWriteOutOfSpace) }
    try data.write(to: path, options: .atomic)
    if progressOnly { return }
    if !doc.points.isEmpty || doc.moments?.isEmpty == false {
      try Data(doc.markdown().utf8).write(to: file("Brief.md", for: doc.id), options: .atomic)
    } else if let url = try? file("Brief.md", for: doc.id), FileManager.default.fileExists(atPath: url.path) {
      // A previous brief may have been edited outside Aether. Keep it visible in Finder.
      let former = url.deletingLastPathComponent().appendingPathComponent("Previous brief " + UUID().uuidString + ".md")
      try FileManager.default.moveItem(at: url, to: former)
    }
    NotificationCenter.default.post(name: .lectureFilesDidSave, object: note)
  }

  func list() throws -> [UUID] {
    let folder = try checked()
    if !FileManager.default.fileExists(atPath: folder.path) { return [] }
    return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .compactMap { url -> (UUID, Date)? in
        guard let id = UUID(uuidString: url.lastPathComponent), let path = try? file("session.json", for: id),
          let date = try? path.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        return (id, date)
      }.sorted { $0.1 > $1.1 }.map(\.0)
  }

  func load(_ id: UUID) throws -> LectureDocument {
    let path = try file("session.json", for: id)
    let values = try path.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard values.isRegularFile == true, let bytes = values.fileSize, bytes <= 16_000_000 else {
      throw CocoaError(.fileReadTooLarge)
    }
    let doc = try JSONDecoder().decode(LectureDocument.self, from: Data(contentsOf: path))
    guard doc.id == id else { throw CocoaError(.fileReadCorruptFile) }
    return doc
  }
}
