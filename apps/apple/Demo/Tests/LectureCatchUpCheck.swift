import AVFoundation
import Foundation

@main struct LectureCatchUpCheck {
  static func main() async throws {
    let fixture = URL(fileURLWithPath: CommandLine.arguments[2])
    let package = URL(fileURLWithPath: CommandLine.arguments[1])
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    let sample = try Data(contentsOf: fixture)
    let marker = sample.range(of: Data("data".utf8))!
    let pcm = Data(sample[(marker.upperBound + 4)...])
    var header = Data(sample[..<(marker.upperBound + 4)])
    // An active Core Audio WAV has padded chunks and may not publish its lengths until close.
    header.replaceSubrange(4..<8, with: [0, 0, 0, 0])
    header.replaceSubrange(marker.upperBound..<(marker.upperBound + 4), with: [0, 0, 0, 0])
    let live = temp.appendingPathComponent("active.wav")
    try header.write(to: live)
    let writer = try FileHandle(forWritingTo: live)
    _ = try writer.seekToEnd()
    defer { try? writer.close() }
    do {
      _ = try LectureWindow.copy(from: live, to: temp.appendingPathComponent("empty.wav"))
      fatalError("No recorded frames were accepted")
    } catch LectureWindowError.warmingUp {}
    let silence = Data(repeating: 0, count: 32_000)
    try writer.write(contentsOf: silence)
    do {
      _ = try LectureWindow.copy(from: live, to: temp.appendingPathComponent("quiet.wav"))
      fatalError("Silence was accepted")
    } catch LectureWindowError.quiet {}
    try writer.write(contentsOf: pcm)
    let before = try writer.offset()
    // Append PCM to the still-open original as inference reads its private snapshot.
    let appending = Task {
      while !Task.isCancelled {
        try await Task.sleep(for: .milliseconds(50))
        try writer.write(contentsOf: Data(silence.prefix(1600)))
      }
    }
    defer { appending.cancel() }
    let result = try await LectureRecap.make(from: live, in: temp, package: package, engine: AssistantEngine(package: package))
    appending.cancel()
    _ = await appending.result
    let after = try writer.offset()
    precondition(after > before)
    precondition(result.window.start == 0 && result.usesModel)
    precondition(result.sources.contains { $0.text.localizedCaseInsensitiveContains("water") })
    precondition(result.sources.allSatisfy { ($0.seconds ?? -1) >= 0 && ($0.seconds ?? .infinity) <= result.window.end })
    let saved = try AVAudioFile(forReading: result.playback)
    precondition(abs(Double(saved.length) / 16_000 - result.window.end) < 0.001)
    print("Live source advanced by", after - before, "bytes while transcribing and summarizing:", result.text)
    for _ in 0..<310 { try writer.write(contentsOf: silence) }
    try writer.write(contentsOf: pcm)
    let later = try LectureWindow.copy(from: live, to: temp.appendingPathComponent("last-five.wav"))
    let offset = try writer.offset()
    let sourceSeconds = Double(offset - UInt64(header.count)) / 32_000
    precondition(abs(later.end - later.start - 300) < 0.001 && later.end == sourceSeconds && later.start > 10)
    print("Five-minute window:", later.start, "through", later.end)
    let pending = Task { try await LectureRecap.make(from: live, in: try scratch(in: temp), package: package) }
    try await Task.sleep(for: .milliseconds(250))
    pending.cancel()
    do { _ = try await pending.value; fatalError("Expected stop to cancel catch-up") } catch is CancellationError {}
    print("Cancellation released inference; original PCM still writable.")
    try writer.write(contentsOf: pcm)
  }

  private static func scratch(in root: URL) throws -> URL {
    let folder = root.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    return folder
  }
}
