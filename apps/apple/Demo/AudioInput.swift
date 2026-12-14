import AVFoundation
import Foundation

/// The on-disk format shared by import, microphone recording and local speech recognition.
enum LectureAudio {
  static var settings: [String: Any] {
    [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000.0,
     AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
     AVLinearPCMIsBigEndianKey: false]
  }

  static func checkCapacity(_ directory: URL, seconds: Double = 60) throws {
    let space = try directory.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
    if let space, Double(space) < max(0, seconds) * 32_000 + 10_000_000 { throw LectureError.outOfSpace }
  }

  /// AVAudioConverter calls its input closure synchronously on the conversion's
  /// worker. No buffer escapes that worker, including when a read throws.
  private final class Reader: @unchecked Sendable {
    let file: AVAudioFile
    let buffer: AVAudioPCMBuffer
    var failure: Error?
    init(_ url: URL) throws {
      file = try AVAudioFile(forReading: url)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 32_768)
      else { throw LectureError.unsupported }
      self.buffer = buffer
    }
    func pull(_ packets: AVAudioPacketCount, _ state: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
      do {
        try Task.checkCancellation()
        // A final read at exactly file.length raises eofErr (-39) on Mac
        // even when every frame was delivered. Tell the converter to drain.
        let remaining = file.length - file.framePosition
        guard remaining > 0, packets > 0 else { state.pointee = .endOfStream; return nil }
        let count = AVAudioFrameCount(min(Int64(min(buffer.frameCapacity, packets)), remaining))
        try file.read(into: buffer, frameCount: count)
        if buffer.frameLength > 0 { state.pointee = .haveData; return buffer }
      } catch let error as NSError where error.domain == NSOSStatusErrorDomain && error.code == -39
          && file.framePosition >= file.length {
        // Compressed streams can reach the final packet during a read.
      } catch { failure = error }
      state.pointee = .endOfStream
      return nil
    }
  }

  /// Convert in bounded buffers. Publish only a completely closed, nonempty WAV.
  /// The source can be a multi-hour stereo recording and is never modified.
  static func normalize(_ original: URL, to output: URL, limit: TimeInterval = 12 * 3600) throws -> TimeInterval {
    let access = original.startAccessingSecurityScopedResource()
    defer { if access { original.stopAccessingSecurityScopedResource() } }
    let reader = try Reader(original)
    let format = reader.file.processingFormat
    guard format.sampleRate > 0, reader.file.length > 0 else { throw LectureError.noSavedAudio }
    let duration = Double(reader.file.length) / format.sampleRate
    guard duration.isFinite, duration <= limit else { throw LectureError.oversized }
    let parent = output.deletingLastPathComponent()
    try checkCapacity(parent, seconds: duration)
    let temp = parent.appendingPathComponent(".import-\(UUID()).wav")
    defer { try? FileManager.default.removeItem(at: temp) }
    var frames = Int64(0)
    do {
      let destination = try AVAudioFile(forWriting: temp, settings: settings)
      guard let converter = AVAudioConverter(from: format, to: destination.processingFormat),
            let buffer = AVAudioPCMBuffer(pcmFormat: destination.processingFormat, frameCapacity: 16_000)
      else { throw LectureError.unsupported }
      converter.downmix = true
      while true {
        try Task.checkCancellation()
        var error: NSError?
        let state = converter.convert(to: buffer, error: &error) { reader.pull($0, $1) }
        if let failure = reader.failure { throw failure }
        if let error { throw error }
        if state == .error { throw LectureError.unsupported }
        if buffer.frameLength > 0 {
          try destination.write(from: buffer)
          frames += Int64(buffer.frameLength)
        }
        if state == .endOfStream { break }
        guard buffer.frameLength > 0 else { throw LectureError.unsupported }
        guard Double(frames) / 16_000 <= limit else { throw LectureError.oversized }
      }
      destination.close()
    }
    try Task.checkCancellation()
    guard frames > 0 else { throw LectureError.noSavedAudio }
    try FileManager.default.moveItem(at: temp, to: output)
    return Double(frames) / 16_000
  }
}

/// Only one activity can claim the microphone during the permission prompt or live capture.
@MainActor enum MicrophoneUse {
  private static var owner: UUID?
  static func reserve() throws -> UUID {
    guard owner == nil else { throw LectureError.busy }
    let id = UUID()
    owner = id
    return id
  }
  static func release(_ id: UUID?) { if id == owner { owner = nil } }
}

@MainActor final class InputMeter: ObservableObject {
  @Published private(set) var seconds: TimeInterval = 0
  @Published private(set) var power: Double = 0
  @Published private(set) var quiet = false
  private var lastSignal: TimeInterval = 0

  func sample(time: TimeInterval, decibels: Float) {
    seconds = max(0, time)
    if decibels > -50 { lastSignal = seconds }
    quiet = seconds - lastSignal >= 12
    power = max(0, min(1, (Double(decibels) + 58) / 55))
  }
  func reset() { lastSignal = 0; seconds = 0; power = 0; quiet = false }
}

@MainActor final class MacMicrophone: NSObject, LectureRecording, AVAudioRecorderDelegate {
  private let device: AVAudioRecorder
  var interrupted: (() -> Void)?
  var currentTime: TimeInterval { device.currentTime }
  var capturing: Bool { device.isRecording }
  var level: Float { device.updateMeters(); return device.averagePower(forChannel: 0) }
  init(_ url: URL, settings: [String: Any]) throws {
    device = try AVAudioRecorder(url: url, settings: settings)
    super.init()
    device.delegate = self
    device.isMeteringEnabled = true
  }
  func record() -> Bool { device.record() }
  func pause() { device.pause() }
  func stop() { interrupted = nil; device.delegate = nil; device.stop() }
  nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
    Task { @MainActor [weak self] in self?.interrupted?() }
  }
  nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
    Task { @MainActor [weak self] in self?.interrupted?() }
  }
}
