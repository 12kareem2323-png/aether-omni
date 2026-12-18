import SwiftUI

/// Full-text search is separate from the title and path based Quick Open picker.
struct VaultSearchPanel: View {
  @ObservedObject var session: NotesSession
  @ObservedObject private var model: VaultSearchModel
  @Environment(\.dismiss) private var dismiss
  @FocusState private var focused: Bool
  @State private var selected = 0
  @State private var question: String?
  @Environment(\.notebookReduceMotion) private var reduced
  private var term: String { model.query.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var look: StudioLook { session.vaultStyle.look }
  @State private var classSearch = ClassSearch()
  @State private var matches = [ClassMatch]()
  @State private var revision = 0
  @State private var loadedInventory: Inventory?
  private var ready: Bool { loadedInventory != nil && loadedInventory == inventory }
  @State private var searchingClasses = false
  enum Scope: String, CaseIterable { case all = "All", notes = "Notes", classes = "Classes" }
  @State private var scope = Scope.all
  private var pageCount: Int { scope == .classes ? 0 : model.hits.count }
  // Keep the highlighted row fixed while the two asynchronous searches race.
  private var showClasses: Bool { scope == .classes || (scope == .all && !model.isSearching) }
  private var total: Int { pageCount + (showClasses ? matches.count : 0) }
  private struct Inventory: Equatable { let stamp: UInt64; let revision: Int }
  private struct Request: Equatable { let term: String; let inventory: Inventory? }
  private var inventory: Inventory? {
    guard scope != .notes, hasQuery else { return nil }
    return Inventory(stamp: session.catalogRevision, revision: revision)
  }
  @State private var isOpening = false
  @State private var openError: String?
  @State private var openingTask: Task<Void, Never>?

  init(session: NotesSession) {
    self.session = session
    self.model = session.vaultSearch
    _question = State(initialValue: session.openingQuestion)
  }

  private var hasQuery: Bool {
    !model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Search", systemImage: "text.magnifyingglass").font(.title2.weight(.semibold))
        StudioTabs(items: Scope.allCases, selected: $scope, title: { $0.rawValue })
          .frame(width: 205).padding(.leading, 12).accessibilityElement(children: .contain).accessibilityLabel("Search in")
        Spacer()
        Button("Close search", systemImage: "xmark.circle.fill") { dismiss() }
          .labelStyle(.iconOnly)
          .buttonStyle(.plain)
          .foregroundStyle(.secondary)
          .help("Close search (Escape)")
      }

      HStack(spacing: 10) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Search your notes or write a question", text: $model.query)
          .disabled(isOpening)
          .textFieldStyle(.plain)
          .font(.title3)
          .focused($focused)
          .accessibilityLabel("Search notes and classes")
          .help("Find words and phrases inside notes. Use arrow keys to choose a result.")
          .onSubmit {
            if question != nil || term.hasSuffix("?") && hasQuery { ask() }
            else { openSelected() }
          }
          .onKeyPress(.upArrow) {
            moveSelection(-1)
            return .handled
          }
          .onKeyPress(.downArrow) {
            moveSelection(1)
            return .handled
          }
        if model.isSearching || searchingClasses || isOpening {
          ProgressView().controlSize(.small)
            .accessibilityLabel(isOpening ? "Opening matching paragraph" : "Searching notes")
        }
      }
      .padding(10)
      .background(look.paper.opacity(0.82), in: look.tile(14))
      .overlay { look.tile(14).strokeBorder(look.accent.opacity(focused ? 0.54 : 0.14)) }

      searchActions

      if let message = openError ?? model.error {
        Label(message, systemImage: "exclamationmark.triangle")
          .font(.callout)
          .foregroundStyle(.red)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityLabel("Search error: " + message)
      }

