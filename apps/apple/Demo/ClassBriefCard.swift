import Foundation
import SwiftUI

/// A page only needs the summary and the session location. Long transcripts,
/// checkpoints and source notes can be released when the panel is closed.
struct BriefPreview: Sendable {
  let id: UUID
  let date: Date
  let stamp: CatalogFileStamp
  let pending: Bool
  let progress: Double?
  let seconds: Double
  let warning: String?
  let sources: [LectureEvidence]
  let actions: [LectureEvidence]
  let instructions: [LectureEvidence]
  let livePoints: Bool

  init(_ doc: LectureDocument, stamp: CatalogFileStamp) {
    id = doc.id
    date = doc.started
    self.stamp = stamp
    pending = doc.transcriptionPending == true
    seconds = doc.audioSeconds
    progress = doc.checkpoint.map { Double($0.nextFrame) / 16_000 }
    warning = doc.recordingIssue ?? doc.summaryIssue
    livePoints = !doc.points.isEmpty
    actions = doc.points.filter { $0.topic == .action }.map(\.source)
    instructions = doc.points.filter { $0.topic == .expectation }.map(\.source)
    let accounts = doc.points.filter { $0.topic == .account }.map(\.source)
    let included = Set(accounts.map(\.id))
    var seen = Set<String>()
    let ranked = (doc.synopsis?.sources ?? []) + accounts
    sources = Array(ranked.filter { included.contains($0.id) && seen.insert($0.id).inserted }.prefix(3))
  }

  func destination(_ evidence: LectureEvidence, note: URL, title: String, vault: URL) throws -> ClassMatch {
    guard evidence.id.hasPrefix("V") || evidence.id.hasPrefix("S") else { throw NoteFileError.changed }
    let match = ClassMatch(page: note, title: title, lecture: id, date: date,
      kind: evidence.seconds == nil ? .script : .recording,
      excerpt: evidence.body, query: evidence.body, seconds: evidence.seconds, stamp: stamp)
    try match.validate(in: vault)
    return match
  }
}

