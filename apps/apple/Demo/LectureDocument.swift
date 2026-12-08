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
}

struct LecturePoint: Codable, Identifiable, Sendable, Equatable {
  let topic: LectureTopic
  let source: LectureEvidence
  var id: String { source.id }
}

struct LectureDocument: Codable, Identifiable, Sendable {
  var id = UUID()
  var started = Date()
  var script = ""
  var transcript: [LectureUtterance] = []
  var points: [LecturePoint] = []
  var reminderIDs: [String: String] = [:]
  var audioSeconds: Double = 0
  var transcriptionPending: Bool?
  var usesRecoveredAudio: Bool?
  var needsAudioRecovery: Bool { transcriptionPending == true && audioSeconds == 0 }
  var noteSnapshot = ""
  var synopsis: LectureSynopsis?
  var summaryIssue: String?

  static func time(_ seconds: Double) -> String {
    let value = Int(max(0, min(60 * 60 * 24, seconds)))
    return String(format: "%02d:%02d", value / 60, value % 60)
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
      let first = voice.first?.start ?? 0
      let duration = max(0, (voice.last?.start ?? 0) - first)
      for (n, phrase) in voice.enumerated() {
        let fraction = duration > 0 ? (phrase.start - first) / duration : Double(n) / Double(max(1, voice.count - 1))
        for (part, sentence) in sentences(phrase.text).enumerated() {
          action("V", "V\(n + 1).\(part + 1)", "Recording · \(time(phrase.start))", sentence, phrase.start, min(1, max(0, fraction)))
        }
      }
      lines(script, prefix: "S", name: "Script")
      lines(note, prefix: "N", name: "Note")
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
      let topic: LectureTopic
      if key.hasPrefix("- [x]") || key.hasPrefix("* [x]") { topic = .account }
      else if key.hasPrefix("- [ ]") || key.hasPrefix("* [ ]") ||
        key.range(of: #"^(please\s+)?(submit|complete|read|review|prepare|write|check|bring|practise|practice|revise|finish|hand in|remember to|upload|measure|calculate)\b|\b(action item|homework|next step|we need to|you need to)\b"#, options: .regularExpression) != nil { topic = .action }
      else if key.range(of: #"\b(should|must|required|expect|expects|expected|deadline|due|will be on|criteria|remember|you will need)\b"#, options: .regularExpression) != nil { topic = .expectation }
      else { topic = .account }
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
    if let synopsis {
      output += "\n## Summary\n\n" + synopsis.text + "\n"
      for source in synopsis.sources {
        output += "\n- \(source.label): \(source.text)\n"
      }
    }
    for group in LectureTopic.allCases {
      output += "\n## \(group.rawValue)\n"
      for point in points where point.topic == group {
        let source = point.source
        output += "\n- \(source.text) (\(source.label))\n"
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

  func save(_ doc: LectureDocument) throws {
    let path = try file("session.json", for: doc.id)
    try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try encoder.encode(doc).write(to: path, options: .atomic)
    if !doc.points.isEmpty {
      try Data(doc.markdown().utf8).write(to: file("Brief.md", for: doc.id), options: .atomic)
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