      Group {
        if let question, let vault = session.vault {
          StudySearchResults(question: question,
            search: StudySearch(vault: vault, notes: session.catalog.notes, worker: model.worker,
              classes: classSearch, notebook: session.semanticSuggestions ? session.semanticNotebook : nil,
              writing: scope != .classes, recordings: scope != .notes),
            ready: (ready || scope == .notes) && !model.isIndexing,
            open: openStudySource, continueInTutor: { handoff(.tutor(question)) })
            .id(question)
            .transition(reduced ? .identity : .opacity)
        } else { results }
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

      Divider()
      HStack(spacing: 12) {
        if question != nil {
          Button("Back to results", systemImage: "chevron.left") { question = nil; focused = true }
            .buttonStyle(.borderless)
        } else if model.isIndexing {
          ProgressView().controlSize(.small)
          Text("Updating index…").font(.caption).foregroundStyle(.secondary)
        } else {
          Text(hasQuery ? (total == 1 ? "1 result" : "\(total) results") :
                 (model.indexedCount == 1 ? "1 note indexed" : "\(model.indexedCount) notes indexed"))
            .font(.caption).foregroundStyle(.secondary)
        }
        Spacer()
        Button("Refresh") { refresh(rebuild: false) }
          .help("Check this vault for new, changed, renamed and deleted notes")
        Button("Rebuild Index") { refresh(rebuild: true) }
          .help("Recreate the local search index without changing any notes")
      }
      .disabled(model.isIndexing || isOpening)

      if model.skippedCount > 0 {
        Label(
          "\(model.skippedCount) notes could not be indexed. Check their files, then refresh.",
          systemImage: "exclamationmark.circle"
        )
        .font(.caption).foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(18)
    .frame(minWidth: 460, idealWidth: 634, maxWidth: 810, minHeight: 390, idealHeight: 546, maxHeight: 700)
    .animation(reduced ? nil : .snappy(duration: 0.20), value: question != nil)
    .background { WorkspaceBackdrop() }
    .task(id: inventory) {
      loadedInventory = nil
      matches = []
      guard let vault = session.vault, let target = inventory else { return }
      do {
        try await classSearch.discover(session.catalog.notes, vault: vault)
        guard !Task.isCancelled, target == inventory else { return }
        loadedInventory = target
      } catch is CancellationError { } catch {
        if !Task.isCancelled { openError = error.localizedDescription }
      }
    }
    .task(id: Request(term: model.query, inventory: ready ? inventory : nil)) {
      matches = []
      searchingClasses = false
      guard let vault = session.vault, ready, scope != .notes, hasQuery else { return }
      let term = model.query
      searchingClasses = true
      do {
        try await Task.sleep(for: .milliseconds(155))
        let found = try await classSearch.find(term, in: vault)
        guard !Task.isCancelled, model.query == term else { return }
        matches = found
        searchingClasses = false
      } catch is CancellationError { } catch {
        guard !Task.isCancelled else { return }
        searchingClasses = false
        openError = error.localizedDescription
      }
    }
    .onChange(of: scope) { _, _ in selected = 0; focused = true; question = nil }
    .onReceive(NotificationCenter.default.publisher(for: .lectureFilesDidSave).receive(on: RunLoop.main)) { _ in
      revision &+= 1
    }
    .onAppear { focused = true }
    .onDisappear { openingTask?.cancel() }
    .onChange(of: model.query) { _, _ in
      question = nil
      selected = 0
      openError = nil
    }
    .onChange(of: model.hits.map(\.relativePath)) { _, _ in
      selected = 0
    }
    .onExitCommand {
      if question != nil { question = nil; focused = true } else { dismiss() }
    }
  }

  private var searchActions: some View {
    HStack(spacing: 9) {
      Button(question == nil ? "Ask my notes" : "Show results", systemImage: question == nil ? look.icon("sparkles") : "doc.text.magnifyingglass") {
        if question == nil { ask() } else { question = nil; focused = true }
      }.buttonStyle(StudioActionStyle(prominent: question != nil, small: true))
        .keyboardShortcut(.return, modifiers: .command)
        .disabled(!hasQuery).help("Read relevant notes and classes on this Mac (⌘Return)")
      Button("Tutor", systemImage: "graduationcap") { handoff(.tutor(term)) }
        .buttonStyle(StudioActionStyle(small: true)).help("Ask Study Tutor on this Mac")
      Spacer(minLength: 0)
      Button("Google", systemImage: "globe") { handoff(.web(.google, term)) }
        .buttonStyle(StudioActionStyle(small: true))
        .help("Open Google inside Aether. Only the search term goes to Google.")
      Menu {
        ForEach(ResearchEngine.allCases) { engine in
          Button(engine.rawValue, systemImage: engine.symbol) { handoff(.web(engine, term)) }
        }
      } label: { Image(systemName: "chevron.down.circle") }
        .fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden)
        .accessibilityLabel("More web search engines").help("Search Google Scholar, DuckDuckGo or Wikipedia")
    }.disabled(isOpening)
  }

