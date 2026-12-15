import SwiftUI

struct NotePreview: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @AppStorage("AetherNotes.paperRuling") private var showRuling = true
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @State private var history: [NoteFile]
  @State private var page: PreviewPage?
  @State private var problem: String?
  @State private var linkMessage: String?
  private var current: NoteFile { history[history.count - 1] }
  private var next: NoteFile? {
    guard page?.note.id == current.id else { return nil }
    return page?.next(excluding: history)
  }

  init(session: NotesSession, first: NoteFile) {
    self.session = session
    _history = State(initialValue: [first])
  }

  var body: some View {
    let theme = session.vaultStyle.theme
    VStack(spacing: 0) {
      HStack {
        Label("Note preview", systemImage: "eye").font(.headline)
        Spacer()
        Button("Back", systemImage: "chevron.left") { moveBack() }
          .keyboardShortcut(.leftArrow, modifiers: .command)
          .disabled(history.count < 2)
        Button("Next related", systemImage: "chevron.right") { if let next { visit(next) } }
          .keyboardShortcut(.rightArrow, modifiers: .command)
          .help(next.map { "Preview \($0.title) (⌘→)" } ?? "No unvisited connections")
          .disabled(next == nil)
        Divider().frame(height: 18)
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(14)
      Divider()
      ScrollViewReader { proxy in
        ScrollView {
          VStack(alignment: .leading, spacing: 12) {
            if let picture = session.covers.art(for: current.url) {
              CoverBand(picture: picture).frame(height: 100).clipShape(session.vaultStyle.look.tile(15))
            }
            Text(session.relativePath(current)).font(.caption).foregroundStyle(.secondary)
            Text(current.title).font(.system(.largeTitle, design: session.vaultStyle.readingFace.design, weight: .bold))
              .accessibilityAddTraits(.isHeader)
            if let page, page.note.id == current.id {
              LazyVStack(alignment: .leading, spacing: session.vaultStyle.spacing.points + 3) {
                if page.blocks.isEmpty { Text("This note has no body text.").foregroundStyle(.secondary) }
                ForEach(page.blocks) { block in
                  previewLine(block).id(block.anchor ?? "block-\(block.id)")
                }
                if page.shortened { Text("Open the note to read the rest.").font(.caption).foregroundStyle(.secondary) }
              }
              .font(.system(.body, design: session.vaultStyle.readingFace.design)).textSelection(.enabled)
              Divider().padding(.vertical, 4)
              Label("Related notes", systemImage: "point.3.connected.trianglepath.dotted").font(.headline)
              if page.related.isEmpty {
                Text("No related pages found. Connect pages with a [[wiki-link]] or a shared topic tag.").foregroundStyle(.secondary)
              }
              ForEach(page.related) { match in
                Button {
                  visit(match.page)
                } label: {
                  HStack {
                    VStack(alignment: .leading, spacing: 3) {
                      Text(match.page.title).fontWeight(.medium)
                      Text(match.reason).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption)
                  }.padding(8).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Preview \(match.page.title), \(match.reason)")
              }
            } else if let problem { Text(problem).foregroundStyle(.secondary) }
            else { ProgressView("Loading preview…").controlSize(.small) }
            if let linkMessage { Text(linkMessage).font(.callout).foregroundStyle(.secondary) }
          }.padding(24).frame(maxWidth: session.vaultStyle.measure.points, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }.id(current.id)
        .transition(reduceMotion ? .identity : .asymmetric(
          insertion: .opacity.combined(with: .offset(x: 16)),
          removal: .opacity.combined(with: .offset(x: -10))))
        .environment(\.openURL, OpenURLAction { address in
          guard address.scheme == "aether-note" else { return ["http", "https"].contains(address.scheme ?? "") ? .systemAction : .discarded }
          let items = URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems ?? []
          let value = items.first(where: { $0.name == "target" })?.value ?? ""
          guard let vault = session.vault, let url = WikiLinkIndex(vault: vault, notes: session.catalog.notes).resolve(value, from: current.url),
                let found = session.catalog.notes.first(where: { $0.url == url }) else {
            linkMessage = "This link doesn’t resolve to a unique note in the vault."
            return .handled
          }
          if found.id != current.id { visit(found) }
          else if let anchor = items.first(where: { $0.name == "anchor" })?.value { proxy.scrollTo(anchor, anchor: .top) }
          return .handled
        })
      }
      .foregroundStyle(theme?.ink ?? .primary)
      .background { if showRuling, let theme { PaperRuling(preset: theme) } }
      .background(theme?.paper ?? Color(nsColor: .textBackgroundColor))
      Divider()
      HStack {
        if let next, let suggestion = page?.related.first(where: { $0.id == next.id }) {
          Button { visit(next) } label: {
            HStack(spacing: 8) {
              Image(systemName: suggestion.isIdea ? "sparkles" : "link")
                .foregroundStyle(session.vaultStyle.effectiveAccent)
              VStack(alignment: .leading, spacing: 2) {
                Text("Next • " + next.title).fontWeight(.medium).lineLimit(1)
                Text(suggestion.reason).lineLimit(1).font(.caption).foregroundStyle(.secondary)
              }
              Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain).help("Preview " + next.title + " (⌘→)")
        } else if history.count > 1 {
          Text("From " + history[history.count - 2].title).lineLimit(1).foregroundStyle(.secondary)
        }
        Spacer()
        Button("Open note", systemImage: "doc.text") {
          let url = current.url
          dismiss()
          session.openLinkedPage(url)
        }.disabled(page?.note.id != current.id)
      }.padding(12)
    }
    .frame(minWidth: 470, idealWidth: 590, minHeight: 370, idealHeight: 510)
    .task(id: "\(current.url.path):\(session.catalogRevision):\(session.semanticSuggestions)") {
      page = nil
      problem = nil
      guard let vault = session.vault else { problem = "The vault is closed."; return }
      let note = current, notes = session.catalog.notes
      let draft = session.note == note.url ? session.text : nil
      let muted = session.dismissedLinks(for: note.url)
      let job = Task.detached(priority: .userInitiated) {
        try PreviewPage.load(note: note, draft: draft, vault: vault, notes: notes, dismissed: muted)
      }
      do {
        let result = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
        guard !Task.isCancelled, current.id == note.id else { return }
        page = result
        if session.semanticSuggestions {
          let ideas = (try? await session.ideas(for: note, draft: draft)) ?? []
          guard !Task.isCancelled, current.id == note.id, !ideas.isEmpty else { return }
          let combined = await Task.detached(priority: .utility) {
            try PreviewPage.load(note: note, draft: draft, vault: vault, notes: notes, ideas: ideas, dismissed: muted)
          }.result
          if !Task.isCancelled, current.id == note.id, case .success(let updated) = combined { page = updated }
        }
      } catch {
        if !Task.isCancelled && current.id == note.id { problem = error.localizedDescription }
      }
    }
  }

  @ViewBuilder private func previewLine(_ block: MarkdownBlock) -> some View {
    let line = block.source
    if block.isCode { Text(verbatim: line).font(.system(.callout, design: .monospaced)) }
    else if let heading = line.firstMatch(of: /^(#{1,6})\s+(.*)$/) {
      inline(String(heading.output.2)).font(heading.output.1.count <= 2 ? .title3.bold() : .headline)
        .accessibilityAddTraits(.isHeader).padding(.top, 4)
    } else if let task = line.firstMatch(of: /^\s*[-*+]\s+\[([ xX])\]\s+(.*)$/) {
      Label { inline(String(task.output.2)) } icon: {
        Image(systemName: task.output.1 == " " ? "square" : "checkmark.square").accessibilityLabel(task.output.1 == " " ? "Incomplete" : "Complete")
      }
    } else { inline(line) }
  }
  private func inline(_ text: String) -> Text {
    let source = WikiLink.preview(text)
    return (try? AttributedString(markdown: source, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))).map(Text.init) ?? Text(verbatim: text)
  }
  private func visit(_ note: NoteFile) {
    guard current.id != note.id else { return }
    withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { history.append(note) }
    problem = nil
    linkMessage = nil
  }
  private func moveBack() {
    guard history.count > 1 else { return }
    withAnimation(reduceMotion ? nil : .smooth(duration: 0.22)) { _ = history.removeLast() }
    problem = nil
    linkMessage = nil
  }
}
