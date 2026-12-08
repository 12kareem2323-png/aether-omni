import AppKit
import AVFAudio
import SwiftUI

struct LectureRecordingIndicator: View {
  @ObservedObject private var capture = LectureCapture.shared
  var body: some View {
    if capture.recording != nil {
      Button { capture.stop() } label: {
        Label("Stop recording", systemImage: "stop.circle.fill").foregroundStyle(.red)
      }.help("Stop lecture microphone recording and create the brief")
    }
  }
}

struct LecturePanel: View {
  let text: String
  let noteURL: URL
  var initialSession: UUID? = nil
  @ObservedObject private var capture = LectureCapture.shared
  @Environment(\.dismiss) private var dismiss
  @State private var document = LectureDocument()
  @State private var stored: [UUID] = []
  @State private var message: String?
  @State private var busy = false
  @State private var isPreparing = false
  @State private var editingScript = false
  @State private var scriptDraft = ""
  @State private var scriptIssue: String?
  @State private var selectedSource: LectureEvidence?
  @State private var player: AVAudioPlayer?

  private var files: LectureFiles { LectureFiles(note: noteURL) }
  private var recordingHere: Bool { capture.recording == noteURL }
  private var transcribingHere: Bool { capture.processing == noteURL }
  private var inUse: Bool { capture.recording != nil || capture.processing != nil || isPreparing }
  private var hasAudio: Bool {
    guard let file = try? files.file("audio.wav", for: document.id) else { return false }
    return FileManager.default.fileExists(atPath: file.path)
  }

