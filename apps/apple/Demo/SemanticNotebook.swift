import Accelerate
import CoreML
import CryptoKit
import Foundation
import SQLite3

/// The model and its mutable buffers only run on the owning notebook actor.
final class SentenceEncoder {
  private let model: MLModel
  private let tokens: [String: Int]
  private let input: MLMultiArray
  private let attention: MLMultiArray
  private let features: MLDictionaryFeatureProvider

  init(resources: URL) throws {
    let configuration = MLModelConfiguration()
    configuration.computeUnits = .cpuOnly
    model = try MLModel(contentsOf: resources.appendingPathComponent("MiniLM.mlmodelc"), configuration: configuration)
    let vocabulary = try String(contentsOf: resources.appendingPathComponent("minilm-vocab.txt"), encoding: .utf8)
    let parts = vocabulary.split(whereSeparator: \.isNewline)
    guard parts.count == 30_522, parts[101] == "[CLS]", parts[102] == "[SEP]" else { throw CocoaError(.fileReadCorruptFile) }
    tokens = Dictionary(parts.enumerated().map { (String($0.element), $0.offset) }, uniquingKeysWith: min)
    input = try MLMultiArray(shape: [1, 256], dataType: .int32)
    attention = try MLMultiArray(shape: [1, 256], dataType: .int32)
    let types = try MLMultiArray(shape: [1, 256], dataType: .int32)
    for i in 0..<256 { types[i] = 0 }
    features = try MLDictionaryFeatureProvider(dictionary: ["input_ids": input, "attention_mask": attention, "token_type_ids": types])
  }

  /// BERT uncased basic tokenization and longest-match WordPiece for English passages.
  private func pieces(_ text: String) -> [Int] {
    let normalized = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
    var ids = [101], word = ""
    func flush() {
      defer { word.removeAll(keepingCapacity: true) }
      guard !word.isEmpty, ids.count < 255 else { return }
      if let id = tokens[word] { ids.append(id); return }
      if word.count > 100 { ids.append(100); return }
      var local: [Int] = [], start = word.startIndex
      while start < word.endIndex {
        var end = word.endIndex
        while start < end {
          let part = (start == word.startIndex ? "" : "##") + word[start..<end]
          if let id = tokens[part] { local.append(id); break }
          word.formIndex(before: &end)
        }
        guard end != start else { ids.append(100); return }
        start = end
      }
      ids.append(contentsOf: local.prefix(255 - ids.count))
    }
    for char in normalized {
      if char.isWhitespace { flush() }
      else if char.isPunctuation || (char.isASCII && char.isSymbol) {
        flush()
        if ids.count < 255 { ids.append(tokens[String(char)] ?? 100) }
      } else if !char.unicodeScalars.allSatisfy({ CharacterSet.controlCharacters.contains($0) }) { word.append(char) }
      if ids.count >= 255 { break }
    }
    flush(); ids.append(102)
    return ids
  }

  func vector(_ text: String) throws -> [Float] {
    let ids = pieces(text)
    for i in 0..<256 {
      input[i] = NSNumber(value: i < ids.count ? ids[i] : 0)
      attention[i] = i < ids.count ? 1 : 0
    }
    let prediction = try model.prediction(from: features)
    guard let output = prediction.featureValue(for: "div_1")?.multiArrayValue, output.count == 384 else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let v = (0..<384).map { output[$0].floatValue }
    let norm = sqrt(vDSP.dot(v, v))
    guard norm.isFinite, norm > 0 else { throw CocoaError(.fileReadCorruptFile) }
    return vDSP.divide(v, norm)
  }
}

/// A cache miss can always be rebuilt from Markdown. Only content hashes and vectors go to disk.
private final class PassageCache {
  private var db: OpaquePointer?
  private let hot = NSCache<NSString, NSData>()
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  init(directory: URL?) {
    hot.countLimit = 4096
    guard let directory, (try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)) != nil else { return }
    let file = directory.appendingPathComponent("minilm-l6-v2-1.sqlite")
    guard sqlite3_open(file.path, &db) == SQLITE_OK else { return }
    sqlite3_exec(db, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; CREATE TABLE IF NOT EXISTS vectors (id TEXT PRIMARY KEY, v BLOB NOT NULL) WITHOUT ROWID", nil, nil, nil)
  }

  deinit { sqlite3_close(db) }

