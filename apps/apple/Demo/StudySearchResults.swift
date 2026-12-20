import AppKit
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
  @State private var copied: String?
  @State private var explaining = false
  @State private var copyWarning: String?
  @Environment(\.noteTheme) private var theme
  @Environment(\.notebookReduceMotion) private var reduced

  var body: some View {
    let look = StudioLook(preset: theme)
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Label("Ask my notes", systemImage: look.icon("sparkles")).font(.headline).foregroundStyle(look.accent)
          Spacer()
          Label("On this Mac", systemImage: "lock").font(.caption).foregroundStyle(.secondary)
        }
        if running || explaining {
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
          ViewThatFits {
            HStack { sourceTitle }
            VStack(alignment: .leading) { sourceTitle }
          }
          if let mode = sources.first?.lookupMode {
            Label(mode.guidance(passages: sources.compactMap { $0.evidence?.text }), systemImage: "text.quote")
              .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          } else if sources.first?.possibleConnection == true {
            Text("I couldn’t find a direct answer. This page might be about the same idea.")
              .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
          }
          if reply?.answer != nil {
            Text("The explanation uses available excerpts from the first three results. Copy the source to quote it.")
              .font(.caption).foregroundStyle(.secondary)
          }
          if let copyWarning {
            Label(copyWarning, systemImage: "exclamationmark.triangle").font(.callout)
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
                  Text(verbatim: item.evidence?.text ?? item.excerpt).font(.callout).lineSpacing(1).lineLimit(item.lookupMode == nil ? 5 : nil)
                    .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(.secondary)
              }.padding(10).background(look.paper.opacity(0.68), in: look.tile(14))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).help("Open " + item.path)
            if let exact = item.evidence {
              HStack(spacing: 8) {
                Text(verbatim: exact.locator).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let pdf = exact.pdf {
                  Button("Open PDF", systemImage: "doc.richtext") {
                    do {
                      try item.validate(in: search.vault)
                      if !NSWorkspace.shared.open(pdf) { copyWarning = "Couldn’t open the original PDF." }
                    } catch { copyWarning = "The original changed. Search again to refresh it." }
                  }.buttonStyle(.link)
                }
                Button(copied == item.id ? "Copied" : "Copy with source",
                       systemImage: copied == item.id ? "checkmark" : "doc.on.doc") {
                  copy(item)
                }.buttonStyle(.link).fixedSize()
                  .accessibilityLabel("Copy passage and source from " + item.title)
              }.font(.caption).padding(.horizontal, 10)
            } else {
              Text("Search preview only. Open the original to check the wording.")
                .font(.caption).foregroundStyle(.secondary).padding(.leading, 10)
            }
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
      explaining = false
      copied = nil
      copyWarning = nil
      sources = []
      reply = nil
      error = nil
      guard ready else { return }
      do {
        let found = try await search.retrieve(question)
        try Task.checkCancellation()
        sources = found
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
    .task(id: explaining) {
      guard explaining, ready, !running else { return }
      error = nil
      do {
        let result = try await search.answer(question, using: sources)
        try Task.checkCancellation()
        reply = result
      } catch {
        guard !Task.isCancelled else { return }
        self.error = error.localizedDescription
        sources = []
      }
      explaining = false
    }
  }

  @ViewBuilder private var sourceTitle: some View {
    if let mode = sources.first?.lookupMode {
      Label(mode.heading, systemImage: "text.magnifyingglass").font(.headline)
    } else if sources.first?.possibleConnection == true {
      Label("Possible connection", systemImage: "link").font(.headline)
    } else {
      Text("Matching passages").font(.headline)
    }
    if !running && reply?.answer == nil && sources.prefix(3).contains(where: { $0.canExplain }) {
      Button(explaining ? "Stop" : "Explain locally", systemImage: explaining ? "stop.circle" : "sparkles") {
        explaining.toggle()
      }.buttonStyle(StudioActionStyle(small: true))
    }
  }

  private func copy(_ item: StudySource) {
    copied = nil
    copyWarning = nil
    let root = search.vault
    Task {
      do {
        let citation = try await Task.detached(priority: .userInitiated) { try item.citation(in: root) }.value
        try item.validate(in: root)
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if pasteboard.setString(citation, forType: .string) { copied = item.id }
        else { copyWarning = "The clipboard is busy. Try again." }
      } catch {
        copyWarning = "This passage changed. Search again before copying it."
      }
    }
  }
}
