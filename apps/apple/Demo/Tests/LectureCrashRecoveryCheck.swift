import AVFAudio
import Darwin
import Foundation

/// The child runs the same capture controller as the app, using the supplied test WAV
/// in place of a microphone. SIGKILL deliberately skips recorder finalization and deinit.
@main struct LectureCrashRecoveryCheck {
  @MainActor private final class OpenRecording: LectureRecording {
    let target: URL
    let fixture: URL
    var writer: AVAudioFile?
    var currentTime: TimeInterval { 0 }
    init(_ target: URL, fixture: URL) { self.target = target; self.fixture = fixture }

    func record() -> Bool {
      do {
        let input = try AVAudioFile(forReading: fixture)
        let output = try AVAudioFile(forWriting: target, settings: input.fileFormat.settings)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: AVAudioFrameCount(input.length)) else { return false }
        try input.read(into: buffer)
        try output.write(from: buffer)
        writer = output
        return true
      } catch { return false }
    }
    func stop() { fatalError("Child must exit without finalizing its recorder") }
  }

  @MainActor static func main() async throws {
    let args = CommandLine.arguments
    if args[1] == "--child" {
      let note = URL(fileURLWithPath: args[2]), fixture = URL(fileURLWithPath: args[3])
      let id = try UUID(uuidString: args[4]).unwrap()
      let capture = LectureCapture(microphoneAccess: { true }, openRecorder: { url, _ in OpenRecording(url, fixture: fixture) })
      var doc = LectureDocument()
      doc.id = id
      doc.script = "Label both axes on the graph."
      try await capture.start(note: note, document: doc, text: "Initial practice notes.")
      try Data("Use a steel sample.".utf8).write(to: note, options: .atomic)
      FileHandle.standardOutput.write(Data([1]))
      while true { try await Task.sleep(for: .seconds(1)) }
    }

    let package = URL(fileURLWithPath: args[1]), fixture = URL(fileURLWithPath: args[2])
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: scratch) }
    let note = scratch.appendingPathComponent("Practice.md"), id = UUID()
    try Data("Initial practice notes.".utf8).write(to: note)
    let child = Process(), pipe = Pipe()
    child.executableURL = URL(fileURLWithPath: args[0])
    child.arguments = ["--child", note.path, fixture.path, id.uuidString]
    child.standardOutput = pipe
    try child.run()
    defer {
      if child.isRunning { kill(child.processIdentifier, SIGKILL); child.waitUntilExit() }
    }
    let signal = try pipe.fileHandleForReading.read(upToCount: 1)
    precondition(signal == Data([1]))
    let store = LectureFiles(note: note)
    let pending = try store.load(id)
    precondition(pending.needsAudioRecovery)
    let secondWindow = LectureCapture(package: package)
    secondWindow.transcribe(document: pending, note: note, text: "Other window.")
    precondition(secondWindow.processing == nil && secondWindow.issue == LectureError.busy.localizedDescription)

    precondition(kill(child.processIdentifier, SIGKILL) == 0)
    child.waitUntilExit()
    precondition(child.terminationReason == .uncaughtSignal)
    let audio = try store.file("audio.wav", for: id)
    let interrupted = try Data(contentsOf: audio)
    let resumed = LectureCapture(package: package)
    resumed.transcribe(document: pending, note: note, text: try String(contentsOf: note, encoding: .utf8))
    let deadline = ContinuousClock.now.advanced(by: .seconds(90))
    while resumed.processing != nil {
      precondition(ContinuousClock.now < deadline, "Transcription exceeded 90 seconds")
      try await Task.sleep(for: .milliseconds(40))
    }

    let restored = try store.load(id), playable = try store.playableAudio(for: restored)
    let input = try AVAudioFile(forReading: fixture), recovered = try AVAudioFile(forReading: playable)
    let sourceBytes = try Data(contentsOf: audio), repairedBytes = try Data(contentsOf: playable)
    let expected = try Data(contentsOf: fixture)
    let pcm = try expected.range(of: Data("data".utf8)).unwrap().upperBound + 4
    let repairedStart = try repairedBytes.range(of: Data("data".utf8)).unwrap().upperBound + 4
    precondition(restored.usesRecoveredAudio == true && restored.transcriptionPending == false)
    precondition(recovered.length == input.length && restored.audioSeconds == Double(input.length) / 16_000)
    precondition(sourceBytes == interrupted && expected[pcm...] == repairedBytes[repairedStart...])
    precondition(restored.noteSnapshot == "Use a steel sample." && restored.script.contains("axes"))
    precondition(restored.transcript.contains { $0.text.localizedCaseInsensitiveContains("water") })
    let brief = try String(contentsOf: store.file("Brief.md", for: id), encoding: .utf8)
    precondition(brief.contains("steel") && brief.contains("axes") && brief.localizedCaseInsensitiveContains("water"))
    let ordinary = try LectureWindow.recoverySource(from: fixture, recovered: scratch.appendingPathComponent("unused.wav"))
    precondition(ordinary.url == fixture)
    let torn = scratch.appendingPathComponent("partial last frame.wav")
    var odd = interrupted
    odd.append(0x12)
    try odd.write(to: torn)
    let result = try LectureWindow.recoverySource(from: torn, recovered: scratch.appendingPathComponent("whole frames.wav"))
    let repairedTorn = try AVAudioFile(forReading: result.url)
    precondition(repairedTorn.length == input.length)
    print("SIGKILL recovery preserved the original and restored all \(recovered.length) frames. The saved brief includes speech, script and note. A second writer was blocked.")
  }
}

private extension Optional {
  func unwrap() throws -> Wrapped {
    guard let self else { throw CocoaError(.fileReadCorruptFile) }
    return self
  }
}