  var body: some View {
    VStack(alignment: .trailing, spacing: 0) {
      Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).padding(12)
      ScrollView { controls.padding(18).frame(maxWidth: .infinity, alignment: .leading) }
    }.frame(minWidth: 440, idealWidth: 500, minHeight: 360, idealHeight: 500)
  }

  private var controls: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label("Lecture", systemImage: "waveform").font(.headline)
        Spacer()
        Menu {
          Button("New session") {
            document = LectureDocument()
            player?.stop()
            selectedSource = nil
            message = nil
          }
          ForEach(stored, id: \.self) { id in
            if let date = try? files.file("session.json", for: id).resourceValues(forKeys: [.creationDateKey]).creationDate {
              Button(date.formatted(date: .abbreviated, time: .shortened)) { load(id) }
            }
          }
        } label: { Image(systemName: "clock.arrow.circlepath") }
        .disabled(inUse || busy).accessibilityLabel("Lecture sessions").fixedSize()
      }
      HStack {
        if recordingHere {
          Button("Stop recording", systemImage: "stop.circle.fill") { capture.stop() }
        } else if transcribingHere {
          ProgressView(value: capture.fraction).frame(maxWidth: 96)
          Button("Stop transcription") { capture.cancelTranscription() }
        } else if hasAudio {
          if !document.needsAudioRecovery { Button("Play", systemImage: "play.fill") { play(0) } }
          Button(document.needsAudioRecovery ? "Recover recording" : (document.transcriptionPending == true ? "Resume transcription" : "Transcribe")) { capture.transcribe(document: document, note: noteURL, text: text) }
            .disabled(inUse)
        } else {
          Button("Record microphone", systemImage: "mic") {
            guard !isPreparing else { return }
            isPreparing = true
            Task {
              do { try await capture.start(note: noteURL, document: document, text: text); load(document.id); refreshIDs() }
              catch { message = error.localizedDescription }
              isPreparing = false
            }
          }.disabled(inUse)
        }
      }
      if !inUse, hasAudio, document.needsAudioRecovery {
        Text("Recording was interrupted. Recover the saved audio to transcribe it and finish your class brief.").font(.callout)
      }
      if recordingHere {
        Button(capture.recapping ? "Catching up…" : "Last 5 minutes", systemImage: "clock.arrow.circlepath") {
          capture.catchUp(for: noteURL)
        }.disabled(capture.recapping)
        if let recap = capture.recap {
          Text("\(LectureDocument.time(recap.window.start))–\(LectureDocument.time(recap.window.end))")
            .font(.caption).foregroundStyle(.secondary)
          Text(verbatim: recap.text).textSelection(.enabled)
          DisclosureGroup(recap.usesModel ? "Sources for this recap" : "Transcript excerpts") {
            ForEach(recap.sources) { source in
              Button(source.label) { selectedSource = source }.buttonStyle(.link)
            }
          }.font(.caption)
        }
        if let error = capture.recapIssue { Text(error).font(.caption) }
      }
      if transcribingHere { Text(capture.fraction >= 1 ? "Writing the local summary…" : "Transcribing in English on this Mac…").font(.caption) }
      HStack {
        Button(document.script.isEmpty ? "Add script" : "Edit script") {
          scriptDraft = document.script
          scriptIssue = nil
          editingScript = true
        }
        .disabled(busy || transcribingHere)
        Button(busy ? "Working…" : "Make brief") { makeBrief() }
          .disabled(busy || (text.isEmpty && document.script.isEmpty && document.transcript.isEmpty))
      }
      if let synopsis = document.synopsis {
        Text("Summary").font(.subheadline.weight(.semibold))
        Text(verbatim: synopsis.text).textSelection(.enabled)
        DisclosureGroup("Sources used for this summary") {
          ForEach(synopsis.sources) { source in
            Button(source.label) { selectedSource = source }.buttonStyle(.link)
          }
        }.font(.caption)
      }
      if let issue = document.summaryIssue {
        Text("Source brief saved. " + issue + " Use Make brief to retry.").font(.caption).foregroundStyle(.secondary)
      }
      if !document.points.isEmpty {
        ForEach(LectureTopic.allCases, id: \.self) { topic in
          let points = document.points.filter { $0.topic == topic }
          if !points.isEmpty {
            Text(topic.rawValue).font(.subheadline.weight(.semibold)).padding(.top, 4)
            ForEach(points) { point in
              VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: point.source.text).textSelection(.enabled)
                HStack {
                  Button(point.source.label) { selectedSource = point.source }
                    .buttonStyle(.link).font(.caption)
                  if topic == .action {
                    let key = point.id + point.source.text
                    if document.reminderIDs[key] != nil {
                      Image(systemName: "checkmark").accessibilityLabel("Added to Reminders")
                    } else {
                      Button("Add reminder") { addReminder(point) }.font(.caption).disabled(busy)
                    }
                  }
                }
              }
            }
          }
        }
        Button("Show brief in Finder", systemImage: "folder") {
          guard let url = try? files.file("Brief.md", for: document.id) else { return }
          NSWorkspace.shared.activateFileViewerSelecting([url])
        }.font(.caption)
      }
      if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
    }
    .sheet(isPresented: $editingScript) {
      VStack(alignment: .leading, spacing: 12) {
        Text("Class script or transcript").font(.title3.weight(.semibold))
        TextEditor(text: $scriptDraft).font(.body)
          .accessibilityLabel("Class script or transcript").frame(minHeight: 180)
        if let scriptIssue { Text(scriptIssue).font(.callout).foregroundStyle(.secondary) }
        HStack {
          Spacer()
          Button("Cancel") { editingScript = false }.keyboardShortcut(.cancelAction)
          Button("Save script") {
            do {
              guard scriptDraft.utf8.count <= 2_000_000 else { throw LectureError.oversized }
              var changed = document
              changed.script = scriptDraft
              changed.synopsis = nil
              changed.summaryIssue = nil
              changed.noteSnapshot = String(text.prefix(250_000))
              changed.points = LectureDocument.brief(note: changed.noteSnapshot, script: changed.script, voice: changed.transcript)
              try files.save(changed)
              document = changed
              refreshIDs()
              message = nil
              editingScript = false
            } catch { scriptIssue = error.localizedDescription }
          }.keyboardShortcut(.defaultAction)
        }
      }.padding(18).frame(width: 460, height: 320)
    }
    .sheet(item: $selectedSource) { source in
      VStack(alignment: .leading, spacing: 12) {
        Text(source.label).font(.headline)
        ScrollView { Text(verbatim: source.text).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
        HStack {
          if let seconds = source.seconds, hasAudio { Button("Play from \(LectureDocument.time(seconds))") { play(seconds) } }
          Spacer()
          Button("Done") { selectedSource = nil }.keyboardShortcut(.defaultAction)
        }
      }.padding(18).frame(width: 400, height: 210)
    }
    .onAppear {
      refreshIDs()
      if let selected = initialSession ?? stored.first { load(selected) }
    }
    .onChange(of: capture.revision) { _, _ in
      if (try? files.file("session.json", for: document.id)).map({ FileManager.default.fileExists(atPath: $0.path) }) == true {
        load(document.id)
      }
      refreshIDs()
      if let error = capture.issue { message = error }
    }
    .onChange(of: text) { _, value in capture.noteChanged(value, for: noteURL) }
    .onDisappear { player?.stop() }
  }

  private func load(_ id: UUID) {
    do { player?.stop(); document = try files.load(id); message = nil }
    catch { message = error.localizedDescription }
  }

  private func refreshIDs() {
    do { stored = try files.list() } catch { message = error.localizedDescription }
  }

  private func play(_ time: Double) {
    do {
      player?.stop()
      let audioURL: URL
      let seek: Double
      if recordingHere, let recap = capture.recap, time >= recap.window.start {
        audioURL = recap.playback
        seek = time - recap.window.start
      } else {
        audioURL = try files.playableAudio(for: document)
        seek = time
      }
      let sound = try AVAudioPlayer(contentsOf: audioURL)
      sound.currentTime = seek
      player = sound
      sound.play()
    } catch { message = error.localizedDescription }
  }

  private func makeBrief() {
    var changed = document
    changed.noteSnapshot = String(text.prefix(250_000))
    changed.points = LectureDocument.brief(note: changed.noteSnapshot, script: changed.script, voice: changed.transcript)
    changed.synopsis = nil
    changed.summaryIssue = nil
    busy = true
    Task {
      defer { busy = false }
      do {
        try files.save(changed)
        document = try await LectureSynopsis.update(changed, in: files)
        refreshIDs()
        message = changed.points.isEmpty ? "Add a sentence to the note or script to make a brief." : nil
      } catch { message = error.localizedDescription }
    }
  }

  private func addReminder(_ point: LecturePoint) {
    guard !busy, point.topic == .action else { return }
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