struct ClassBriefCard: View {
  @ObservedObject var session: NotesSession
  @ObservedObject private var capture = LectureCapture.shared
  let note: URL
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var revision = 0
  @State private var latest: BriefPreview?
  @State private var expanded = false
  @State private var issue: String?
  private struct SourcePanel: Identifiable {
    let id: UUID
    let hit: ClassMatch?
  }
  @State private var panel: SourcePanel?
  private var look: StudioLook { session.vaultStyle.look }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if let latest, latest.livePoints || (capture.recording != note && capture.processing != note) {
        let pending = latest.pending && capture.recording != note && capture.processing != note
        VStack(alignment: .leading, spacing: 13) {
          HStack(spacing: 9) {
            Image(systemName: "waveform").foregroundStyle(look.accent)
              .frame(width: 30, height: 30).background(look.accent.opacity(0.12), in: Circle())
            Text(pending ? "Unfinished class recording" : "Class brief")
              .font(.system(size: 16, weight: .semibold, design: look.design)).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 3)
            if latest.seconds > 0 {
              Text(LectureDocument.time(latest.seconds)).monospacedDigit().font(.caption)
                .accessibilityLabel("Recording duration " + LectureDocument.time(latest.seconds))
            }
            Text(latest.date, format: .dateTime.day().month()).font(.caption).foregroundStyle(.secondary)
          }
          if pending, let progress = latest.progress, latest.seconds > 0 {
            ProgressView(value: min(1, progress / latest.seconds))
            Text("Saved through " + LectureDocument.time(progress) + ". Resume in Class session.")
              .font(.caption).foregroundStyle(.secondary)
          }
          if let warning = latest.warning { Text(warning).font(.caption).foregroundStyle(.secondary) }
          if let issue { Label(issue, systemImage: "info.circle").font(.callout) }
          ForEach(Array(latest.sources.prefix(expanded ? 3 : 1))) { source in
            sourceRow(source, latest: latest)
          }
          if let instruction = latest.instructions.first {
            Label { Text(verbatim: instruction.body).fixedSize(horizontal: false, vertical: true) }
              icon: { Image(systemName: "flag").foregroundStyle(look.accent) }.font(.callout)
          }
          if !latest.actions.isEmpty {
            ForEach(Array(latest.actions.prefix(expanded ? 3 : 1))) { next in
              Label { Text(verbatim: next.body).fixedSize(horizontal: false, vertical: true) }
                icon: { Image(systemName: "checklist").foregroundStyle(look.contrasting) }
                .font(.callout)
            }
          }
          if latest.sources.count > 1 || latest.actions.count > 1 {
            Button(expanded ? "Show less" : "More sources and actions", systemImage: expanded ? "chevron.up" : "chevron.down") {
              withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { expanded.toggle() }
            }.font(.callout).buttonStyle(.plain).foregroundStyle(look.accent)
          }
          ViewThatFits(in: .horizontal) {
            HStack { controls(latest, pending: pending) }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading) { controls(latest, pending: pending) }
          }
        }
        .padding(15).frame(maxWidth: .infinity, alignment: .leading)
        .modifier(StudioSurface(radius: look.radius * 0.82, tint: look.accent))
        .padding(.top, 8)
        .transition(reduceMotion ? .identity : .opacity)
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .lectureFilesDidSave).receive(on: RunLoop.main)) { notice in
      if let updated = notice.object as? URL, updated.standardizedFileURL == note.standardizedFileURL { revision &+= 1 }
    }
    .task(id: revision) {
      let files = LectureFiles(note: note)
      let worker = Task.detached(priority: .utility) { () -> BriefPreview? in
        for id in (try? files.list()) ?? [] {
          if Task.isCancelled { return nil }
          guard let url = try? files.file("session.json", for: id), let stamp = CatalogFileStamp(url),
                let doc = try? files.load(id), CatalogFileStamp(url) == stamp else { continue }
          if !doc.points.isEmpty || doc.recordingIssue != nil { return BriefPreview(doc, stamp: stamp) }
          if doc.transcriptionPending == true, let file = try? files.file("audio.wav", for: id),
            FileManager.default.fileExists(atPath: file.path) { return BriefPreview(doc, stamp: stamp) }
        }
        return nil
      }
      let next = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
      guard !Task.isCancelled else { return }
      if next?.id != latest?.id { expanded = false; issue = nil }
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { latest = next }
    }
    .sheet(item: $panel) { source in
      LecturePanel(text: NoteFiles.body(session.text), noteURL: note, initialSession: source.id,
                   session: session, searchMatch: source.hit)
    }
  }

  private func sourceRow(_ source: LectureEvidence, latest: BriefPreview) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      if source.id.hasPrefix("V") || source.id.hasPrefix("S") {
        Button {
          guard let vault = session.vault else { return }
          do {
            let hit = try latest.destination(source, note: note, title: session.title, vault: vault)
            issue = nil
            panel = SourcePanel(id: latest.id, hit: hit)
          } catch {
            issue = "The saved session changed. Check the refreshed brief."
            revision &+= 1
          }
        } label: {
          HStack(spacing: 6) {
            Image(systemName: source.seconds == nil ? "doc.text" : "waveform")
            Text(verbatim: source.label)
            Image(systemName: "arrow.up.right").font(.caption2)
          }.font(.caption.weight(.semibold)).foregroundStyle(look.contrasting)
            .padding(.horizontal, 9).padding(.vertical, 4).background(look.contrasting.opacity(0.10), in: Capsule())
        }.buttonStyle(.plain).help("Go to this part of the class").accessibilityLabel("Open " + source.label)
      } else { Text(verbatim: source.label).font(.caption.weight(.medium)).foregroundStyle(.secondary) }
      Text(verbatim: source.body).font(.system(size: 14)).lineSpacing(2).textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func controls(_ latest: BriefPreview, pending: Bool) -> some View {
    Button(pending ? "Review unfinished recording" : "Full class", systemImage: "doc.text.magnifyingglass") {
      panel = SourcePanel(id: latest.id, hit: nil)
    }.buttonStyle(StudioActionStyle(small: true))
    if !pending, latest.livePoints {
      Button("Quiz me", systemImage: "rectangle.stack") {
        session.tutorRequest = TutorRequest(prompt: "Quiz me", reviewSession: latest.id)
      }.buttonStyle(StudioActionStyle(prominent: true, small: true))
    }
  }
}
