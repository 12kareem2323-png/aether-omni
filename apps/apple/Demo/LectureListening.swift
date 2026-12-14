import AVFAudio
import SwiftUI

/// A single playback transport for the full recording and the temporary catch-up clip.
@MainActor final class LecturePlayer: ObservableObject {
  @Published private(set) var playing = false
  @Published private(set) var position: Double = 0
  @Published private(set) var duration: Double = 0
  private var player: AVAudioPlayer?
  private var tick: Task<Void, Never>?
  private var url: URL?

  func play(_ audio: URL, at seconds: Double? = nil) throws {
    if audio != url || player == nil {
      reset()
      let sound = try AVAudioPlayer(contentsOf: audio)
      player = sound
      url = audio
      duration = sound.duration
    }
    guard let player, duration > 0 else { throw LectureError.noSavedAudio }
    seek(seconds ?? (position >= duration ? 0 : position))
    guard player.play() else { throw LectureError.unsupported }
    playing = true
    tick?.cancel()
    tick = Task { [weak self] in
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
        guard let self, let player = self.player else { return }
        if !player.isPlaying {
          self.playing = false
          self.position = self.duration
          return
        }
        self.position = player.currentTime
      }
    }
  }

  func seek(_ seconds: Double) {
    guard seconds.isFinite else { return }
    position = max(0, duration > 0 ? min(seconds, duration) : seconds)
    player?.currentTime = position
  }

  func pause() {
    tick?.cancel()
    player?.pause()
    if let player { position = player.currentTime }
    playing = false
  }

  func reset() {
    tick?.cancel()
    player?.stop()
    player = nil
    url = nil
    playing = false
    position = 0
    duration = 0
  }

  func toggle(_ source: URL) throws {
    if playing && source == url { pause(); return }
    let requested = position
    try play(source, at: duration > 0 && requested >= duration ? 0 : requested)
  }
}

struct LectureTransport: View {
  @ObservedObject var player: LecturePlayer
  let seconds: Double
  let toggle: () -> Void
  var body: some View {
    HStack(spacing: 10) {
      Button(action: toggle) {
        Image(systemName: player.playing ? "pause.fill" : "play.fill").frame(width: 22, height: 24)
      }.accessibilityLabel(player.playing ? "Pause playback" : "Play recording")
        .buttonStyle(.borderedProminent).clipShape(Circle())
      Button("Back 10 seconds", systemImage: "gobackward.10") { player.seek(player.position - 10) }
        .labelStyle(.iconOnly).buttonStyle(.plain)
      Text(LectureDocument.time(player.position)).monospacedDigit()
      Slider(value: Binding(get: { min(seconds, player.position) }, set: { player.seek($0) }),
        in: 0...max(0.1, seconds)).controlSize(.small).accessibilityLabel("Playback position")
      Text(LectureDocument.time(seconds)).monospacedDigit().foregroundStyle(.secondary)
      Button("Forward 10 seconds", systemImage: "goforward.10") { player.seek(min(seconds, player.position + 10)) }
        .labelStyle(.iconOnly).buttonStyle(.plain)
    }.font(.callout)
  }
}

