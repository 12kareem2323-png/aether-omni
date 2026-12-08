import AVFoundation
import EventKit
import Foundation

enum LectureError: LocalizedError {
  case microphone, failedRecording, busy, unavailable, recognition, reminders, oversized, noSavedAudio

  var errorDescription: String? {
    switch self {
    case .microphone: "Allow microphone access in System Settings to record."
    case .failedRecording: "Audio recording could not start. Check your microphone and storage."
    case .busy: "A lecture is already recording or being transcribed."
    case .unavailable: "Offline English transcription is unavailable in this build. You can still enter a transcript."
    case .recognition: "The recording is saved. Transcription could not finish. Retry or supply a transcript."
    case .reminders: "Choose a writable default Reminders list and allow Reminders access in System Settings."
    case .noSavedAudio: "The recording stopped before any complete audio samples reached disk. Your class notes and saved script are still available."
    case .oversized: "The supplied text exceeds the limit for one lecture."
    }
  }
}

enum LectureTranscriber {
  private struct Payload: Decodable {
    struct Segment: Decodable {
      struct Times: Decodable { let from: Double }
      let offsets: Times
      let text: String
    }
    let transcription: [Segment]
  }

  /// Decode fixed-duration chunks. The two-hour recording never enters memory as one buffer.
  static func read(_ audio: URL, package: URL?, progress: @Sendable (Double) async -> Void) async throws -> [LectureUtterance] {
    guard let package else { throw LectureError.unavailable }
    let runner = package.appendingPathComponent("runtime/whisper-cli")
    let model = package.appendingPathComponent("ggml-tiny.en-q5_1.bin")
    guard FileManager.default.isExecutableFile(atPath: runner.path), FileManager.default.fileExists(atPath: model.path) else {
      throw LectureError.unavailable
    }
    let source = try AVAudioFile(forReading: audio)
    let format = source.processingFormat
    guard format.sampleRate == 16_000, format.channelCount == 1 else { throw LectureError.recognition }
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("AetherSpeech-\(UUID())")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: scratch) }
    let chunkFile = scratch.appendingPathComponent("speech.wav")
    let output = scratch.appendingPathComponent("parts")
    let json = output.appendingPathExtension("json")
    var transcript: [LectureUtterance] = []
    let duration = Double(source.length) / format.sampleRate
    while source.framePosition < source.length {
      try Task.checkCancellation()
      let start = Double(source.framePosition) / format.sampleRate
      let count = AVAudioFrameCount(min(source.length - source.framePosition, AVAudioFramePosition(format.sampleRate * 60)))
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { throw LectureError.recognition }
      try source.read(into: buffer, frameCount: count)
      guard buffer.frameLength > 0 else { break }
      do {
        let writer = try AVAudioFile(forWriting: chunkFile, settings: source.fileFormat.settings)
        try writer.write(from: buffer)
      }
      let worker = Process()
      worker.executableURL = runner
      worker.arguments = ["-m", model.path, "-f", chunkFile.path, "-of", output.path, "-oj", "-ng", "-l", "en", "-t", "2"]
      worker.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "en_US.UTF-8"]
      worker.standardInput = FileHandle.nullDevice
      worker.standardOutput = FileHandle.nullDevice
      worker.standardError = FileHandle.nullDevice
      worker.qualityOfService = .utility
      try worker.run()
      defer {
        if worker.isRunning { kill(worker.processIdentifier, SIGKILL); worker.waitUntilExit() }
      }
      let clock = ContinuousClock()
      let deadline = clock.now.advanced(by: .seconds(120))
      while worker.isRunning {
        try Task.checkCancellation()
        guard clock.now < deadline else { throw LectureError.recognition }
        if let speech = AssistantEngine.memoryBytes(pid: worker.processIdentifier),
           let editor = AssistantEngine.memoryBytes(pid: getpid()), speech + editor > 2_250_000_000 {
          throw AssistantFailure.memory
        }
        try await Task.sleep(for: .milliseconds(50))
      }
      guard worker.terminationStatus == 0 else { throw LectureError.recognition }
      let parts = try JSONDecoder().decode(Payload.self, from: Data(contentsOf: json))
      for part in parts.transcription {
        let text = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, text != "[BLANK_AUDIO]" {
          transcript.append(.init(start: min(duration, start + max(0, part.offsets.from) / 1_000), text: text))
        }
      }
      try FileManager.default.removeItem(at: json)
      await progress(Double(source.framePosition) / Double(max(1, source.length)))
    }
    return transcript
  }
}

/// The OS releases the lease on forced termination. Other app windows and processes can
/// only finalize or transcribe this session once its microphone writer has stopped.
private final class LectureSessionLease {
  private let fd: Int32

  init(files: LectureFiles, id: UUID) throws {
    let url = try files.file(".capture.lock", for: id)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let handle = open(url.path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard handle >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    guard flock(handle, LOCK_EX | LOCK_NB) == 0 else {
      let error = errno
      close(handle)
      if error == EWOULDBLOCK { throw LectureError.busy }
      throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO)
    }
    fd = handle
  }

