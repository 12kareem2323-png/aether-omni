import AVFoundation
import SwiftUI

/// A capture belongs to a precise editor position. A slow transcript must never
/// replace a different selection or move itself into a different note.
struct DictationTarget: Equatable {
  let note: URL
  let block: Int?
  let draft: String
  let range: NSRange
  let revision: UInt64

  func inserting(_ speech: String) -> (String, NSRange)? {
    let spoken = speech.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    guard !spoken.isEmpty, let slice = Range(range, in: draft) else { return nil }
    let left = draft[..<slice.lowerBound], right = draft[slice.upperBound...]
    let prefix = left.last.map { !$0.isWhitespace && !"([«“/".contains($0) } ?? false
    let suffix = right.first.map { !$0.isWhitespace && !",.:;!?)]»”".contains($0) } ?? false
    let piece = (prefix ? " " : "") + spoken + (suffix ? " " : "")
    return (String(left) + piece + String(right), NSRange(location: range.location + piece.utf16.count, length: 0))
  }
}

@MainActor final class QuickDictation: ObservableObject {
  enum State: Equatable { case idle, requesting, listening, transcribing, review, failed }
  static let shared = QuickDictation()
  @Published private(set) var state: State = .idle
  @Published private(set) var issue: String?
  @Published private(set) var transcript = ""
  private(set) var target: DictationTarget?
  let meter = InputMeter()
  private var job: Task<Void, Never>?
  private var microphone: (any LectureRecording)?
  private var folder: URL?
  private var lease: UUID?
  private var request = UUID()
  private let package: URL?
  private let permission: @Sendable () async -> Bool
  private let makeDevice: @MainActor (URL, [String: Any]) throws -> any LectureRecording

  init(package: URL? = Bundle.main.resourceURL?.appendingPathComponent("LocalAssistant"),
       permission: @escaping @Sendable () async -> Bool = { await AVCaptureDevice.requestAccess(for: .audio) },
       makeDevice: @escaping @MainActor (URL, [String: Any]) throws -> any LectureRecording = { try MacMicrophone($0, settings: $1) }) {
    self.package = package
    self.permission = permission
    self.makeDevice = makeDevice
  }
  var busy: Bool { state == .listening || state == .transcribing || state == .requesting }
  private func directory() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("AetherVoice-\(UUID())", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o700])
    self.folder = folder
    return folder
  }

  func start(at target: DictationTarget, autoFinish: Bool) {
    guard !busy, state != .review else { return }
    cancel()
    self.target = target
    state = .requesting
    let token = request
    do { lease = try MicrophoneUse.reserve() }
    catch { fail(error); return }
    job = Task { [self] in
      do {
        let allowed = await permission()
        try Task.checkCancellation()
        guard request == token else { return }
        guard allowed else { throw LectureError.microphone }
        let directory = try directory()
        try LectureAudio.checkCapacity(directory, seconds: 120)
        let mic = try makeDevice(directory.appendingPathComponent("voice.wav"), LectureAudio.settings)
        microphone = mic
        guard mic.record() else { throw LectureError.failedRecording }
        (mic as? MacMicrophone)?.interrupted = { [weak self] in
          if self?.request == token { self?.finish() }
        }
        state = .listening
        var lastSpeech: Double?
        let started = ContinuousClock.now
        while !Task.isCancelled {
          try await Task.sleep(for: .milliseconds(120))
          guard request == token else { return }
          let db = mic.level, elapsed = mic.currentTime
          meter.sample(time: elapsed, decibels: db)
          if db > -45 { lastSpeech = elapsed }
          if !mic.capturing || elapsed >= 120 || started.duration(to: .now) > .seconds(125) ||
             (autoFinish && (lastSpeech.map { elapsed - $0 >= 1.8 } ?? (elapsed > 12))) {
            finish()
            return
          }
        }
      } catch { if token == request && !Task.isCancelled { fail(error) } }
    }
  }

  func finish() {
    guard state == .listening, let folder else { return }
    job?.cancel()
    stopInput()
    recognise(folder: folder, file: nil)
  }

  func fromFile(_ url: URL, at target: DictationTarget) {
    guard !busy, state != .review else { return }
    cancel()
    self.target = target
    do { recognise(folder: try directory(), file: url) }
    catch { fail(error) }
  }

  private func recognise(folder: URL, file: URL?) {
    let package = package, token = request
    state = .transcribing
    job = Task {
      defer { try? FileManager.default.removeItem(at: folder) }
      do {
        let audio = folder.appendingPathComponent("voice.wav")
        if let file {
          let read = Task.detached(priority: .userInitiated) {
            try LectureAudio.normalize(file, to: audio, limit: 120)
          }
          _ = try await withTaskCancellationHandler { try await read.value } onCancel: { read.cancel() }
        }
        try Task.checkCancellation()
        let words = try await LectureTranscriber.read(audio, package: package) { _ in }
        try Task.checkCancellation()
        guard token == request else { return }
        let result = words.map(\.text).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw LectureWindowError.quiet }
        transcript = result
        state = .review
        job = nil
      } catch {
        if token == request && !Task.isCancelled { fail(error) }
      }
    }
  }

  private func stopInput() {
    microphone?.stop()
    microphone = nil
    MicrophoneUse.release(lease)
    lease = nil
  }

  private func fail(_ error: Error) {
    cancel()
    if case LectureError.oversized = error {
      issue = "For audio longer than two minutes, use Class session → Import audio."
    } else if case LectureError.recognition = error {
      issue = "Couldn’t recognise this sentence. Try again or check your input device."
    } else { issue = error.localizedDescription }
    state = .failed
  }

  func cancel() {
    request = UUID()
    job?.cancel()
    job = nil
    stopInput()
    if let folder, state != .transcribing { try? FileManager.default.removeItem(at: folder) }
    folder = nil
    meter.reset()
    issue = nil
    transcript = ""
    target = nil
    state = .idle
  }
}

