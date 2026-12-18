import Foundation

/// A derived term index over the catalog's bounded previews. Vault files stay authoritative.
struct WritingTopicIndex: Sendable {
  private var postings: [String: Set<Int>] = [:]
  private var terms: [URL: (id: Int, words: Set<String>)] = [:]
  private var pages: [Int: (url: URL, path: String)] = [:]
  private var nextID = 0

  init(_ notes: [NoteFile] = []) {
    pages.reserveCapacity(notes.count)
    terms.reserveCapacity(notes.count)
    for note in notes { update(note) }
  }

  mutating func remove(_ url: URL) {
    guard let old = terms.removeValue(forKey: url) else { return }
    pages.removeValue(forKey: old.id)
    for term in old.words {
      postings[term]?.remove(old.id)
      if postings[term]?.isEmpty == true { postings.removeValue(forKey: term) }
    }
  }

  mutating func update(_ note: NoteFile) {
    let current = Set(KnowledgeConnections.words(note.title + " " + note.summary + " " + note.topics.sorted().joined(separator: " ")).sorted().prefix(48))
    let prior = terms[note.url]
    let id = prior?.id ?? nextID
    if prior == nil {
      pages[id] = (note.url, note.url.path)
      nextID += 1
    }
    let previous = prior?.words ?? []
    for term in previous.subtracting(current) {
      postings[term]?.remove(id)
      if postings[term]?.isEmpty == true { postings.removeValue(forKey: term) }
    }
    for term in current.subtracting(previous) { postings[term, default: []].insert(id) }
    terms[note.url] = (id, current)
  }

  func related(_ query: String, excluding current: URL?, limit: Int = 3) -> [URL] {
    guard limit > 0 else { return [] }
    let excluded = current.flatMap { terms[$0]?.id }
    var scores: [Int: Double] = [:]
    for term in KnowledgeConnections.words(query).sorted() {
      guard let hits = postings[term], !hits.isEmpty else { continue }
      let weight = 1 / sqrt(Double(hits.count))
      scores.reserveCapacity(max(scores.count, hits.count))
      for id in hits where id != excluded { scores[id, default: 0] += weight }
    }
    // A completion usually needs only eight notes. Keep those candidates in
    // rank order without repeatedly decoding file URLs to resolve score ties.
    typealias Match = (score: Double, path: String, id: Int)
    func ahead(_ a: Match, _ b: Match) -> Bool {
      a.score == b.score ? a.path < b.path : a.score > b.score
    }
    let small = limit <= 64 && limit < scores.count
    var best = [Match]()
    best.reserveCapacity(small ? limit : scores.count)
    for (id, score) in scores {
      guard let path = pages[id]?.path else { continue }
      let candidate: Match = (score, path, id)
      guard small else { best.append(candidate); continue }
      if best.count == limit {
        guard ahead(candidate, best[limit - 1]) else { continue }
        best.removeLast()
      }
      let offset = best.firstIndex { ahead(candidate, $0) } ?? best.endIndex
      best.insert(candidate, at: offset)
    }
    if !small { best.sort(by: ahead) }
    return best.prefix(limit).compactMap { pages[$0.id]?.url }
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

  /// Capture a coherent, short-lived read view. No prior phrasing or other
  /// note is handed to the worker when personalisation is switched off.
  func writingHints(paragraph: String, before offset: Int, personalised: Bool) async -> WritingHints {
    let examples = personalised ? examplesKey.flatMap { UserDefaults.standard.stringArray(forKey: $0) } ?? [] : []
    let sources = personalised
      ? WritingContextWorker.Sources(index: topicIndex, library: libraryIndex, pages: catalog.notes, current: note)
      : nil
    return await writingWorker.prepare(title: title, body: text, before: offset, paragraph: paragraph,
                                       examples: examples, sources: sources)
  }
}

struct WritingHints: Sendable {
  let local: WritingSuggestion?
  let prompt: String
}

/// Keep tokenisation, topic ranking and phrase matching off the main actor.
/// Lookup and model prompt use the same ranked snapshot, even during an autosave.
actor WritingContextWorker {
  struct Sources: Sendable {
    let index: WritingTopicIndex
    let library: LibraryIndex
    let pages: [NoteFile]
    let current: URL?
  }

  /// A single shared word ("water") must not pull an unrelated page
  /// ("photosynthesis") into an engineering sentence.
  private func references(_ query: String, in sources: Sources) -> [NoteFile] {
    let terms = KnowledgeConnections.words(query)
    guard !terms.isEmpty else { return [] }
    let hits = sources.index.related(query, excluding: sources.current, limit: 8)
    var results = [NoteFile]()
    for url in hits {
      guard !Task.isCancelled, let i = sources.library.position(of: url) else { continue }
      let page = sources.pages[i]
      let titleWords = KnowledgeConnections.words(page.title)
      let shared = terms.intersection(titleWords.union(KnowledgeConnections.words(page.summary)).union(page.topics))
      if shared.count >= 2 || (!titleWords.isEmpty && titleWords.isSubset(of: terms)) ||
        (!page.topics.isEmpty && !page.topics.isDisjoint(with: terms)) || shared.contains(where: { $0.count >= 9 }) {
        results.append(page)
        if results.count == 4 { break }
      }
    }
    return results
  }

  func prepare(title: String, body: String, before offset: Int, paragraph: String,
               examples: [String], sources: Sources?) -> WritingHints {
    let empty = WritingHints(local: nil, prompt: "")
    guard !Task.isCancelled else { return empty }
    let source = body as NSString
    let end = min(max(0, offset), source.length)
    let range = NSRange(location: max(0, end - 1040), length: min(end, 1040))
    let preceding = source.substring(with: source.rangeOfComposedCharacterSequences(for: range))
    let query = title + " " + paragraph.suffix(180)
    let related = sources.map { references(query, in: $0) } ?? []
    guard !Task.isCancelled else { return empty }
    var samples = sources == nil ? [] : examples
    samples += [String(preceding.suffix(1040)), title]
    for page in related {
      samples.append(page.title)
      samples.append(page.ideaPassages.first ?? page.summary)
    }
    if let local = WritingSuggestion.local(paragraph, context: samples) {
      return WritingHints(local: local, prompt: "")
    }
    var parts = ["Note: " + title, "Preceding text: " + String(preceding.suffix(220))]
    for page in related.prefix(2) {
      parts.append("Related note: " + page.title + " — " + page.summary.prefix(115))
    }
    if sources != nil, !examples.isEmpty {
      let terms = KnowledgeConnections.words(String(query))
      var best = 0
      var phrase: String?
      for example in examples {
        let score = terms.intersection(KnowledgeConnections.words(example)).count
        if score > best { best = score; phrase = example }
      }
      if let phrase { parts.append("Example of this writer's phrasing: " + phrase) }
    }
    return WritingHints(local: nil, prompt: parts.joined(separator: "\n"))
  }
}