  private func ask() {
    guard hasQuery, !isOpening else { return }
    openError = nil
    question = term
  }

  private func handoff(_ command: WorkspaceCommand) {
    guard !isOpening else { return }
    session.searchHandoff = command
    dismiss()
  }

  private func openStudySource(_ source: StudySource) {
    guard !isOpening, let vault = session.vault else { return }
    do {
      try source.validate(in: vault)
      if let lesson = source.lesson { openClass(lesson); return }
      guard session.save() else { openError = session.error; return }
      session.openLinkedPage(source.page)
      guard session.note == source.page, CatalogFileStamp(source.page) == source.stamp,
            session.text.utf16.count >= source.offset else { throw NoteFileError.changed }
      session.searchReveal = .init(note: source.page, offset: source.offset)
      dismiss()
    } catch {
      question = nil
      openError = "The source changed. Refresh and try again."
      model.refresh()
    }
  }

  @ViewBuilder
  private var results: some View {
    if !hasQuery {
      emptyState(
        title: scope == .classes ? "Find a moment in class" : "Find the explanation you remember",
        detail: "Enter a word or phrase. Open a paragraph, a marked moment or a line from a class transcript or script.",
        symbol: "text.magnifyingglass")
    } else if total == 0 {
      if model.isIndexing || model.isSearching || searchingClasses || (!ready && scope != .notes) {
        emptyState(
          title: model.isIndexing ? "Updating the search index…" : "Searching notes…",
          detail: "Results will appear here when ready.", symbol: "magnifyingglass")
      } else if model.error == nil {
        emptyState(
          title: "No matches",
          detail: "Try fewer words or refresh to include recent changes.",
          symbol: "doc.text.magnifyingglass")
      }
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 4) {
            if scope != .classes {
              ForEach(Array(model.hits.enumerated()), id: \.offset) { offset, hit in
                resultRow(hit, at: offset).id(offset)
              }
            }
            if showClasses {
              ForEach(Array(matches.enumerated()), id: \.offset) { offset, hit in
                classRow(hit, at: pageCount + offset).id(pageCount + offset)
              }
            }
          }
          .padding(.vertical, 2)
        }
        .onChange(of: selected) { _, value in
          proxy.scrollTo(value)
        }
        .onChange(of: model.hits.map(\.relativePath)) { _, _ in
          proxy.scrollTo(0, anchor: .top)
        }
      }
    }
  }

  private func emptyState(title: String, detail: String, symbol: String) -> some View {
    VStack(alignment: .center, spacing: 10) {
      Image(systemName: symbol).font(.largeTitle).foregroundStyle(.secondary)
      Text(title).font(.headline)
      Text(detail)
        .font(.callout).foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 390)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .padding()
  }

  private func resultRow(_ hit: VaultSearchHit, at offset: Int) -> some View {
    Button {
      selected = offset
      open(hit)
    } label: {
      HStack(alignment: .top, spacing: 11) {
        Image(systemName: "doc.text")
          .foregroundStyle(Color.accentColor).padding(.top, 2)
        VStack(alignment: .leading, spacing: 4) {
          Text(hit.title).font(.body.weight(.semibold)).lineLimit(1)
          Text(hit.folder.isEmpty ? "Vault root" : hit.folder)
            .font(.caption).foregroundStyle(.secondary)
            .lineLimit(1).truncationMode(.middle)
          Text(highlightedExcerpt(hit))
            .font(.callout).foregroundStyle(.secondary)
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        Spacer(minLength: 0)
        if offset == selected {
          Image(systemName: "return").font(.caption).foregroundStyle(.secondary)
        }
      }
      .padding(10)
      .background(
        offset == selected ? Color.accentColor.opacity(0.13) : .clear,
        in: RoundedRectangle(cornerRadius: 7)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(isOpening)
    .help("Open matching paragraph in " + hit.relativePath)
    .accessibilityLabel(
      hit.title + ", " + (hit.folder.isEmpty ? "Vault root" : hit.folder) + ". " + hit.excerpt)
    .accessibilityHint("Open this note at the matching paragraph")
    .accessibilityAddTraits(offset == selected ? .isSelected : [])
  }

  /// The bridge provides UTF-16 ranges in the excerpt, not in the Markdown source.
  private func highlightedExcerpt(_ hit: VaultSearchHit) -> AttributedString {
    var text = AttributedString(hit.excerpt)
    let count = UInt64(hit.excerpt.utf16.count)
    for match in hit.highlights {
      guard match.start <= count, match.length <= count - match.start,
        let range = Range(
          NSRange(location: Int(match.start), length: Int(match.length)), in: hit.excerpt),
        let start = AttributedString.Index(range.lowerBound, within: text),
        let end = AttributedString.Index(range.upperBound, within: text)
      else { continue }
      text[start..<end].backgroundColor = Color.yellow.opacity(0.3)
      text[start..<end].foregroundColor = .primary
      text[start..<end].font = .callout.weight(.semibold)
    }
    return text
  }

  private func classRow(_ hit: ClassMatch, at offset: Int) -> some View {
    Button { openClass(hit) } label: {
      HStack(alignment: .top, spacing: 11) {
        Image(systemName: hit.seconds != nil ? "waveform" : "doc.plaintext").foregroundStyle(.tint)
        VStack(alignment: .leading, spacing: 4) {
          Text(hit.title).font(.body.weight(.semibold)).lineLimit(1)
          HStack {
            Text(hit.label)
            Text(hit.date, style: .date)
          }.font(.caption).foregroundStyle(.secondary)
          Text(verbatim: hit.excerpt).font(.callout).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
        }
        if offset == selected { Image(systemName: "return").font(.caption).foregroundStyle(.secondary) }
      }.padding(10)
        .background(offset == selected ? session.vaultStyle.effectiveAccent.opacity(0.14) : .clear,
                    in: RoundedRectangle(cornerRadius: 9))
        .contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(isOpening)
      .accessibilityLabel(hit.title + ", " + hit.label + ", " + hit.excerpt)
      .accessibilityAddTraits(offset == selected ? .isSelected : [])
  }

  private func openClass(_ hit: ClassMatch) {
    guard !isOpening, let vault = session.vault else { return }
    do { try hit.validate(in: vault) }
    catch {
      openError = "This class changed. Check the updated matches."
      revision &+= 1
      return
    }
    guard session.save() else { openError = session.error; return }
    session.openLinkedPage(hit.page)
    guard session.note == hit.page else { openError = session.error; return }
    session.classReveal = hit
    dismiss()
  }

  private func moveSelection(_ delta: Int) {
    guard total > 0 else { return }
    selected = min(max(0, selected + delta), total - 1)
  }

  private func openSelected() {
    if selected < pageCount { open(model.hits[selected]) }
    else if showClasses, matches.indices.contains(selected - pageCount) {
      openClass(matches[selected - pageCount])
    }
  }

  private func open(_ hit: VaultSearchHit) {
    guard !isOpening else { return }
    isOpening = true
    openError = nil
    let query = model.query
    openingTask = Task {
      let opened = await session.openSearchHit(hit, query: query)
      guard !Task.isCancelled else { return }
      isOpening = false
      if opened {
        dismiss()
      } else {
        openError = session.error ?? "This result changed. Refresh and try again."
        focused = true
      }
    }
  }

  private func refresh(rebuild: Bool) {
    openError = nil
    revision &+= 1
    session.reload(refreshSearch: false)
    model.refresh(rebuild: rebuild)
    focused = true
  }
}
