import Foundation
import AVFAudio

@main struct LectureLongCheck {
  @MainActor final class PCMRecorder: LectureRecording {
    let location: URL
    var stream: AVAudioFile?
    let original: URL
    var currentTime: TimeInterval = 0
    init(url: URL, fixture: URL) { self.location = url; original = fixture }
    func record() -> Bool {
      do {
        let input = try AVAudioFile(forReading: original)
        let audio = try AVAudioFile(forWriting: location, settings: input.fileFormat.settings)
        let data = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: AVAudioFrameCount(input.length))!
        try input.read(into: data)
        try audio.write(from: data)
        stream = audio
        currentTime = Double(data.frameLength) / input.fileFormat.sampleRate
        return true
      } catch { return false }
    }
    func stop() { stream = nil }
  }

  @MainActor static func main() async throws {
    let package = URL(fileURLWithPath: CommandLine.arguments[1])
    let fixture = URL(fileURLWithPath: CommandLine.arguments[2])
    let voice: [LectureUtterance] = (0..<120).map { minute in
      let text: String
      switch minute {
      case 0: text = "We calibrated the spindle at the start."
      case 60: text = "Thermal hysteresis is the difference between heating and cooling paths."
      case 119: text = "Submit the cam profile drawing by Tuesday."
      case let minute where minute.isMultiple(of: 7): text = "Check the reading on pass \(minute)."
      default: text = "The instrument reading was logged for test pass \(minute)."
      }
      return .init(start: Double(minute * 60), text: text)
    }
    let note = "The brass component used a smaller spacer."
    let script = "The report must include the scale."
    let p = LectureDocument.brief(note: note, script: script, voice: voice)
    precondition(p.count <= 15)
    precondition(p.contains { $0.source.seconds == 3600 && $0.source.text.contains("hysteresis") })
    precondition(p.contains { $0.topic == .action && $0.source.seconds == 7140 && $0.source.text.contains("Tuesday") })
    precondition(p.contains { $0.source.id.hasPrefix("S") } && p.contains { $0.source.id.hasPrefix("N") })
    let synopsis = try await LectureSynopsis.generate(points: p, engine: AssistantEngine(package: package))!
    precondition(synopsis.sources.contains { $0.text.contains("hysteresis") })
    precondition(synopsis.sources.contains { $0.text.contains("Tuesday") })
    precondition(synopsis.text.localizedCaseInsensitiveContains("hysteresis") && synopsis.text.contains("Tuesday"))
    print("Two-hour sources:", p.map { $0.source.label }, "\nSummary:", synopsis.text)
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("Practice.md")
    try Data(note.utf8).write(to: file)
    let store = LectureFiles(note: file)
    var record = LectureDocument()
    record.audioSeconds = 6
    try store.save(record)
    let audio = try store.file("audio.wav", for: record.id)
    try FileManager.default.copyItem(at: fixture, to: audio)
    let original = try Data(contentsOf: audio)
    let controller = LectureCapture(package: package)
    controller.transcribe(document: record, note: file, text: note)
    try await Task.sleep(for: .milliseconds(180))
    precondition(controller.needsShutdown)
    let ok = await controller.prepareForQuit()
    precondition(ok && !controller.needsShutdown)
    let restored = try store.load(record.id)
    let after = try Data(contentsOf: audio)
    precondition(restored.transcriptionPending == true && restored.noteSnapshot == note && original == after)
    let next = LectureCapture(package: package)
    next.transcribe(document: restored, note: file, text: note)
    let deadline = ContinuousClock.now.advanced(by: .seconds(60))
    while next.needsShutdown {
      precondition(ContinuousClock.now < deadline)
      try await Task.sleep(for: .milliseconds(40))
    }
    let finished = try store.load(record.id)
    precondition(finished.transcriptionPending == false && !finished.transcript.isEmpty)
    print("Pending transcription persisted, child joined and WAV restored on fresh controller.")

    let recording = LectureDocument()
    let live = LectureCapture(package: package, microphoneAccess: { true }, openRecorder: { url, _ in
      PCMRecorder(url: url, fixture: fixture)
    })
    try await live.start(note: file, document: recording, text: "Notes at the start.")
    live.noteChanged("Notes written during capture.", for: file)
    live.catchUp(for: file)
    let didFinish = await live.prepareForQuit()
    precondition(didFinish && live.recording == nil && !live.needsShutdown)
    let checkpoint = try store.load(recording.id)
    let recorded = try AVAudioFile(forReading: store.file("audio.wav", for: checkpoint.id))
    precondition(checkpoint.transcriptionPending == true && checkpoint.noteSnapshot == "Notes written during capture.")
    precondition(abs(checkpoint.audioSeconds - Double(recorded.length) / recorded.fileFormat.sampleRate) < 0.001)
    print("Quit finalized an actively written synthetic WAV, joined catch-up and saved the latest writing.")

  }
}