struct LectureTranscript: View {
  let segments: [LectureUtterance]
  let play: (Double) -> Void
  @State private var search = ""
  @State private var copied = false
  @State private var expanded = false
  var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      HStack {
        TextField("Search this transcript", text: $search, prompt: Text("Search this transcript"))
          .textFieldStyle(.roundedBorder)
        Button(copied ? "Copied" : "Copy text", systemImage: copied ? "checkmark" : "doc.on.doc") {
          let lines = segments.map { "[\(LectureDocument.time($0.start))] \($0.text)" }
          let clipboard = NSPasteboard.general
          clipboard.clearContents()
          copied = clipboard.setString(lines.joined(separator: "\n"), forType: .string)
        }
      }.padding(.vertical, 6)
      let matches = segments.indices.filter { search.isEmpty || segments[$0].text.localizedCaseInsensitiveContains(search) }
      if matches.isEmpty {
        Text("No matching speech").foregroundStyle(.secondary).padding(.vertical)
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 10) {
            ForEach(matches, id: \.self) { i in
              let segment = segments[i]
              HStack(alignment: .firstTextBaseline, spacing: 10) {
                Button(LectureDocument.time(segment.start)) { play(segment.start) }
                  .buttonStyle(.link).monospacedDigit().help("Play from this sentence")
                Text(verbatim: segment.text).textSelection(.enabled)
                  .fixedSize(horizontal: false, vertical: true)
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 10)
        }.frame(height: min(246, CGFloat(matches.count * 50 + 36)))
      }
    } label: {
      Text("Full transcript").font(.headline)
    }
  }
}

struct ClassLiveStatus: View {
  @ObservedObject var meter: InputMeter
  let paused: Bool
  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: paused ? "pause.circle.fill" : "record.circle.fill").foregroundStyle(paused ? .orange : .red)
      Text(LectureDocument.time(meter.seconds)).monospacedDigit().fontWeight(.medium)
    }.fixedSize().accessibilityLabel("\(paused ? "Paused" : "Recording") \(LectureDocument.time(meter.seconds))")
  }
}

extension NotesSession {
  /// Only use a line from the page that owns the active recording.
  var currentMomentLabel: String {
    guard note != nil, note == LectureCapture.shared.recording,
          let offset = editingLineOffset, hasActiveParagraph, !isEditing else { return "" }
    let source = text as NSString
    guard offset >= 0, offset < source.length else { return "" }
    let range = source.lineRange(for: NSRange(location: offset, length: 0))
    guard range.location == offset, range.length < 4000 else { return "" }
    let line = source.substring(with: range)
    guard !line.hasPrefix("!["), !line.hasPrefix("[Whiteboard](") else { return "" }
    return WritingLine(line).content(of: line)
  }
}

struct LectureRecordingIndicator: View {
  @ObservedObject var session: NotesSession
  @ObservedObject private var capture = LectureCapture.shared
  @ObservedObject private var voice = QuickDictation.shared
  var body: some View {
    if let note = capture.recording ?? capture.importing ?? capture.processing {
      if capture.recording != nil {
        Button {
          do { try capture.markMoment(label: session.currentMomentLabel) }
          catch { session.error = error.localizedDescription }
        } label: {
          Label(capture.lastMoment.map { "Marked " + LectureDocument.time($0.seconds) } ?? "Mark moment",
            systemImage: capture.lastMoment == nil ? "bookmark" : "bookmark.fill")
        }.keyboardShortcut("b", modifiers: [.command, .shift])
          .help("Bookmark this point in the recording with the active paragraph (⇧⌘B)")
      }
      Menu {
        Button("Open class session", systemImage: "waveform") {
          if session.note != note { session.openNote(note) }
          if session.note == note { session.showingLecture = true }
        }
        if capture.recording != nil {
          Button(capture.paused ? "Resume" : "Pause", systemImage: capture.paused ? "play" : "pause") { capture.togglePause() }
          Button("Stop and make brief", systemImage: "stop.fill") { capture.stop() }
        } else { Button("Stop processing") { capture.cancelTranscription() } }
      } label: {
        if capture.recording != nil { ClassLiveStatus(meter: capture.meter, paused: capture.paused) }
        else {
          Text(capture.importing != nil ? "Importing…" : (capture.fraction >= 1 ? "Summarising…" : "\(Int(capture.fraction * 100))% transcribed"))
            .font(.caption.monospacedDigit())
        }
      }.help(note.deletingPathExtension().lastPathComponent + " • Class session")
    }
    if voice.state == .listening {
      Button("Finish dictation", systemImage: "mic.circle.fill") { voice.finish() }.tint(.red)
    }
  }
}
