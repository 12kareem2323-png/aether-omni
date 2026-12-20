import AVFoundation
import EventKit
import Foundation

enum LectureError: LocalizedError {
  case microphone, failedRecording, busy, unavailable, recognition, reminders, oversized, noSavedAudio, unsupported, outOfSpace, interrupted, changed

  var errorDescription: String? {
    switch self {
    case .microphone: "Allow Aether Omni in System Settings → Privacy & Security → Microphone."
    case .unsupported: "Choose an audio file this Mac can play, such as WAV, M4A, AIFF or MP3."
    case .outOfSpace: "There isn’t enough space to record safely. Free some space, then try again."
    case .interrupted: "The microphone stopped unexpectedly. Aether kept all audio that reached disk."
    case .changed: "The recording changed on disk. Start transcription again."
    case .failedRecording: "Audio recording could not start. Check your microphone and storage."
    case .busy: "Another recording, dictation or transcription is in progress. Finish it first."
    case .unavailable: "Offline English transcription is unavailable in this build. You can still enter a transcript."
    case .recognition: "The recording is saved. Transcription could not finish. Retry or supply a transcript."
    case .reminders: "Choose a writable default Reminders list and allow Reminders access in System Settings."
    case .noSavedAudio: "The recording stopped before any complete audio samples reached disk. Your class notes and saved script are still available."
    case .oversized: "The supplied text exceeds the limit for one lecture."
    }
  }
}

enum LectureTranscriber {
  static let skipDetectionKey = "AetherNotes.transcribeWithoutSpeechDetection"
  static let detectorFile = "ggml-silero-v5.1.2.bin"

  private struct Payload: Decodable {
    struct Segment: Decodable {
      struct Times: Decodable { let from: Double }
      let offsets: Times
      let text: String
    }
    let transcription: [Segment]
  }

  /// Decode fixed-duration chunks. The two-hour recording never enters memory as one buffer.
  static func read(_ audio: URL, package: URL?, resuming: LectureCheckpoint? = nil,
                   detectSpeech: Bool = false,
                   checkpoint: @Sendable (LectureCheckpoint) async throws -> Void = { _ in },
                   progress: @Sendable (Double) async -> Void) async throws -> [LectureUtterance] {
    guard let package else { throw LectureError.unavailable }
    let runner = package.appendingPathComponent("runtime/whisper-cli")
    let model = package.appendingPathComponent("ggml-base.en-q5_1.bin")
    let detector = package.appendingPathComponent(detectorFile)
    let detecting = detectSpeech && FileManager.default.isReadableFile(atPath: detector.path)
    let recognitionID = model.lastPathComponent + (detecting ? "+" + detectorFile : "")
    guard FileManager.default.isExecutableFile(atPath: runner.path), FileManager.default.fileExists(atPath: model.path) else {
      throw LectureError.unavailable
    }
    let source = try AVAudioFile(forReading: audio)
    let format = source.processingFormat
    guard format.sampleRate == 16_000, format.channelCount == 1 else { throw LectureError.recognition }
    guard source.length > 0 else { throw LectureError.noSavedAudio }
    func identity() throws -> String {
      let v = try audio.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
      return "\(recognitionID):\(v.fileSize ?? 0):\(v.contentModificationDate?.timeIntervalSince1970 ?? 0)"
    }
    let fingerprint = try identity()
    let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("AetherSpeech-\(UUID())")
    try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? FileManager.default.removeItem(at: scratch) }
    let chunkFile = scratch.appendingPathComponent("speech.wav")
    let output = scratch.appendingPathComponent("parts")
    let json = output.appendingPathExtension("json")
    var transcript: [LectureUtterance] = []
    let length = source.length
    let duration = Double(length) / format.sampleRate
    if let saved = resuming, saved.fingerprint == fingerprint,
       (1...length).contains(saved.nextFrame),
       saved.transcript.allSatisfy({ $0.start >= 0 && $0.start <= Double(saved.nextFrame) / format.sampleRate }) {
      source.framePosition = saved.nextFrame
      transcript = saved.transcript
      await progress(Double(saved.nextFrame) / Double(length))
    }
    func commit() async throws {
      try Task.checkCancellation()
      guard try identity() == fingerprint else { throw LectureError.changed }
      let saved = LectureCheckpoint(fingerprint: fingerprint, nextFrame: source.framePosition, transcript: transcript)
      try await checkpoint(saved)
      await progress(Double(source.framePosition) / Double(length))
    }
    while source.framePosition < source.length {
      try Task.checkCancellation()
      let start = Double(source.framePosition) / format.sampleRate
      let count = AVAudioFrameCount(min(source.length - source.framePosition, AVAudioFramePosition(format.sampleRate * 60)))
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { throw LectureError.recognition }
      try source.read(into: buffer, frameCount: count)
      guard buffer.frameLength > 0, let samples = buffer.floatChannelData?[0] else { throw LectureError.recognition }
      // Prefer a quiet 50 ms interval in the last four seconds of each minute.
      // The next read starts exactly at the cut. No speech is dropped or repeated.
      if source.framePosition < length, buffer.frameLength > 64_000 {
        let frames = Int(buffer.frameLength)
        var quietest: Float = .infinity
        var cut = frames
        for i in stride(from: frames - 800, through: frames - 64_000, by: -800) {
          var energy: Float = 0
          for n in i..<(i+800) { energy += samples[n] * samples[n] }
          if energy < quietest { quietest = energy; cut = i + 400 }
          if energy == 0 { break }
        }
        source.framePosition -= Int64(frames - cut)
        buffer.frameLength = AVAudioFrameCount(cut)
      }
      var audible = 0
      for i in 0..<Int(buffer.frameLength) where abs(samples[i]) > 0.002 {
        audible += 1
        if audible >= 80 { break }
      }
      if audible < 80 { try await commit(); continue }
      do {
        let writer = try AVAudioFile(forWriting: chunkFile, settings: source.fileFormat.settings)
        try writer.write(from: buffer)
      }
      let budget = LocalModelBudget.shared
      let ticket = try budget.reserve(.speech, editorBytes: AssistantEngine.memoryBytes(pid: getpid()))
      defer { budget.release(ticket) }
      let worker = Process()
      worker.executableURL = runner
      worker.arguments = ["-m", model.path, "-f", chunkFile.path, "-of", output.path, "-oj", "-ng", "-l", "en", "-t", "2"]
      if detecting { worker.arguments?.append(contentsOf: ["--vad", "-vm", detector.path]) }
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
           let editor = AssistantEngine.memoryBytes(pid: getpid()) {
          _ = try budget.sample(ticket, bytes: speech, editorBytes: editor)
        }
        try await Task.sleep(for: .milliseconds(50))
      }
      guard worker.terminationStatus == 0 else { throw LectureError.recognition }
      let parts = try JSONDecoder().decode(Payload.self, from: Data(contentsOf: json))
      let chunkEnd = Double(source.framePosition) / format.sampleRate
      for part in parts.transcription {
        let text = part.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !["[BLANK_AUDIO]", "[MUSIC]", "[SILENCE]", "(silence)"].contains(text) {
          let timestamp = start + part.offsets.from / 1_000
          guard timestamp.isFinite, timestamp >= start, timestamp <= min(duration, chunkEnd),
                timestamp >= (transcript.last?.start ?? 0) else { throw LectureError.recognition }
          transcript.append(.init(start: timestamp, text: text))
        }
      }
      try FileManager.default.removeItem(at: json)
      try await commit()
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
  var capturing: Bool { get }
  var level: Float { get }
  func record() -> Bool
  func pause()
  func stop()
}