  deinit { close(fd) }
}

@MainActor protocol LectureRecording: AnyObject {
  var currentTime: TimeInterval { get }
  func record() -> Bool
  func stop()
}
extension AVAudioRecorder: LectureRecording {}

@MainActor final class LectureCapture: ObservableObject {
  static let shared = LectureCapture()
  @Published private(set) var recording: URL?
  @Published private(set) var processing: URL?
  @Published private(set) var fraction = 0.0
  @Published private(set) var revision = 0
  @Published private(set) var issue: String?
  @Published private(set) var recapping = false
  @Published private(set) var recap: LectureRecap?
  @Published private(set) var recapIssue: String?
  private var recapTask: Task<Void, Never>?
  private var recapID: UUID?
  private var recorder: (any LectureRecording)?
  private var lease: LectureSessionLease?
  private var current: UUID?
  private var preparing = false
  private var processingTask: Task<Void, Never>?
  private var liveNote = ""
  private var shuttingDown = false
  private let workerPackage: URL?
  private let openRecorder: @MainActor (URL, [String: Any]) throws -> any LectureRecording
  private let microphoneAccess: @Sendable () async -> Bool
  init(package: URL? = Bundle.main.resourceURL?.appendingPathComponent("LocalAssistant"),
       microphoneAccess: @escaping @Sendable () async -> Bool = { await AVCaptureDevice.requestAccess(for: .audio) },
       openRecorder: @escaping @MainActor (URL, [String: Any]) throws -> any LectureRecording = { try AVAudioRecorder(url: $0, settings: $1) }) {
    workerPackage = package
    self.microphoneAccess = microphoneAccess
    self.openRecorder = openRecorder
  }
  var needsShutdown: Bool { recording != nil || preparing || processingTask != nil || recapTask != nil }

  func noteChanged(_ text: String, for note: URL) {
    if recording == note || processing == note { liveNote = String(text.prefix(250_000)) }
  }

