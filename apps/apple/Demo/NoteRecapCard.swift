import SwiftUI

struct RecapResult {
  let page: URL
  let revision: UInt64
  let recap: NoteRecap
}

/// Mounted once per open editor, outside its lazy list. Don't make scrolling
/// to the end (or a separate class recording) a prerequisite for a recap.
struct RecapPreparation: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @Binding var output: RecapResult?
  @ObservedObject private var capture = LectureCapture.shared
  @ObservedObject private var dictation = QuickDictation.shared
  @AppStorage("AetherNotes.automaticRecap") private var automatic = true
  private struct Request: Equatable {
    let note: URL
    let revision: UInt64
    let manual: UUID?
    let enabled: Bool
    let paused: Bool
  }

  var body: some View {
    let request = Request(note: note, revision: session.textRevision, manual: session.recapRequest,
      enabled: automatic || session.recapRequest != nil,
      paused: session.note != note || session.isDirty || session.isEditing || session.tutorRequest != nil
        || dictation.busy || capture.recording != nil || capture.processing != nil)
    Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
      .task(id: request, priority: .utility) {
        if let current = output, current.page != note || current.revision != request.revision || !request.enabled {
          output = nil
        }
        guard request.enabled, !request.paused, output == nil else { return }
        do {
          if request.manual == nil { try await Task.sleep(for: .seconds(3)) }
          guard session.note == note, request.revision == session.textRevision else { return }
          let blocks = session.pageSnapshot.rows
          let state = ProcessInfo.processInfo
          let conserve = state.isLowPowerModeEnabled || state.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
          let worker = Task.detached(priority: .utility) {
            try await NoteRecap.prepare(blocks, engine: conserve && request.manual == nil ? nil : .shared)
          }
          let recap = try await withTaskCancellationHandler {
            try await worker.value
          } onCancel: { worker.cancel() }
          try Task.checkCancellation()
          guard session.note == note, request.revision == session.textRevision else { return }
          output = RecapResult(page: note, revision: request.revision, recap: recap)
        } catch { /* A later editor revision supersedes this one. */ }
      }
  }
}

struct NoteRecapCard: View {
  @ObservedObject var session: NotesSession
  let note: URL
  let result: RecapResult?
  @Environment(\.undoManager) private var undo
  @Environment(\.notebookReduceMotion) private var reduced
  @State private var expanded = false
  private var look: StudioLook { session.vaultStyle.look }

  var body: some View {
    Group {
      if let result, result.page == note, result.revision == session.textRevision {
        let brief = result.recap
        if !brief.isEmpty {
          VStack(alignment: .leading, spacing: 11) {
            Button {
              withAnimation(reduced ? nil : .snappy(duration: 0.24)) { expanded.toggle() }
            } label: {
              HStack(spacing: 9) {
                Image(systemName: look.icon("sparkles")).font(.body.weight(.medium))
                  .foregroundStyle(look.accent).frame(width: 29, height: 29)
                  .background(look.accent.opacity(0.12), in: look.tile(10))
                VStack(alignment: .leading, spacing: 3) {
                  Text("Note recap").font(.headline)
                  Text(brief.modelPicked ? "Selected on this Mac by local AI" : "From your writing")
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !expanded, !brief.next.isEmpty {
                  Label("\(brief.next.count)", systemImage: "checklist").font(.callout).monospacedDigit()
                }
                Image(systemName: "chevron.right").font(.caption.weight(.bold))
                  .rotationEffect(.degrees(expanded ? 90 : 0)).foregroundStyle(.secondary)
              }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded {
              section("Key ideas", brief.ideas, icon: "text.quote")
              section("Next steps & deadlines", brief.next, icon: "calendar.badge.clock")
              section("Open questions", brief.questions, icon: "questionmark.bubble")
              if brief.limited {
                Text("This recap covers the beginning of a long note.").font(.caption).foregroundStyle(.secondary)
              }
              Divider()
              HStack {
                Button("Quiz me", systemImage: "graduationcap") {
                  session.tutorRequest = .init(prompt: "Quiz me")
                }.buttonStyle(StudioActionStyle(small: true))
                Button("Copy recap", systemImage: "doc.on.doc") {
                  let pasteboard = NSPasteboard.general
                  pasteboard.clearContents()
                  pasteboard.setString(brief.markdown, forType: .string)
                }.buttonStyle(StudioActionStyle(small: true))
              }
            } else if let point = brief.ideas.first ?? brief.next.first ?? brief.questions.first {
              Text(verbatim: point.passage).font(.system(size: 14, design: look.design))
                .lineSpacing(2).lineLimit(2).foregroundStyle(.secondary)
            }
          }.padding(14)
            .background(look.accent.opacity(0.055), in: look.tile(18))
            .overlay { look.tile(18).strokeBorder(look.accent.opacity(0.17)) }
            .padding(.top, 12).transition(reduced ? .identity : .opacity)
        } else if session.recapRequest != nil {
          Label("Add a few sentences, questions or open tasks to recap this page.", systemImage: "text.alignleft")
            .font(.callout).foregroundStyle(.secondary).padding(.vertical, 10)
        }
      } else if session.recapRequest != nil {
        Text("Your recap will appear here when the page is saved and the assistant is free.")
          .font(.callout).foregroundStyle(.secondary).padding(.vertical, 10)
      }
    }.onChange(of: session.recapRequest, initial: true) { _, id in
      if id != nil { expanded = true }
    }
    .onChange(of: note) { _, _ in expanded = false }
  }

  @ViewBuilder private func section(_ title: String, _ points: [NoteRecap.Point], icon: String) -> some View {
    if !points.isEmpty {
      Text(title).font(.callout.weight(.semibold)).foregroundStyle(look.accent).padding(.top, 3)
      ForEach(Array(points.enumerated()), id: \.offset) { _, point in
        HStack(alignment: .top, spacing: 10) {
          Button {
            guard session.note == note, result?.revision == session.textRevision else { return }
            session.searchReveal = .init(note: note, offset: point.id)
          } label: {
            HStack(alignment: .top, spacing: 8) {
              Image(systemName: icon).foregroundStyle(.secondary).frame(width: 17)
              VStack(alignment: .leading, spacing: 4) {
                if !point.section.isEmpty {
                  Text(verbatim: point.section).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(verbatim: point.passage).font(.system(size: 14, design: look.design)).lineSpacing(3)
                  .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
              }.frame(maxWidth: .infinity, alignment: .leading)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).help("Go to the original paragraph")
          if let original = point.taskLine, let task = point.asTask {
            Button {
              guard result?.revision == session.textRevision,
                    session.changeParagraph(in: note, at: point.id, original: original, with: task,
                                            undo: undo, action: "Make Task from Recap") else { return }
              session.searchReveal = .init(note: note, offset: point.id)
            } label: { Image(systemName: "plus.square").frame(width: 26, height: 26) }
              .buttonStyle(.borderless).accessibilityLabel("Make this paragraph a task")
              .help("Add a checkbox to this paragraph")
          }
          Button {
            session.tutorRequest = .init(prompt: point.passage.hasSuffix("?") ? point.passage : "Explain this",
                                         selectedPassage: point.passage.hasSuffix("?") ? nil : point.passage)
          } label: { Image(systemName: "bubble.left").frame(width: 26, height: 26) }
            .buttonStyle(.borderless).accessibilityLabel("Ask the tutor about this passage")
            .help("Ask the tutor about this passage")
        }
      }
    }
  }
}
