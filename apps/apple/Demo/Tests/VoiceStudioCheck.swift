import AppKit
import AVFoundation
import Foundation

@main struct VoiceStudioCheck {
  @MainActor final class Device: LectureRecording {
    let file: URL
    let target: URL
    var currentTime = 0.0
    var capturing = false
    var level: Float { currentTime < 0.6 ? -18 : -68 }
    var stopped = 0
    var available = true
    init(file: URL, target: URL) { self.file = file; self.target = target }
    func record() -> Bool {
      guard available else { return false }
      if !FileManager.default.fileExists(atPath: target.path) {
        do { try FileManager.default.copyItem(at: file, to: target) } catch { return false }
      }
      capturing = true
      return true
    }
    func pause() { capturing = false }
    func stop() { capturing = false; stopped += 1 }
  }

  @MainActor static func until(_ label: String, _ done: () -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(90))
    while !done() {
      precondition(ContinuousClock.now < deadline, label)
      try await Task.sleep(for: .milliseconds(40))
    }
  }

  @MainActor static func main() async throws {
    let args = CommandLine.arguments
    let model = URL(fileURLWithPath: args[1]), wav = URL(fileURLWithPath: args[2]), aiff = URL(fileURLWithPath: args[3])
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let note = root.appendingPathComponent("Study.md")
    let text = "The class used a steel sample."
    try Data(text.utf8).write(to: note)
    let files = LectureFiles(note: note)
    let position = DictationTarget(note: note, block: 0, draft: "📝 previously here.", range: NSRange(location: 3, length: 10), revision: 1)
    let changed = position.inserting("  voice\n memo  ")
    precondition(changed?.0 == "📝 voice memo here." && changed?.1.location == 13)
    let denied = QuickDictation(package: model, permission: { false })
    denied.start(at: position, autoFinish: true)
    try await until("permission") { denied.state == .failed }
    precondition(denied.issue == LectureError.microphone.localizedDescription)

    var mic: Device?
    let speech = QuickDictation(package: model, permission: { true }, makeDevice: { dest,_ in
      let d = Device(file: wav, target: dest); mic = d; return d
    })
    speech.start(at: position, autoFinish: true)
    try await until("microphone") { speech.state == .listening }
    let competing = LectureCapture(package: model, microphoneAccess: { true }, openRecorder: { u, _ in Device(file: wav, target: u) })
    do { try await competing.start(note: note, document: LectureDocument(), text: text); preconditionFailure() }
    catch LectureError.busy {}
    mic?.currentTime = 0.4
    try await until("level") { speech.meter.power > 0.3 }
    mic?.currentTime = 2.5
    try await until("auto finish") { !speech.busy }
    precondition(speech.state == .review && speech.transcript.localizedCaseInsensitiveContains("water"), speech.issue ?? "no words")
    precondition(mic?.stopped == 1 && mic.map { !FileManager.default.fileExists(atPath: $0.target.path) } == true)
    speech.cancel()
    speech.fromFile(aiff, at: position)
    try await until("file dictation") { !speech.busy }
    precondition(speech.state == .review && speech.transcript.localizedCaseInsensitiveContains("water"), speech.issue ?? "missing speech")
    speech.cancel()
    speech.start(at: position, autoFinish: false)
    try await until("manual start") { speech.state == .listening }
    speech.cancel()
    precondition(speech.state == .idle && mic?.stopped == 1)
    print("Dictation passed permission refusal, exclusivity, silence endpoint, real Whisper, file input, selection replacement and temporary-file cleanup.")

    let unavailable = LectureCapture(package: model, microphoneAccess: { true }, openRecorder: { dest, _ in
      let device = Device(file: wav, target: dest); device.available = false; return device
    })
    do { try await unavailable.start(note: note, document: LectureDocument(), text: text); preconditionFailure() }
    catch LectureError.failedRecording {}
    let empty = try files.list()
    precondition(empty.isEmpty && !unavailable.occupied)
    let recorder = LectureCapture(package: model, microphoneAccess: { true }, openRecorder: { dest, _ in
      let d = Device(file: wav, target: dest); mic = d; return d
    })
    let recorded = LectureDocument()
    try await recorder.start(note: note, document: recorded, text: text)
    mic?.currentTime = 3.25
    let mark = try recorder.markMoment(label: "  Plot   a graph\n now")
    precondition(mark.title == "Plot a graph now" && mark.seconds == 3.25)
    recorder.togglePause()
    let same = try recorder.markMoment(label: "Second click")
    precondition(same == mark)
    precondition(recorder.paused && mic?.capturing == false)
    recorder.togglePause()
    precondition(!recorder.paused && mic?.capturing == true)
    mic?.capturing = false
    try await until("interrupt") { !recorder.needsShutdown }
    let interrupted = try files.load(recorded.id)
    precondition(interrupted.recordingIssue != nil && interrupted.audioSeconds > 2 && !interrupted.transcript.isEmpty)
    precondition(interrupted.moments == [mark] && interrupted.markdown().contains("[00:03] Plot a graph now"))
    let imported = LectureDocument()
    let data = try Data(contentsOf: aiff)
    try await recorder.importAudio(aiff, note: note, document: imported, text: text)
    try await until("transcription") { !recorder.occupied }
    let session = try files.load(imported.id)
    let sourceCopy = try Data(contentsOf: aiff)
    precondition(data == sourceCopy && session.importedAudioName == aiff.lastPathComponent)
    precondition(session.audioSeconds > 3 && session.transcriptionPending == false && session.checkpoint == nil)
    precondition(session.transcript.contains { $0.text.localizedCaseInsensitiveContains("water") })
    precondition(session.synopsis != nil && !session.points.isEmpty, session.summaryIssue ?? "Missing evidence")
    let normal = try files.playableAudio(for: session)
    let stream = try AVAudioFile(forReading: normal)
    precondition(stream.fileFormat.sampleRate == 16_000 && stream.fileFormat.channelCount == 1)
    do { try await recorder.importAudio(aiff, note: note, document: session, text: text); preconditionFailure() }
    catch CocoaError.fileWriteFileExists {}
    do { _ = try LectureAudio.normalize(aiff, to: root.appendingPathComponent("too-long.wav"), limit: 0.1); preconditionFailure() }
    catch LectureError.oversized {}
    print("Class recording passed failed startup, pause/resume, interruption recovery, AIFF conversion, safe import, summary and non-overwrite.")

    // A real silent first minute followed by speech. Cancel just after the first durable block.
    let test = LectureDocument()
    try files.save(test)
    let path = try files.file("audio.wav", for: test.id)
    let out = try AVAudioFile(forWriting: path, settings: LectureAudio.settings)
    let silence = AVAudioPCMBuffer(pcmFormat: out.processingFormat, frameCapacity: 16000)!
    silence.frameLength = 16_000
    silence.floatChannelData![0].update(repeating: 0, count: 16_000)
    for _ in 0..<62 { try out.write(from: silence) }
    let speechFrames = AVAudioPCMBuffer(pcmFormat: stream.processingFormat, frameCapacity: AVAudioFrameCount(stream.length))!
    try stream.read(into: speechFrames)
    try out.write(from: speechFrames)
    out.close()
    do {
      _ = try await LectureTranscriber.read(path, package: model, checkpoint: { cp in
        var draft = try files.load(test.id)
        draft.transcriptionPending = true
        draft.checkpoint = cp
        try files.save(draft, progressOnly: true)
        throw CancellationError()
      }) { _ in }
      preconditionFailure()
    } catch is CancellationError {}
    let checkpoint = try files.load(test.id).checkpoint!
    precondition(checkpoint.nextFrame > 56 * 16_000 && checkpoint.transcript.isEmpty)
    let second = try await LectureTranscriber.read(path, package: model, resuming: checkpoint) { _ in }
    precondition(second.contains { $0.start >= 59 && $0.text.localizedCaseInsensitiveContains("water") })
    let stale = LectureCheckpoint(fingerprint: "different", nextFrame: 72000, transcript: [.init(start: 2, text: "foreign")])
    let fresh = try await LectureTranscriber.read(normal, package: model, resuming: stale) { _ in }
    precondition(fresh.first?.start ?? 100 < 1 && !fresh.contains { $0.text == "foreign" })
    print("Checkpoint resume kept original timestamps, skipped silence, and rejected mismatched audio.")
  }
}