extension LectureRecording {
  var capturing: Bool { true }
  var level: Float { -60 }
  func pause() {}
}

@MainActor final class LectureCapture: ObservableObject {
  static let shared = LectureCapture()
  var didFinishClass: (@MainActor (URL, UUID) async -> Void)?
  @Published private(set) var recording: URL?
  @Published private(set) var processing: URL?
  @Published private(set) var fraction = 0.0
  @Published private(set) var revision = 0
  @Published private(set) var issue: String?
  @Published private(set) var recapping = false
  @Published private(set) var lastMoment: LectureMoment?
  @Published private(set) var recap: LectureRecap?
  @Published private(set) var recapIssue: String?
  private var recapTask: Task<Void, Never>?
  private var recapID: UUID?
  private var recorder: (any LectureRecording)?
  private var lease: LectureSessionLease?
  @Published private(set) var current: UUID?
  @Published private(set) var preparing = false
  @Published private(set) var paused = false
  @Published private(set) var importing: URL?
  let meter = InputMeter()
  var occupied: Bool { preparing || recording != nil || processing != nil }
  private var microphoneID: UUID?
  private var monitoring: Task<Void, Never>?
  private var conversion: Task<TimeInterval, Error>?
  private var processingTask: Task<Void, Never>?
  private var liveNote = ""
  private var shuttingDown = false
  private let workerPackage: URL?
  private let openRecorder: @MainActor (URL, [String: Any]) throws -> any LectureRecording
  private let microphoneAccess: @Sendable () async -> Bool
  init(package: URL? = Bundle.main.resourceURL?.appendingPathComponent("LocalAssistant"),
       microphoneAccess: @escaping @Sendable () async -> Bool = { await AVCaptureDevice.requestAccess(for: .audio) },
       openRecorder: @escaping @MainActor (URL, [String: Any]) throws -> any LectureRecording = { try MacMicrophone($0, settings: $1) }) {
    workerPackage = package
    self.microphoneAccess = microphoneAccess
    self.openRecorder = openRecorder
  }
  var needsShutdown: Bool { recording != nil || preparing || processingTask != nil || recapTask != nil }

