import Accelerate
import CryptoKit
import Foundation
import SQLite3

/// A cache miss can always be rebuilt from Markdown. Only content hashes and vectors go to disk.
private final class PassageCache {
  private var db: OpaquePointer?
  private final class Vector {
    let values: [Float]
    init(_ values: [Float]) { self.values = values }
  }
  private let hot = NSCache<NSString, Vector>()
  private var selection: OpaquePointer?
  private var insertion: OpaquePointer?
  private static let hex = Array("0123456789abcdef".utf8)
  private static func key(_ text: String) -> String {
    var bytes = [UInt8]()
    bytes.reserveCapacity(64)
    for byte in SHA256.hash(data: Data(text.utf8)) {
      bytes.append(hex[Int(byte >> 4)])
      bytes.append(hex[Int(byte & 15)])
    }
    return String(decoding: bytes, as: UTF8.self)
  }
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  init(directory: URL?) {
    hot.countLimit = 4096
    hot.totalCostLimit = 10 * 1024 * 1024
    guard let directory, (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return }
    let file = directory.appendingPathComponent("minilm-l6-v2-1.sqlite")
    guard sqlite3_open(file.path, &db) == SQLITE_OK else { return }
    sqlite3_exec(db, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; CREATE TABLE IF NOT EXISTS vectors (id TEXT PRIMARY KEY, v BLOB NOT NULL) WITHOUT ROWID", nil, nil, nil)
    sqlite3_prepare_v2(db, "SELECT v FROM vectors WHERE id=?", -1, &selection, nil)
    sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO vectors VALUES(?,?)", -1, &insertion, nil)
  }

  deinit {
    sqlite3_finalize(selection)
    sqlite3_finalize(insertion)
    sqlite3_close(db)
  }

  private func read(_ key: String) -> [Float]? {
    guard let selection else { return nil }
    defer { sqlite3_reset(selection); sqlite3_clear_bindings(selection) }
    guard sqlite3_bind_text(selection, 1, key, -1, transient) == SQLITE_OK,
          sqlite3_step(selection) == SQLITE_ROW, sqlite3_column_bytes(selection, 0) == 384 * 4,
          let ptr = sqlite3_column_blob(selection, 0) else { return nil }
    let value = decode(Data(bytes: ptr, count: 384 * 4))
    return (0.99...1.01).contains(vDSP.dot(value, value)) ? value : nil
  }

  func vector(for text: String, encode: (String) throws -> [Float]) throws -> [Float] {
    let name = text as NSString
    if let value = hot.object(forKey: name) { return value.values }
    let key = Self.key(text)
    let cost = 384 * 4 + text.utf16.count * 2
    if let value = read(key) {
      hot.setObject(Vector(value), forKey: name, cost: cost)
      return value
    }
    let value = try autoreleasepool { try encode(text) }
    hot.setObject(Vector(value), forKey: name, cost: cost)
    if let insertion {
      defer { sqlite3_reset(insertion); sqlite3_clear_bindings(insertion) }
      sqlite3_bind_text(insertion, 1, key, -1, transient)
      _ = value.withUnsafeBytes { sqlite3_bind_blob(insertion, 2, $0.baseAddress, Int32($0.count), transient) }
      sqlite3_step(insertion)
    }
    return value
  }

  private func decode(_ data: Data) -> [Float] {
    var v = [Float](repeating: 0, count: 384)
    _ = v.withUnsafeMutableBytes { data.copyBytes(to: $0) }
    return v
  }
}

actor SemanticNotebook {
  private let resources: URL?
  private let directory: URL?
  private var encoder: SentenceEncoder?
  private lazy var cache = PassageCache(directory: directory)

  init(vault: URL, resources: URL? = Bundle.main.resourceURL?.appendingPathComponent("LocalAssistant"), cacheRoot: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first) {
    self.resources = resources
    let id = SHA256.hash(data: Data(vault.standardizedFileURL.path.utf8)).map { String(format: "%02x", $0) }.joined()
    directory = cacheRoot?.appendingPathComponent("AetherOmni/ideas/" + id)
  }

  private func embed(_ text: String, bulk: Bool = false) throws -> [Float] {
    try Task.checkCancellation()
    if encoder == nil, let resources { encoder = try SentenceEncoder(resources: resources) }
    guard let encoder else { throw CocoaError(.fileNoSuchFile) }
    if bulk { encoder.prepareForBulkIndexing() }
    return try encoder.vector(text)
  }

  /// Match short questions to lesson descriptions. Rank in the same vector
  /// space as notes without storing a history of what the student asked.
  func closest(to text: String, among descriptions: [String], transient: Bool = false) throws -> [(Int, Float)] {
    guard !text.isEmpty, !descriptions.isEmpty else { return [] }
    let question = try embed(text)
    var scores: [(Int, Float)] = []
    for (index, description) in descriptions.enumerated() {
      try Task.checkCancellation()
      // An explicitly opened web article belongs only to this reading. Do not
      // keep it, its digest or its vectors in the student's vault cache.
      let sample = try transient ? embed(description) : cache.vector(for: description) { try embed($0) }
      scores.append((index, vDSP.dot(question, sample)))
    }
    return scores.sorted { $0.1 > $1.1 }
  }

  func matches(passages: [String], current: URL, pages: [NoteFile], excluding: Set<URL> = [],
               classes: [ClassPassage] = [], privateQuery: Bool = false,
               includeWriting: Bool = true, includeClasses: Bool = true,
               limit: Int? = nil, includeSearchLeads: Bool = false) async throws -> [IdeaMatch] {
    try Task.checkCancellation()
    if let limit, limit <= 0 { return [] }
    guard !passages.isEmpty || !classes.isEmpty, includeWriting || includeClasses else { return [] }
    // Only the private question view may compare weaker results against a
    // runner-up. Never promote them to mind map edges or automatic links.
    let minimum: Float = privateQuery && includeSearchLeads ? 0.30 : IdeaMatch.previewThreshold
    func selectedCount(_ page: NoteFile) -> Int {
      (includeWriting ? page.ideaPassages.count : 0) + (includeClasses ? page.classPassages.count : 0)
    }
    // Don't load a model or compute a private query embedding if the chosen
    // scope has no candidates. Only count work the search will actually do.
    var candidates = 0
    for page in pages where selectedCount(page) > 0 && page.url != current && !excluding.contains(page.url) {
      candidates += selectedCount(page)
      if pages.count < 256 || candidates >= 1_500 { break }
    }
    guard candidates > 0 else { return [] }
    let inputs = passages + classes.map(\.words)
    // A repeat search can come entirely from the cache without loading a model.
    // Wait for real misses. A large collection with two new notes is a small job.
    var uncached = 0
    let bulk = pages.count >= 256 && candidates >= 1_500
    let queries = try inputs.map { passage in
      try Task.checkCancellation()
      if privateQuery { return try embed(passage) }
      return try cache.vector(for: passage) { try embed($0) }
    }
    // Study Search reads twelve passages and the tutor uses two. Link
    // discovery still needs the complete ordered set. Compute each path
    // once for deterministic ties across identical excerpts.
    typealias Entry = (match: IdeaMatch, path: String)
    var hits = RankedPrefix<Entry>(limit: limit) { a, b in
      a.match.similarity == b.match.similarity ? a.path < b.path : a.match.similarity > b.match.similarity
    }
    for (i, page) in pages.enumerated() where page.url != current && !excluding.contains(page.url) {
      if i.isMultiple(of: 4) { await Task.yield() }
      try Task.checkCancellation()
      var best: IdeaMatch?
      let start = includeWriting ? 0 : page.ideaPassages.count
      for k in start..<(start + selectedCount(page)) {
        let excerpt = k < page.ideaPassages.count ? page.ideaPassages[k]
          : page.classPassages[k - page.ideaPassages.count].words
        try Task.checkCancellation()
        let vector = try cache.vector(for: excerpt) { words in
          uncached += 1
          return try embed(words, bulk: bulk && uncached >= 96)
        }
        for (j, query) in queries.enumerated() {
          let score = vDSP.dot(query, vector)
          if score >= minimum && score > (best?.similarity ?? 0) {
            best = IdeaMatch(page: page, source: inputs[j], evidence: excerpt, similarity: score,
                             sourceClass: j < passages.count ? nil : classes[j - passages.count],
                             targetClass: k < page.ideaPassages.count ? nil : page.classPassages[k - page.ideaPassages.count])
          }
        }
      }
      if let best { hits.insert((best, best.page.url.path)) }
    }
    try Task.checkCancellation()
    return hits.ordered().map(\.match)
  }
}
