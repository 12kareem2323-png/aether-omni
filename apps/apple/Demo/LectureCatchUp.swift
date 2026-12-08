import Foundation

enum LectureWindowError: LocalizedError {
  case warmingUp, unsupported, quiet
  var errorDescription: String? {
    switch self {
    case .warmingUp: "The microphone is still filling the first second of audio. Try again shortly."
    case .unsupported: "This recording’s audio format cannot be previewed."
    case .quiet: "No audible speech was captured in this interval."
    }
  }
}


private extension FileHandle {
  func lectureBytes(_ count: Int) throws -> Data {
    guard let data = try read(upToCount: count), data.count == count else { throw LectureWindowError.warmingUp }
    return data
  }
}

private struct LecturePCM {
  let offset: UInt64
  let byteCount: UInt64
  let finalized: Bool

  init(reader: FileHandle) throws {
    let physical = try reader.seekToEnd()
    try reader.seek(toOffset: 0)
    guard physical >= 44 else { throw LectureWindowError.warmingUp }

    func number(_ data: Data, at n: Int, width: Int) -> UInt64 {
      (0..<width).reduce(0) { $0 | (UInt64(data[data.startIndex + n + $1]) << (8 * $1)) }
    }
    let riff = try reader.lectureBytes(12)
    guard riff.prefix(4) == Data("RIFF".utf8), riff.suffix(4) == Data("WAVE".utf8) else { throw LectureWindowError.unsupported }
    var offset: UInt64 = 12
    var formatOK = false
    var dataLength: UInt64?
    var payload: UInt64?
    while offset + 8 <= physical, offset <= 1_048_576 {
      try reader.seek(toOffset: offset)
      let tag = try reader.lectureBytes(8)
      let length = number(tag, at: 4, width: 4)
      offset += 8
      if tag.prefix(4) == Data("data".utf8) { payload = offset; dataLength = length; break }
      if tag.prefix(4) == Data("fmt ".utf8) {
        guard length >= 16 else { throw LectureWindowError.unsupported }
        let specification = try reader.lectureBytes(16)
        formatOK = number(specification, at: 0, width: 2) == 1 &&
          number(specification, at: 2, width: 2) == 1 && number(specification, at: 4, width: 4) == 16_000 &&
          number(specification, at: 12, width: 2) == 2 && number(specification, at: 14, width: 2) == 16
      }
      offset += length + length % 2
    }
    guard let payload, let dataLength else { throw LectureWindowError.warmingUp }
    guard formatOK else { throw LectureWindowError.unsupported }
    let riffLength = number(riff, at: 4, width: 4)
    finalized = riffLength == physical - 8 && dataLength > 0 && dataLength <= physical - payload && dataLength.isMultiple(of: 2)
    self.offset = payload
    byteCount = (finalized ? dataLength : physical - payload) / 2 * 2
  }
}

struct LectureWindow: Sendable {
  /// A killed recorder can leave its RIFF length at zero even after writing hours of PCM.
  /// Repair a sibling copy and leave the original capture intact.
  static func recoverySource(from original: URL, recovered: URL) throws -> (url: URL, seconds: Double) {
    let reader = try FileHandle(forReadingFrom: original)
    defer { try? reader.close() }
    let pcm: LecturePCM
    do { pcm = try LecturePCM(reader: reader) }
    catch LectureWindowError.warmingUp { throw LectureError.noSavedAudio }
    guard pcm.byteCount > 0 else { throw LectureError.noSavedAudio }
    let seconds = Double(pcm.byteCount) / 32_000
    if pcm.finalized { return (original, seconds) }
    let size = pcm.offset + pcm.byteCount
    guard let riffSize = UInt32(exactly: size - 8), let dataSize = UInt32(exactly: pcm.byteCount) else { throw LectureWindowError.unsupported }
    let temporary = recovered.deletingLastPathComponent().appendingPathComponent(".recover-\(UUID()).wav")
    defer { try? FileManager.default.removeItem(at: temporary) }
    try FileManager.default.copyItem(at: original, to: temporary)
    let writer = try FileHandle(forWritingTo: temporary)
    do {
      func setLength(_ field: UInt32, at offset: UInt64) throws {
        var value = field.littleEndian
        try writer.seek(toOffset: offset)
        try withUnsafeBytes(of: &value) { try writer.write(contentsOf: Data($0)) }
      }
      try writer.truncate(atOffset: size)
      try setLength(riffSize, at: 4)
      try setLength(dataSize, at: pcm.offset - 4)
      try writer.synchronize()
      try writer.close()
    } catch { try? writer.close(); throw error }
    // Publish the playable copy only after its length fields are durable.
    if FileManager.default.fileExists(atPath: recovered.path) {
      _ = try FileManager.default.replaceItemAt(recovered, withItemAt: temporary)
    } else {
      try FileManager.default.moveItem(at: temporary, to: recovered)
    }
    return (recovered, seconds)
  }