  func start(note: URL, document: LectureDocument, text: String) async throws {
    guard !shuttingDown, !preparing, recording == nil, processing == nil else { throw LectureError.busy }
    preparing = true
    defer { preparing = false }
    guard await microphoneAccess() else { throw LectureError.microphone }
    guard !shuttingDown else { throw CancellationError() }
    let files = LectureFiles(note: note)
    let lease = try LectureSessionLease(files: files, id: document.id)
    let audio = try files.file("audio.wav", for: document.id)
    guard !FileManager.default.fileExists(atPath: audio.path) else { throw CocoaError(.fileWriteFileExists) }
    var pending = document
    pending.transcriptionPending = true
    pending.noteSnapshot = String(text.prefix(250_000))
    try files.save(pending)
    let config: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16_000.0,
      AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
      AVLinearPCMIsBigEndianKey: false]
    let newRecorder = try openRecorder(audio, config)
    guard newRecorder.record() else { throw LectureError.failedRecording }
    self.lease = lease
    recorder = newRecorder
    liveNote = String(text.prefix(250_000))
    current = document.id
    issue = nil
    recording = note
  }

  func stop() {
    guard let note = recording, let recorder, let id = current else { return }
    let endingRecap = cancelCatchUp()
    do {
      let document = try finishRecording(recorder, note: note, id: id)
      transcribe(document: document, note: note, text: liveNote, after: endingRecap)
    } catch { lease = nil; issue = error.localizedDescription; revision += 1 }
  }

  private func finishRecording(_ recorder: any LectureRecording, note: URL, id: UUID) throws -> LectureDocument {
    let seconds = recorder.currentTime
    recorder.stop()  // Finalize the RIFF/data byte lengths before offering transcription.
    self.recorder = nil
    recording = nil
    let files = LectureFiles(note: note)
    var document = try files.load(id)
    document.audioSeconds = seconds
    document.noteSnapshot = liveNote
    document.transcriptionPending = true
    try files.save(document)
    return document
  }

  /// Called via AppKit's terminateLater pathway. Join owned inference tasks before returning,
  /// including the child-process cleanup in their cancellation handlers.
  func prepareForQuit() async -> Bool {
    shuttingDown = true
    let activeRecap = cancelCatchUp()
    let synthesis = processingTask
    synthesis?.cancel()
    var mayQuit = true
    do {
      if let recording, let recorder, let current {
        _ = try finishRecording(recorder, note: recording, id: current)
      } else if let processing, let current {
        let files = LectureFiles(note: processing)
        var document = try files.load(current)
        document.noteSnapshot = liveNote
        document.transcriptionPending = true
        try files.save(document)
      }
    } catch { issue = error.localizedDescription; mayQuit = false }
    await activeRecap?.value
    await synthesis?.value
    lease = nil
    if !mayQuit { shuttingDown = false }
    return mayQuit
  }

  func transcribe(document: LectureDocument, note: URL, text: String, after earlier: Task<Void, Never>? = nil) {
    guard !shuttingDown, recording == nil, processing == nil else { return }
    let files = LectureFiles(note: note)
    do {
      if lease == nil { lease = try LectureSessionLease(files: files, id: document.id) }
    } catch { issue = error.localizedDescription; revision += 1; return }
    current = document.id
    liveNote = String(text.prefix(250_000))
    issue = nil
    processing = note
    fraction = 0
    processingTask = Task {
      defer { lease = nil; processing = nil; revision += 1; processingTask = nil }
      do {
        await earlier?.value
        try Task.checkCancellation()
        var pending = try files.load(document.id)
        if pending.needsAudioRecovery {
          let original = try files.file("audio.wav", for: pending.id)
          let repaired = try files.file("Recovered audio.wav", for: pending.id)
          let source = try await Task.detached(priority: .utility) {
            try LectureWindow.recoverySource(from: original, recovered: repaired)
          }.value
          try Task.checkCancellation()
          pending.audioSeconds = source.seconds
          pending.usesRecoveredAudio = source.url == repaired
          try files.save(pending)
        }
        let audio = try files.playableAudio(for: pending)
        let utterances = try await LectureTranscriber.read(audio, package: workerPackage) { value in
          await MainActor.run { self.fraction = value }
        }
        try Task.checkCancellation()
        var saved = try files.load(document.id)
        saved.transcript = utterances
        saved.noteSnapshot = liveNote
        let snapshot = liveNote, script = saved.script
        saved.points = await Task.detached(priority: .utility) {
          LectureDocument.brief(note: snapshot, script: script, voice: utterances)
        }.value
        try Task.checkCancellation()
        saved.synopsis = nil
        saved.summaryIssue = nil
        try files.save(saved)
        var complete = try await LectureSynopsis.update(saved, in: files)
        try Task.checkCancellation()
        complete.transcriptionPending = false
        try files.save(complete)
      } catch is CancellationError { issue = "Transcription stopped. The audio is saved." }
      catch { issue = error.localizedDescription }
    }
  }

  func catchUp(for note: URL) {
    guard !shuttingDown, recording == note, let id = current, !recapping else { return }
    _ = cancelCatchUp()
    let token = UUID()
    recapID = token
    recapping = true
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AetherRecap-\(token)")
    recapTask = Task {
      var keepSnapshot = false
      defer {
        if !keepSnapshot { try? FileManager.default.removeItem(at: folder) }
        if recapID == token { recapping = false; recapTask = nil }
      }
      do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let recordingFile = try LectureFiles(note: note).file("audio.wav", for: id)
        let result = try await LectureRecap.make(from: recordingFile, in: folder,
          package: workerPackage)
        try Task.checkCancellation()
        guard recapID == token, recording == note, current == id else { return }
        keepSnapshot = true
        recap = result
      } catch {
        if !Task.isCancelled, recapID == token { recapIssue = error.localizedDescription }
      }
    }
  }

  @discardableResult private func cancelCatchUp() -> Task<Void, Never>? {
    let task = recapTask
    task?.cancel()
    recapID = nil
    recapTask = nil
    if let recap { try? FileManager.default.removeItem(at: recap.playback.deletingLastPathComponent()) }
    recap = nil
    recapIssue = nil
    recapping = false
    return task
  }

  func cancelTranscription() { processingTask?.cancel() }
}

@MainActor protocol LectureReminderWriting {
  func save(_ point: LecturePoint, note: URL, session: UUID) async throws -> String
}

@MainActor struct LectureReminders: LectureReminderWriting {
  func save(_ point: LecturePoint, note: URL, session: UUID) async throws -> String {
    guard point.topic == .action else { throw LectureError.reminders }
    let store = EKEventStore()
    guard try await store.requestFullAccessToReminders(),
      let calendar = store.defaultCalendarForNewReminders(), calendar.allowsContentModifications else { throw LectureError.reminders }
    let reminder = EKReminder(eventStore: store)
    reminder.calendar = calendar
    reminder.title = point.source.text.replacingOccurrences(of: #"^[-*]\s+\[ \]\s+"#, with: "", options: .regularExpression)
    reminder.notes = "\(note.deletingPathExtension().lastPathComponent) · \(point.source.label)"
    reminder.url = try LectureFiles(note: note).file("Brief.md", for: session)
    try store.save(reminder, commit: true)
    return reminder.calendarItemIdentifier
  }
}

@MainActor enum LectureReminderAction {
  static func add(_ point: LecturePoint, to documentID: UUID, files: LectureFiles,
                  writer: any LectureReminderWriting = LectureReminders()) async throws -> LectureDocument {
    var saved = try files.load(documentID)
    let key = point.id + point.source.text
    guard point.topic == .action, saved.points.contains(where: { $0.id == point.id && $0.source.text == point.source.text }) else {
      throw LectureError.reminders
    }
    if saved.reminderIDs[key] != nil { return saved }
    let reminder = try await writer.save(point, note: files.note, session: documentID)
    saved = try files.load(documentID)
    saved.reminderIDs[key] = reminder
    try files.save(saved)
    return saved
  }
}
