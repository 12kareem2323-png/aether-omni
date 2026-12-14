import SwiftUI

struct StudySearchResults: View {
  let question: String
  let search: StudySearch
  let ready: Bool
  let open: (StudySource) -> Void
  let continueInTutor: () -> Void
  @State private var sources = [StudySource]()
  @State private var reply: StudySearch.Reply?
  @State private var error: String?
  @State private var running = true
  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    let look = StudioLook(preset: theme)
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Label("Ask my notes", systemImage: look.icon("sparkles")).font(.headline).foregroundStyle(look.accent)
          Spacer()
          Label("On this Mac", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
        }
        if running {
          HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(!ready ? "Updating your index…" : sources.isEmpty ? "Looking for passages…" : "Reading the sources…")
              .font(.callout).foregroundStyle(.secondary)
          }
        } else if let explanation = reply?.answer {
          VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: explanation).font(.system(size: 15, design: look.design)).lineSpacing(3)
              .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Text("Local AI can make mistakes. Check the sources below.").font(.caption).foregroundStyle(.secondary)
          }.frame(maxWidth: .infinity, alignment: .leading).padding(13)
            .background(look.accent.opacity(0.09), in: look.tile(14))
            .transition(reduced ? .identity : .opacity.combined(with: .offset(y: 6)))
        } else if let message = error ?? reply?.message {
          Label(message, systemImage: "info.circle").foregroundStyle(.secondary)
        } else if sources.isEmpty {
          Text("I didn’t find enough about this in your notes. Try a different question, ask the tutor or search the web.")
            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        if !sources.isEmpty {
          Text("Matching passages").font(.headline)
          if reply?.answer != nil && sources.count > 3 {
            Text("The answer uses the first three matches.").font(.caption).foregroundStyle(.secondary)
          }
          ForEach(Array(sources.enumerated()), id: \.element.id) { index, item in
            Button { open(item) } label: {
              HStack(alignment: .top, spacing: 10) {
                Text("\(index + 1)").font(.caption.weight(.semibold)).monospacedDigit()
                  .frame(width: 24, height: 24).foregroundStyle(look.accent)
                  .background(look.accent.opacity(0.11), in: look.tile(9))
                VStack(alignment: .leading, spacing: 4) {
                  Text(item.title).font(.headline).lineLimit(1)
                  Text(item.kind + " · " + item.path).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                  Text(verbatim: item.excerpt).font(.callout).lineSpacing(1).lineLimit(4)
                    .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
              }.padding(10).background(look.paper.opacity(0.68), in: look.tile(14))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).help("Open " + item.path)
          }
        }
        if let followUp = reply?.followUp {
          Text("Check your understanding").font(.headline)
          Text(verbatim: followUp).fixedSize(horizontal: false, vertical: true)
        }
        if !running {
          Button("Ask Study Tutor", systemImage: "bubble.left.and.bubble.right", action: continueInTutor)
            .buttonStyle(StudioActionStyle(small: true)).help("Ask a separate question in the on-device tutor")
        }
      }.padding(.vertical, 6).padding(.horizontal, 3).frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduced ? nil : .smooth(duration: 0.22), value: running)
    }
    .task(id: ready) {
      running = true
      sources = []
      reply = nil
      error = nil
      guard ready else { return }
      do {
        let found = try await search.retrieve(question)
        try Task.checkCancellation()
        sources = found
        let result = try await search.answer(question, using: found)
        try Task.checkCancellation()
        reply = result
        running = false
      } catch is CancellationError { }
      catch {
        if !Task.isCancelled {
          self.error = error.localizedDescription
          sources = []
          running = false
        }
      }
    }
  }
}
