import Foundation

/// A derived term index over the catalog's bounded previews. Vault files stay authoritative.
struct WritingTopicIndex: Sendable {
  private var postings: [String: Set<URL>] = [:]
  private var terms: [URL: Set<String>] = [:]

  init(_ notes: [NoteFile] = []) {
    for note in notes { update(note) }
  }

  mutating func remove(_ url: URL) {
    for term in terms.removeValue(forKey: url) ?? [] {
      postings[term]?.remove(url)
      if postings[term]?.isEmpty == true { postings.removeValue(forKey: term) }
    }
  }

  mutating func update(_ note: NoteFile) {
    let current = Set(KnowledgeConnections.words(note.title + " " + note.summary + " " + note.topics.sorted().joined(separator: " ")).sorted().prefix(48))
    let previous = terms[note.url] ?? []
    for term in previous.subtracting(current) {
      postings[term]?.remove(note.url)
      if postings[term]?.isEmpty == true { postings.removeValue(forKey: term) }
    }
    for term in current.subtracting(previous) { postings[term, default: []].insert(note.url) }
    terms[note.url] = current
  }

  func related(_ query: String, excluding current: URL?, limit: Int = 3) -> [URL] {
    var scores: [URL: Double] = [:]
    for term in KnowledgeConnections.words(query).sorted() {
      guard let hits = postings[term], !hits.isEmpty else { continue }
      let weight = 1 / sqrt(Double(hits.count))
      for url in hits where url != current { scores[url, default: 0] += weight }
    }
    return scores.keys.sorted { a, b in
      scores[a] == scores[b] ? a.path < b.path : scores[a, default: 0] > scores[b, default: 0]
    }.prefix(limit).map { $0 }
  }
}

extension NotesSession {
  private var examplesKey: String? { vault.map { "AetherNotes.acceptedPhrasing." + $0.path } }

  func learnPhrase(paragraph: String, insertion: String) {
    guard let key = examplesKey else { return }
    let example = String((paragraph.suffix(65) + insertion).suffix(120))
    let previous = UserDefaults.standard.stringArray(forKey: key) ?? []
    UserDefaults.standard.set(Array(([example] + previous.filter { $0 != example }).prefix(24)), forKey: key)
  }

  func forgetPhrasing() {
    if let key = examplesKey { UserDefaults.standard.removeObject(forKey: key) }
  }

  func relatedTopics(for query: String, excluding: URL?, limit: Int = 3) -> [NoteFile] {
    topicIndex.related(query, excluding: excluding, limit: limit).compactMap { indexedNote($0) }
  }

  /// A single shared word ("water") must not pull an unrelated page
  /// ("photosynthesis") into an engineering sentence.
  private func writingReferences(_ query: String) -> [NoteFile] {
    let terms = KnowledgeConnections.words(query)
    guard !terms.isEmpty else { return [] }
    return relatedTopics(for: query, excluding: note, limit: 8).filter { page in
      let titleWords = KnowledgeConnections.words(page.title)
      let shared = terms.intersection(titleWords.union(KnowledgeConnections.words(page.summary)).union(page.topics))
      return shared.count >= 2 || (!titleWords.isEmpty && titleWords.isSubset(of: terms)) ||
        (!page.topics.isEmpty && !page.topics.isDisjoint(with: terms)) || shared.contains { $0.count >= 9 }
    }
  }

  func familiarText(paragraph: String, preceding: String, personalised: Bool) -> [String] {
    var samples = [String(preceding.suffix(1040)), title]
    if personalised {
      if let examplesKey { samples.insert(contentsOf: UserDefaults.standard.stringArray(forKey: examplesKey) ?? [], at: 0) }
      let query = title + " " + paragraph.suffix(180)
      for page in writingReferences(String(query)).prefix(4) {
        samples.append(page.title)
        samples.append(page.ideaPassages.first ?? page.summary)
      }
    }
    return samples
  }

  func writingContext(paragraph: String, preceding: String, personalised: Bool) -> String {
    var parts = ["Note: " + title, "Preceding text: " + String(preceding.suffix(220))]
    let query = title + " " + paragraph.suffix(180)
    if personalised {
      for page in writingReferences(String(query)).prefix(2) {
        parts.append("Related note: " + page.title + " — " + page.summary.prefix(115))
      }
      if let key = examplesKey, let examples = UserDefaults.standard.stringArray(forKey: key), !examples.isEmpty {
        let terms = KnowledgeConnections.words(String(query))
        let best = examples.enumerated().max { left, right in
          let a = terms.intersection(KnowledgeConnections.words(left.element)).count
          let b = terms.intersection(KnowledgeConnections.words(right.element)).count
          return a == b ? left.offset > right.offset : a < b
        }
        if let best, !terms.isDisjoint(with: KnowledgeConnections.words(best.element)) { parts.append("Example of this writer's phrasing: " + best.element) }
      }
    }
    return parts.joined(separator: "\n")
  }
}
