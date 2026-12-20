import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct LecturePanel: View {
  let text: String
  let noteURL: URL
  var initialSession: UUID? = nil
  var session: NotesSession? = nil
  var searchMatch: ClassMatch? = nil
  @ObservedObject private var capture = LectureCapture.shared
  @Environment(\.dismiss) private var dismiss
  @StateObject private var player = LecturePlayer()
  @State private var document = LectureDocument()
  @State private var stored: [UUID] = []
  @State private var message: String?
  @State private var busy = false
  @State private var isPreparing = false
  @State private var editingScript = false
  @State private var scriptDraft = ""
  @State private var scriptIssue: String?
  @State private var selectedSource: LectureEvidence?
  @State private var addedToNote = false
  @AppStorage(LectureTranscriber.skipDetectionKey) private var skipDetection = false

  private var files: LectureFiles { LectureFiles(note: noteURL) }
  private var recordingHere: Bool { capture.recording == noteURL }
  private var transcribingHere: Bool { capture.processing == noteURL }
  private var importingHere: Bool { capture.importing == noteURL }
  private var inUse: Bool { capture.occupied || isPreparing || busy }
  private var hasAudio: Bool {
    guard let file = try? files.playableAudio(for: document) else { return false }
    return FileManager.default.fileExists(atPath: file.path)
  }

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if let match = searchMatch, document.id == match.lecture {
            VStack(alignment: .leading, spacing: 5) {
              Label(match.label, systemImage: "text.magnifyingglass").font(.headline)
              Text(verbatim: match.excerpt).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(.tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
          }
          sessionControls
          if let message {
            Label(message, systemImage: "info.circle").font(.callout).textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true)
          }
          if let marks = document.moments, !marks.isEmpty {
            DisclosureGroup("Marked moments (\(marks.count))") {
              LazyVStack(alignment: .leading, spacing: 9) {
                ForEach(marks) { mark in
                  Button {
                    play(mark.seconds)
                  } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                      Label(LectureDocument.time(mark.seconds), systemImage: recordingHere ? "bookmark.fill" : "play.circle")
                        .font(.callout.monospacedDigit())
                      Text(verbatim: mark.title).lineLimit(2).multilineTextAlignment(.leading)
                      Spacer()
                    }.contentShape(Rectangle())
                  }.buttonStyle(.borderless).disabled(recordingHere || !hasAudio || transcribingHere)
                }
              }.padding(.top, 7)
            }
          }
          if !recordingHere && !transcribingHere && !importingHere {
            if let warning = document.recordingIssue {
              Label(warning, systemImage: "waveform.badge.exclamationmark").font(.callout)
            }
            if !document.transcript.isEmpty {
              LectureTranscript(segments: document.transcript, play: play).id(document.id)
              Divider()
            }
            brief
          }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .frame(minWidth: 460, idealWidth: 552, minHeight: 370, idealHeight: 552)
    .sheet(isPresented: $editingScript) { scriptEditor }
    .sheet(item: $selectedSource) { source in
      VStack(alignment: .leading, spacing: 12) {
        Text(source.label).font(.headline)
        ScrollView { Text(verbatim: source.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
        HStack {
          if let seconds = source.seconds, hasAudio || recordingHere {
            Button("Play from \(LectureDocument.time(seconds))", systemImage: "play.fill") { play(seconds) }
          }
          Spacer()
          Button("Done") { selectedSource = nil }.keyboardShortcut(.defaultAction)
        }
      }.padding(18).frame(width: 400, height: 210)
    }
    .onAppear {
      refreshIDs()
      let current = (recordingHere || transcribingHere || importingHere) ? capture.current : nil
      if let id = current ?? initialSession ?? stored.first, stored.contains(id) { load(id) }
      if document.id == capture.current { message = capture.issue }
      if let match = searchMatch {
        if document.id == match.lecture, let time = match.seconds { player.seek(time) }
        if document.id != match.lecture { message = "Finish the current session before opening this result." }
      }
    }
    .onChange(of: capture.revision) { _, _ in
      refreshIDs()
      if let id = capture.current, stored.contains(id) {
        load(id)
        message = capture.issue
      }
    }
    .onChange(of: text) { _, value in capture.noteChanged(value, for: noteURL) }
    .onDisappear { player.reset() }
  }

  private var header: some View {
    HStack(spacing: 12) {
      StudyMark(.recording, size: 38)
      VStack(alignment: .leading, spacing: 3) {
        Text("Class session").font(.title3.weight(.semibold))
        Text(noteURL.deletingPathExtension().lastPathComponent)
          .lineLimit(1).font(.caption).foregroundStyle(.secondary)
      }
      Spacer()
      Menu {
        Button("New session", systemImage: "plus") { startFresh() }
        if !stored.isEmpty { Divider() }
        ForEach(stored, id: \.self) { id in
          if let date = try? files.file("session.json", for: id).resourceValues(forKeys: [.creationDateKey]).creationDate {
            Button {
              load(id)
            } label: {
              if id == document.id { Label(date.formatted(date: .abbreviated, time: .standard), systemImage: "checkmark") }
              else { Text(date.formatted(date: .abbreviated, time: .standard)) }
            }
          }
        }
      } label: { Label("History", systemImage: "clock.arrow.circlepath") }
        .disabled(inUse).fixedSize().accessibilityLabel("Session history")
      Button(recordingHere ? "Keep writing" : "Done") { dismiss() }.keyboardShortcut(.cancelAction)
        .disabled(isPreparing && !importingHere)
    }.padding(.horizontal, 20).padding(.vertical, 14)
  }

  private var sessionControls: some View {
    VStack(alignment: .leading, spacing: 14) {
      if recordingHere {
        HStack {
          Label(capture.paused ? "Paused" : "Recording", systemImage: capture.paused ? "pause.circle.fill" : "record.circle.fill")
            .font(.headline).foregroundStyle(capture.paused ? .orange : .red)
          Spacer()
          AudioMeterView(meter: capture.meter, paused: capture.paused)
        }
        HStack {
          Button(capture.paused ? "Resume" : "Pause", systemImage: capture.paused ? "play" : "pause") {
            capture.togglePause()
          }
          Button("Mark moment", systemImage: "bookmark") {
            do {
              let moment = try capture.markMoment(label: session?.currentMomentLabel ?? "")
              document = try files.load(document.id)
              message = "Marked " + LectureDocument.time(moment.seconds)
            } catch { message = error.localizedDescription }
          }.keyboardShortcut("b", modifiers: [.command, .shift])
          Spacer()
          Button("Stop and make brief", systemImage: "stop.fill") {
            player.reset()
            capture.stop()
          }.buttonStyle(.borderedProminent).tint(.red)
        }
        Text("Keep writing closes this panel. You can still pause or stop in the toolbar.").font(.callout).foregroundStyle(.secondary)
        Divider()
        catchUp
      } else if transcribingHere || importingHere {
        HStack {
          Text(importingHere ? "Preparing your audio…" : capture.fraction >= 1 ? "Writing the class brief…" : "Transcribing on this Mac…").font(.headline)
          Spacer()
          Button("Cancel") { capture.cancelTranscription() }
        }
        if !importingHere && capture.fraction < 1 {
          HStack {
            ProgressView(value: capture.fraction)
            Text(capture.fraction, format: .percent.precision(.fractionLength(0))).monospacedDigit()
          }
        } else { ProgressView().progressViewStyle(.linear) }
        Text(importingHere ? "Your original file stays where it is." : "You can keep writing. Aether saves progress with the recording.").font(.callout).foregroundStyle(.secondary)
      } else {
        if hasAudio {
          HStack {
            Text(document.importedAudioName ?? document.started.formatted(date: .abbreviated, time: .shortened))
              .lineLimit(1).font(.headline)
            Spacer()
            Button("New session", systemImage: "plus", action: startFresh).disabled(inUse)
          }
          if !document.needsAudioRecovery {
            LectureTransport(player: player, seconds: document.audioSeconds) {
              do { try player.toggle(files.playableAudio(for: document)) } catch { message = error.localizedDescription }
            }
          } else {
            Text("Recording stopped unexpectedly. Recover the saved audio and continue from the last checkpoint.")
              .font(.callout).fixedSize(horizontal: false, vertical: true)
          }
          HStack {
            Button(document.needsAudioRecovery ? "Recover recording" : (document.transcriptionPending == true ? "Resume transcription" : "Transcribe again"), systemImage: "waveform") {
              player.reset()
              message = nil
              capture.transcribe(document: document, note: noteURL, text: text)
            }.disabled(inUse)
            Spacer()
            Button("Show audio", systemImage: "folder") {
              if let url = try? files.playableAudio(for: document) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
          }
        } else {
          Text("Record a class or bring your own audio").font(.headline)
          Text("Aether combines English speech with this note and your script. Audio and transcripts stay beside your note. Get permission before recording.")
            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          HStack {
            Button("Record microphone", systemImage: "mic.fill") { record() }.buttonStyle(.borderedProminent)
            Button("Import audio…", systemImage: "waveform.badge.plus") { importAudio() }
          }.disabled(inUse)
        }
        Divider()
        HStack {
          Button(document.script.isEmpty ? "Add script" : "Edit script", systemImage: "doc.text") {
            scriptDraft = document.script
            scriptIssue = nil
            editingScript = true
          }
          Spacer()
          if busy { ProgressView().controlSize(.small) }
          Button(document.points.isEmpty ? "Make brief" : "Refresh brief", systemImage: "text.alignleft") {
            makeBrief()
          }.disabled(text.isEmpty && document.script.isEmpty && document.transcript.isEmpty)
        }.disabled(inUse)
        Toggle("Detect speech in class recordings", isOn: Binding(
          get: { !skipDetection }, set: { skipDetection = !$0 }
        )).toggleStyle(.switch).controlSize(.small).disabled(inUse)
          .help("Reduces false words during pauses. If a quiet voice is missing, turn this off and transcribe again. The recording stays unchanged.")
        if capture.occupied && !isPreparing {
          Text("Finish the class session in the toolbar to start another.").font(.caption).foregroundStyle(.secondary)
        }
      }
    }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
      .background(.tint.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
      .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.tint.opacity(0.12)) }
  }

  @ViewBuilder private var catchUp: some View {
    HStack {
      Button(capture.recapping ? "Catching up…" : "Last 5 minutes", systemImage: "clock.arrow.circlepath") {
        player.reset()
        capture.catchUp(for: noteURL)
      }.disabled(capture.recapping)
      if capture.recapping { ProgressView().controlSize(.small) }
      if let recap = capture.recap {
        Spacer()
        Text("\(LectureDocument.time(recap.window.start))–\(LectureDocument.time(recap.window.end))")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
    if let recap = capture.recap {
      Text(verbatim: recap.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
      ForEach(recap.sources) { source in
        Button(source.label) { selectedSource = source }.buttonStyle(.link).font(.caption)
      }
    }
    if let error = capture.recapIssue { Text(error).font(.caption) }
  }

  @ViewBuilder private var brief: some View {
    if let synopsis = document.synopsis {
      Label("Summary", systemImage: "text.alignleft").font(.headline)
      Text(verbatim: synopsis.text).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
      DisclosureGroup("Sources used for this summary") {
        ForEach(synopsis.sources) { source in
          Button(source.label) { selectedSource = source }.buttonStyle(.link)
        }
      }.font(.caption)
    }
    if let issue = document.summaryIssue {
      Text("Source brief saved. " + issue + " Use Refresh brief to retry.").font(.caption).foregroundStyle(.secondary)
    }
    if !document.points.isEmpty {
      ForEach([LectureTopic.action, .expectation, .account], id: \.self) { topic in
        let points = document.points.filter { $0.topic == topic }
        if !points.isEmpty {
          Text(topic.rawValue).font(.headline)
          ForEach(points) { point in
            VStack(alignment: .leading, spacing: 5) {
              Text(verbatim: point.source.body).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
              HStack {
                Button(point.source.label) { selectedSource = point.source }.buttonStyle(.link).font(.caption)
                if topic == .action {
                  if document.reminderIDs[point.id + point.source.text] != nil {
                    Label("In Reminders", systemImage: "checkmark").font(.caption).foregroundStyle(.secondary)
                  } else {
                    Button("Add reminder", systemImage: "bell.badge") { addReminder(point) }.font(.caption).disabled(inUse)
                  }
                }
              }
            }
          }
        }
      }
      Divider()
      HStack {
        Button("Show brief in Finder", systemImage: "folder") {
          if let url = try? files.file("Brief.md", for: document.id) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        if let session, session.note == noteURL, !session.isEditing {
          Spacer()
          Button(addedToNote ? "Inserted" : "Insert into note", systemImage: addedToNote ? "checkmark" : "text.badge.plus") {
            session.pageCommands.send(.markup(document.markdown().trimmingCharacters(in: .whitespacesAndNewlines)))
            addedToNote = true
          }.disabled(addedToNote || inUse)
        }
      }
    } else if !hasAudio && message == nil {
      Label("Your summary, sources and next actions will appear here.", systemImage: "list.bullet.clipboard")
        .foregroundStyle(.secondary).font(.callout)
    }
  }

  private var scriptEditor: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Class script or transcript").font(.title3.weight(.semibold))
      TextEditor(text: $scriptDraft).font(.body).accessibilityLabel("Class script or transcript").frame(minHeight: 180)
      if let scriptIssue { Text(scriptIssue).font(.callout).foregroundStyle(.secondary) }
      HStack {
        Spacer()
        Button("Cancel") { editingScript = false }.keyboardShortcut(.cancelAction)
        Button("Save and make brief") {
          guard scriptDraft.utf8.count <= 2_000_000 else { scriptIssue = LectureError.oversized.localizedDescription; return }
          editingScript = false
          makeBrief(script: scriptDraft)
        }.keyboardShortcut(.defaultAction)
      }
    }.padding(18).frame(width: 470, height: 320)
  }

  private func startFresh() {
    guard !inUse else { return }
    player.reset()
    document = LectureDocument()
    selectedSource = nil
    message = nil
    addedToNote = false
  }

  private func record() {
    guard !inUse else { return }
    isPreparing = true
    message = nil
    Task {
      defer { isPreparing = false }
      do {
        try await capture.start(note: noteURL, document: document, text: text)
        load(document.id)
        refreshIDs()
      } catch { message = error.localizedDescription }
    }
  }

  private func importAudio() {
    guard !inUse else { return }
    let picker = NSOpenPanel()
    picker.title = "Import class audio"
    picker.allowedContentTypes = [.audio]
    picker.allowsMultipleSelection = false
    guard picker.runModal() == .OK, let file = picker.url else { return }
    isPreparing = true
    message = nil
    Task {
      defer { isPreparing = false }
      do {
        try await capture.importAudio(file, note: noteURL, document: document, text: text)
        load(document.id)
        refreshIDs()
      } catch is CancellationError { message = "Import cancelled." }
      catch { message = error.localizedDescription }
    }
  }

  private func load(_ id: UUID) {
    do { player.reset(); document = try files.load(id); message = nil; addedToNote = false }
    catch { message = error.localizedDescription }
  }

  private func refreshIDs() {
    do { stored = try files.list() } catch { message = error.localizedDescription }
  }

  private func play(_ time: Double) {
    do {
      if recordingHere, let recap = capture.recap, time >= recap.window.start {
        try player.play(recap.playback, at: time - recap.window.start)
      } else {
        try player.play(files.playableAudio(for: document), at: time)
      }
    } catch { message = error.localizedDescription }
  }

  private func makeBrief(script: String? = nil) {
    guard !inUse else { return }
    var changed = document
    changed.noteSnapshot = String(text.prefix(250_000))
    if let script { changed.script = script }
    changed.synopsis = nil
    changed.summaryIssue = nil
    busy = true
    let store = files
    Task {
      defer { busy = false }
      do {
        let input = changed
        changed.points = await Task.detached(priority: .utility) {
          LectureDocument.brief(note: input.noteSnapshot, script: input.script, voice: input.transcript)
        }.value
        try store.save(changed)
        document = changed
        refreshIDs()
        addedToNote = false
        let generated = try await LectureSynopsis.update(changed, in: store)
        if document.id == generated.id { document = generated }
        await session?.classFinished(note: store.note, sessionID: generated.id)
        message = changed.points.isEmpty ? "Add a sentence to the note or script to make a brief." : nil
      } catch { message = error.localizedDescription }
    }
  }

  private func addReminder(_ point: LecturePoint) {
    guard !inUse, point.topic == .action else { return }
    busy = true
    let originalID = document.id
    Task {
      defer { busy = false }
      do {
        let latest = try await LectureReminderAction.add(point, to: originalID, files: files)
        if document.id == originalID { document = latest }
        message = nil
      } catch { message = error.localizedDescription }
    }
  }
}
