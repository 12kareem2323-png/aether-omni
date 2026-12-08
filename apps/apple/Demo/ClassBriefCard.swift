import Foundation
import SwiftUI

/// Show a brief beside the note that supplied it, including when its recorder panel is closed.
struct ClassBriefCard: View {
  @ObservedObject var session: NotesSession
  @ObservedObject private var capture = LectureCapture.shared
  let note: URL
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var revision = 0
  @State private var latest: LectureDocument?
  @State private var reviewing = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let latest, !latest.points.isEmpty || (capture.recording != note && capture.processing != note) {
        let pending = latest.transcriptionPending == true && capture.recording != note && capture.processing != note
        VStack(alignment: .leading, spacing: 10) {
          HStack {
            Label(pending ? "Unfinished class recording" : "Class brief", systemImage: "waveform").font(.headline)
            Spacer()
            Text(latest.started, format: .dateTime.day().month()).font(.caption).foregroundStyle(.secondary)
          }
          if let summary = latest.synopsis?.text {
            Text(verbatim: summary).lineLimit(4).textSelection(.enabled)
          } else if let point = latest.points.first {
            Text(verbatim: point.source.text).lineLimit(3).textSelection(.enabled)
          }
          if let next = latest.points.first(where: { $0.topic == .action }) {
            Label { Text(verbatim: next.source.text).lineLimit(2) } icon: { Image(systemName: "checklist") }
              .font(.callout)
          }
          Button(pending ? "Review unfinished recording" : "Review brief and sources", systemImage: "doc.text.magnifyingglass") { reviewing = true }
            .buttonStyle(.link)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(.tint.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
        .padding(.top, 8)
        .transition(reduceMotion ? .identity : .opacity)
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .lectureFilesDidSave).receive(on: RunLoop.main)) { notice in
      if let updated = notice.object as? URL, updated.standardizedFileURL == note.standardizedFileURL { revision &+= 1 }
    }
    .task(id: revision) {
      let files = LectureFiles(note: note)
      let worker = Task.detached(priority: .utility) { () -> LectureDocument? in
        for id in (try? files.list()) ?? [] {
          if Task.isCancelled { return nil }
          guard let doc = try? files.load(id) else { continue }
          if !doc.points.isEmpty { return doc }
          if doc.transcriptionPending == true, let file = try? files.file("audio.wav", for: id),
            FileManager.default.fileExists(atPath: file.path) { return doc }
        }
        return nil
      }
      let next = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
      guard !Task.isCancelled else { return }
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { latest = next }
    }
    .sheet(isPresented: $reviewing) {
      LecturePanel(text: NoteFiles.body(session.text), noteURL: note, initialSession: latest?.id)
    }
  }
}