  func vector(for text: String, encode: (String) throws -> [Float]) throws -> [Float] {
    if let data = hot.object(forKey: text as NSString) { return decode(data as Data) }
    let key = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    if let db {
      var query: OpaquePointer?
      defer { sqlite3_finalize(query) }
      if sqlite3_prepare_v2(db, "SELECT v FROM vectors WHERE id=?", -1, &query, nil) == SQLITE_OK {
        sqlite3_bind_text(query, 1, key, -1, transient)
        if sqlite3_step(query) == SQLITE_ROW, sqlite3_column_bytes(query, 0) == 384 * 4, let ptr = sqlite3_column_blob(query, 0) {
          let data = Data(bytes: ptr, count: 384 * 4)
          let v = decode(data)
          if (0.99...1.01).contains(vDSP.dot(v, v)) {
            hot.setObject(data as NSData, forKey: text as NSString)
            return v
          }
        }
      }
    }
    let vector = try autoreleasepool { try encode(text) }
    let data = vector.withUnsafeBytes { Data($0) }
    hot.setObject(data as NSData, forKey: text as NSString)
    if let db {
      var insert: OpaquePointer?
      defer { sqlite3_finalize(insert) }
      if sqlite3_prepare_v2(db, "INSERT OR REPLACE INTO vectors VALUES(?,?)", -1, &insert, nil) == SQLITE_OK {
        sqlite3_bind_text(insert, 1, key, -1, transient)
        _ = data.withUnsafeBytes { sqlite3_bind_blob(insert, 2, $0.baseAddress, Int32($0.count), transient) }
        sqlite3_step(insert)
      }
    }
    return vector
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

  /// Match short questions to lesson descriptions. Rank in the same vector
  /// space as notes without storing a history of what the student asked.
  func closest(to text: String, among descriptions: [String]) throws -> [(Int, Float)] {
    guard !text.isEmpty, !descriptions.isEmpty else { return [] }
    if encoder == nil, let resources { encoder = try SentenceEncoder(resources: resources) }
    guard let encoder else { throw CocoaError(.fileNoSuchFile) }
    let question = try encoder.vector(text)
    var scores: [(Int, Float)] = []
    for (index, description) in descriptions.enumerated() {
      try Task.checkCancellation()
      let sample = try cache.vector(for: description, encode: encoder.vector)
      scores.append((index, vDSP.dot(question, sample)))
    }
    return scores.sorted { $0.1 > $1.1 }
  }

  func matches(passages: [String], current: URL, pages: [NoteFile], excluding: Set<URL> = [],
               classes: [ClassPassage] = []) async throws -> [IdeaMatch] {
    let inputs = passages + classes.map(\.words)
    guard !inputs.isEmpty, pages.contains(where: { $0.url != current && !excluding.contains($0.url) && (!$0.ideaPassages.isEmpty || !$0.classPassages.isEmpty) }) else { return [] }
    try Task.checkCancellation()
    if encoder == nil, let resources { encoder = try SentenceEncoder(resources: resources) }
    guard let encoder else { throw CocoaError(.fileNoSuchFile) }
    let queries = try inputs.map {
      try Task.checkCancellation()
      return try cache.vector(for: $0, encode: encoder.vector)
    }
    var hits: [IdeaMatch] = []
    for (i, page) in pages.enumerated() where page.url != current && !excluding.contains(page.url) {
      if i.isMultiple(of: 4) { await Task.yield() }
      try Task.checkCancellation()
      var best: IdeaMatch?
      for (k, excerpt) in page.searchableIdeas.enumerated() {
        try Task.checkCancellation()
        let vector = try cache.vector(for: excerpt, encode: encoder.vector)
        for (j, query) in queries.enumerated() {
          let score = vDSP.dot(query, vector)
          if score >= IdeaMatch.previewThreshold && score > (best?.similarity ?? 0) {
            best = IdeaMatch(page: page, source: inputs[j], evidence: excerpt, similarity: score,
                             sourceClass: j < passages.count ? nil : classes[j - passages.count],
                             targetClass: k < page.ideaPassages.count ? nil : page.classPassages[k - page.ideaPassages.count])
          }
        }
      }
      if let best { hits.append(best) }
    }
    return hits.sorted { $0.similarity == $1.similarity ? $0.page.url.path < $1.page.url.path : $0.similarity > $1.similarity }
  }
}