  let start: Double
  let end: Double

  /// AVAudioRecorder can leave RIFF and data lengths at zero until stop. Snapshot the
  /// actual length once, then read only complete signed 16-bit frames preceding that point.
  static func copy(from recording: URL, to output: URL) throws -> LectureWindow {
    let reader = try FileHandle(forReadingFrom: recording)
    defer { try? reader.close() }
    let pcm = try LecturePCM(reader: reader)
    let total = pcm.byteCount / 2
    guard total >= 16_000 else { throw LectureWindowError.warmingUp }
    let frames = min(total, 300 * 16_000)
    let first = total - frames
    var header = Data("RIFF".utf8)
    func field(_ value: UInt64, _ width: Int) {
      for i in 0..<width { header.append(UInt8(truncatingIfNeeded: value >> (i * 8))) }
    }
    field(36 + frames * 2, 4)
    header.append(Data("WAVEfmt ".utf8)); field(16, 4); field(1, 2); field(1, 2)
    field(16_000, 4); field(32_000, 4); field(2, 2); field(16, 2)
    header.append(Data("data".utf8)); field(frames * 2, 4)
    try header.write(to: output, options: .withoutOverwriting)
    let writer = try FileHandle(forWritingTo: output)
    defer { try? writer.close() }
    _ = try writer.seekToEnd()
    try reader.seek(toOffset: pcm.offset + first * 2)
    var remaining = frames * 2
    var audibleSamples = 0
    while remaining > 0 {
      try Task.checkCancellation()
      let data = try reader.lectureBytes(Int(min(remaining, 64 * 1024)))
      try writer.write(contentsOf: data)
      if audibleSamples < 100 {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
          for offset in stride(from: 0, to: data.count, by: 2) {
            let sample = raw.loadUnaligned(fromByteOffset: offset, as: Int16.self)
            if abs(Int(Int16(littleEndian: sample))) > 100 { audibleSamples += 1 }
            if audibleSamples == 100 { break }
          }
        }
      }
      remaining -= UInt64(data.count)
    }
    guard audibleSamples >= 100 else { throw LectureWindowError.quiet }
    return Self(start: Double(first) / 16_000, end: Double(total) / 16_000)
  }
}

struct LectureRecap: Sendable {
  let window: LectureWindow
  let text: String
  let sources: [LectureEvidence]
  let usesModel: Bool
  let playback: URL

  static func make(from recording: URL, in folder: URL, package: URL?, engine: AssistantEngine = .shared) async throws -> Self {
    let snapshot = folder.appendingPathComponent("catch-up.wav")
    try Task.checkCancellation()
    let window = try LectureWindow.copy(from: recording, to: snapshot)
    let pieces = try await LectureTranscriber.read(snapshot, package: package) { _ in }
    try Task.checkCancellation()
    let absolute = pieces.map { LectureUtterance(start: window.start + $0.start, text: $0.text) }
    let points = LectureDocument.brief(note: "", script: "", voice: absolute)
    guard !points.isEmpty else { throw LectureWindowError.quiet }
    do {
      if let synopsis = try await LectureSynopsis.generate(points: points, engine: engine) {
        return .init(window: window, text: synopsis.text, sources: synopsis.sources, usesModel: true, playback: snapshot)
      }
    } catch is CancellationError { throw CancellationError() }
    catch { /* Source quotations remain available when the language model is busy. */ }
    return .init(window: window, text: points.prefix(3).map { $0.source.text }.joined(separator: "\n"),
                 sources: Array(points.prefix(3).map(\.source)), usesModel: false, playback: snapshot)
  }
}