struct AudioMeterView: View {
  @ObservedObject var meter: InputMeter
  var paused = false
  @Environment(\.accessibilityReduceMotion) private var reduce
  var body: some View {
    HStack(spacing: 8) {
      Text(LectureDocument.time(meter.seconds)).font(.body.monospacedDigit().weight(.medium))
      HStack(spacing: 2) {
        ForEach(0..<12, id: \.self) { index in
          Capsule().fill(!paused && Double(index) / 12 < meter.power ? Color.accentColor : Color.secondary.opacity(0.18))
            .frame(width: 3, height: 6 + CGFloat(index) * 0.85)
        }
      }.animation(reduce ? nil : .linear(duration: 0.1), value: meter.power)
        .accessibilityLabel("Microphone level").accessibilityValue("\(Int(meter.power * 100)) percent")
      if meter.quiet && !paused { Image(systemName: "mic.slash").foregroundStyle(.orange).help("Very low input. Check your microphone.") }
    }.fixedSize()
  }
}

struct DictationBar: View {
  @ObservedObject var voice: QuickDictation
  let insert: () -> Void
  var body: some View {
    if voice.state != .idle {
      HStack(spacing: 10) {
        switch voice.state {
        case .listening:
          Image(systemName: "mic.fill").foregroundStyle(.red)
          ViewThatFits {
            HStack { Text("Listening"); AudioMeterView(meter: voice.meter) }
            AudioMeterView(meter: voice.meter)
            Text("Listening")
          }
          Spacer()
          Button("Finish") { voice.finish() }.buttonStyle(.borderedProminent)
        case .transcribing, .requesting:
          ProgressView().controlSize(.small)
          Text(voice.state == .transcribing ? "Transcribing on this Mac…" : "Waiting for microphone access…")
          Spacer()
        case .review:
          Text(verbatim: voice.transcript).lineLimit(3).textSelection(.enabled)
          Spacer()
          Button("Insert here", action: insert).buttonStyle(.borderedProminent)
        case .failed:
          Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
          Text(voice.issue ?? "Dictation stopped.").fixedSize(horizontal: false, vertical: true)
          Spacer()
        case .idle: EmptyView()
        }
        Button { voice.cancel() } label: { Image(systemName: "xmark.circle.fill") }
          .buttonStyle(.plain).accessibilityLabel(voice.busy ? "Cancel dictation" : "Dismiss dictation")
      }.font(.callout).padding(12).workspaceGlass(radius: 16).padding(.horizontal, 16).padding(.bottom, 8)
    }
  }
}
