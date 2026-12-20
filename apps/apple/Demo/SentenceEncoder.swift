import Accelerate
import CoreML
import Foundation

/// The model and its mutable buffers only run on the owning notebook actor.
final class SentenceEncoder {
  private var model: MLModel
  private let modelURL: URL
  private(set) var prefersNeuralEngine = false
  private var attemptedAcceleration = false
  private let tokens: [String: Int]
  private let input: MLMultiArray
  private let attention: MLMultiArray
  private let features: MLDictionaryFeatureProvider

  init(resources: URL) throws {
    let configuration = MLModelConfiguration()
    configuration.computeUnits = .cpuOnly
    modelURL = resources.appendingPathComponent("MiniLM.mlmodelc")
    model = try MLModel(contentsOf: modelURL, configuration: configuration)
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

  /// A short question is cheaper to launch on the CPU. Only pay Core ML's
  /// device preparation cost for sustained work on an uncached collection.
  func prepareForBulkIndexing() {
    #if arch(arm64)
      guard !attemptedAcceleration else { return }
      attemptedAcceleration = true
      let configuration = MLModelConfiguration()
      configuration.computeUnits = .cpuAndNeuralEngine
      if let accelerated = try? MLModel(contentsOf: modelURL, configuration: configuration) {
        model = accelerated
        prefersNeuralEngine = true
      }
    #endif
  }

  private func predict() throws -> MLFeatureProvider {
    do { return try model.prediction(from: features) }
    catch {
      guard prefersNeuralEngine else { throw error }
      let configuration = MLModelConfiguration()
      configuration.computeUnits = .cpuOnly
      model = try MLModel(contentsOf: modelURL, configuration: configuration)
      prefersNeuralEngine = false
      return try model.prediction(from: features)
    }
  }

  func vector(_ text: String) throws -> [Float] {
    let ids = pieces(text)
    for i in 0..<256 {
      input[i] = NSNumber(value: i < ids.count ? ids[i] : 0)
      attention[i] = i < ids.count ? 1 : 0
    }
    let prediction = try predict()
    guard let output = prediction.featureValue(for: "div_1")?.multiArrayValue, output.count == 384 else {
      throw CocoaError(.fileReadCorruptFile)
    }
    let v = (0..<384).map { output[$0].floatValue }
    let norm = sqrt(vDSP.dot(v, v))
    guard norm.isFinite, norm > 0 else { throw CocoaError(.fileReadCorruptFile) }
    return vDSP.divide(v, norm)
  }
}