  func noteChanged(_ text: @autoclosure () -> String, for note: URL) {
    if recording == note || processing == note || importing == note { liveNote = String(text().prefix(250_000)) }
  }

  func start(note: URL, document: LectureDocument, text: String) async throws {
    guard !shuttingDown, !occupied else { throw LectureError.busy }
    let token = try MicrophoneUse.reserve()
    preparing = true
    defer {
      preparing = false
      if microphoneID != token { MicrophoneUse.release(token) }
    }
    guard await microphoneAccess() else { throw LectureError.microphone }
    try Task.checkCancellation()
    guard !shuttingDown else { throw CancellationError() }
    let files = LectureFiles(note: note)
    let lease = try LectureSessionLease(files: files, id: document.id)
    let audio = try files.file("audio.wav", for: document.id)
    guard !FileManager.default.fileExists(atPath: audio.path) else { throw CocoaError(.fileWriteFileExists) }
    try LectureAudio.checkCapacity(audio.deletingLastPathComponent())
    var pending = document
    pending.transcriptionPending = true
    pending.noteSnapshot = String(text.prefix(250_000))
    pending.recordingIssue = nil
    pending.checkpoint = nil
    pending.started = Date()
    let newRecorder = try openRecorder(audio, LectureAudio.settings)
    guard newRecorder.record() else {
      newRecorder.stop()
      // A refused start must never register a class session or block a retry.
      if (try? audio.resourceValues(forKeys: [.fileSizeKey]).fileSize) == 0 {
        try? FileManager.default.removeItem(at: audio)
      }
      throw LectureError.failedRecording
    }
    do { try files.save(pending) }
    catch { newRecorder.stop(); throw error }
    self.lease = lease
    microphoneID = token
    lastMoment = nil
    recorder = newRecorder
    liveNote = pending.noteSnapshot
    current = document.id
    issue = nil
    paused = false
    recording = note
    meter.reset()
    (newRecorder as? MacMicrophone)?.interrupted = { [weak self] in
      guard self?.microphoneID == token else { return }
      self?.stop(warning: .interrupted)
    }
    monitoring = Task { [weak self] in
      var lastStorageCheck = 0.0
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
        guard let self, self.microphoneID == token, let mic = self.recorder else { return }
        if self.paused { continue }
        guard mic.capturing else { self.stop(warning: .interrupted); return }
        let elapsed = mic.currentTime
        self.meter.sample(time: elapsed, decibels: mic.level)
        if elapsed - lastStorageCheck > 20 {
          lastStorageCheck = elapsed
          do { try LectureAudio.checkCapacity(audio.deletingLastPathComponent(), seconds: 30) }
          catch LectureError.outOfSpace { self.stop(warning: .outOfSpace); return }
          catch { /* Inaccessible volume statistics are not proof of a full disk. */ }
        }
      }
    }
  }

  /// Use audio time, not wall time. A pause should never move a bookmark.
  @discardableResult
  func markMoment(label: String) throws -> LectureMoment {
    guard let note = recording, let id = current, let recorder, !shuttingDown else {
      throw LectureError.noSavedAudio
    }
    let seconds = paused ? meter.seconds : max(meter.seconds, recorder.currentTime)
    let files = LectureFiles(note: note)
    var doc = try files.load(id)
    var marks = doc.moments ?? []
    if let last = marks.last, abs(last.seconds - seconds) < 0.4 { return last }
    guard marks.count < 2048 else { throw LectureError.oversized }
    let moment = LectureMoment(at: seconds, label: label)
    marks.append(moment)
    doc.moments = marks
    doc.noteSnapshot = liveNote
    try files.save(doc, progressOnly: true)
    lastMoment = moment
    return moment
  }

  func togglePause() {
    guard let recorder, recording != nil else { return }
    if paused {
      guard recorder.record() else { stop(warning: .interrupted); return }
      paused = false
    } else {
      meter.sample(time: recorder.currentTime, decibels: recorder.level)
      recorder.pause()
      paused = true
    }
  }

  func stop() { stop(warning: nil) }

  private func stop(warning: LectureError?) {
    guard let note = recording, let recorder, let id = current else { return }
    let endingRecap = cancelCatchUp()
    do {
      let document = try finishRecording(recorder, note: note, id: id, warning: warning)
      transcribe(document: document, note: note, text: liveNote, after: endingRecap)
    } catch { lease = nil; issue = error.localizedDescription; revision += 1 }
  }

  private func finishRecording(_ recorder: any LectureRecording, note: URL, id: UUID, warning: LectureError? = nil) throws -> LectureDocument {
    monitoring?.cancel()
    monitoring = nil
    let elapsed = max(meter.seconds, recorder.currentTime)
    recorder.stop()
    MicrophoneUse.release(microphoneID)
    microphoneID = nil
    self.recorder = nil
    recording = nil
    paused = false
    let files = LectureFiles(note: note)
    var document = try files.load(id)
    let url = try files.file("audio.wav", for: id)
    // Device time may reset on pause, sleep or interruption. Measure the file.
    if let sample = try? AVAudioFile(forReading: url), sample.fileFormat.sampleRate > 0, warning == nil {
      document.audioSeconds = Double(sample.length) / sample.fileFormat.sampleRate
    } else {
      document.audioSeconds = warning == nil ? elapsed : 0
    }
    document.recordingIssue = warning?.localizedDescription
    document.noteSnapshot = liveNote
    document.transcriptionPending = true
    try files.save(document)
    return document
  }

  func importAudio(_ source: URL, note: URL, document: LectureDocument, text: String) async throws {
    guard !shuttingDown, !occupied else { throw LectureError.busy }
    let files = LectureFiles(note: note)
    let lease = try LectureSessionLease(files: files, id: document.id)
    let audio = try files.file("audio.wav", for: document.id)
    guard !FileManager.default.fileExists(atPath: audio.path) else { throw CocoaError(.fileWriteFileExists) }
    preparing = true
    importing = note
    issue = nil
    current = document.id
    liveNote = String(text.prefix(250_000))
    defer { conversion = nil; preparing = false; importing = nil }
    let task = Task.detached(priority: .utility) { try LectureAudio.normalize(source, to: audio) }
    conversion = task
    var pending = document
    pending.audioSeconds = try await withTaskCancellationHandler {
      try await task.value
    } onCancel: { task.cancel() }
    pending.importedAudioName = source.lastPathComponent
    pending.started = Date()
    pending.transcriptionPending = true
    pending.noteSnapshot = liveNote
    try files.save(pending)
    guard !shuttingDown else { return }
    self.lease = lease
    preparing = false
    transcribe(document: pending, note: note, text: liveNote)
  }

  /// Called via AppKit's terminateLater pathway. Join owned inference tasks before returning,
  /// including the child-process cleanup in their cancellation handlers.
  func prepareForQuit() async -> Bool {
    shuttingDown = true
    let activeRecap = cancelCatchUp()
    if let conversion {
      conversion.cancel()
      _ = await conversion.result
    }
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
    guard !shuttingDown, !occupied else { return }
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
        pending.transcriptionPending = true
        pending.noteSnapshot = liveNote
        try files.save(pending, progressOnly: true)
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
        let utterances = try await LectureTranscriber.read(audio, package: workerPackage, resuming: pending.checkpoint,
          detectSpeech: !UserDefaults.standard.bool(forKey: LectureTranscriber.skipDetectionKey),
          checkpoint: { checkpoint in
            try await self.checkpoint(checkpoint, files: files, id: document.id)
          }) { value in
          await MainActor.run { self.fraction = value }
        }
        try Task.checkCancellation()
        var saved = try files.load(document.id)
        saved.transcript = utterances
        if utterances.isEmpty && saved.recordingIssue == nil {
          saved.recordingIssue = "No clear speech was recognised. Listen to the recording or add a script."
        }
        saved.noteSnapshot = liveNote
        let snapshot = liveNote, script = saved.script
        saved.points = await Task.detached(priority: .utility) {
          LectureDocument.brief(note: snapshot, script: script, voice: utterances)
        }.value
        try Task.checkCancellation()
        saved.synopsis = nil
        saved.summaryIssue = nil
        try files.save(saved)
        let normalPackage = Bundle.main.resourceURL?.appendingPathComponent("LocalAssistant")
        let engine = workerPackage == normalPackage ? AssistantEngine.shared : AssistantEngine(package: workerPackage)
        var complete = try await LectureSynopsis.update(saved, in: files, engine: engine)
        try Task.checkCancellation()
        complete.checkpoint = nil
        complete.transcriptionPending = false
        try files.save(complete)
        await didFinishClass?(files.note, complete.id)
      } catch is CancellationError { issue = "Transcription stopped. The audio is saved." }
      catch { issue = error.localizedDescription }
    }
  }

  private func checkpoint(_ progress: LectureCheckpoint, files: LectureFiles, id: UUID) throws {
    try Task.checkCancellation()
    guard current == id, processing == files.note, !shuttingDown else { throw CancellationError() }
    var pending = try files.load(id)
    pending.checkpoint = progress
    pending.noteSnapshot = liveNote
    try files.save(pending, progressOnly: true)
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

  func cancelTranscription() { conversion?.cancel(); processingTask?.cancel() }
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
