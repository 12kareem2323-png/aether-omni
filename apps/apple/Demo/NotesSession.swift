import AppKit
import Combine
import Observation
import SwiftUI

/// Text changes belong to the open page. Publishing them to every observer
/// of NotesSession forced the window, sidebar and note list to refresh for
/// each letter. Observing one revision also covers byte-different strings
/// that compare equal under Unicode normalisation.
@MainActor @Observable private final class OpenDocument {
  private(set) var revision: UInt64 = 0
  var dirty = false
  var editingLineOffset: Int?
  var hasActiveParagraph = false
  var activeEmphasis: Set<InlineStyle> = []
  @ObservationIgnored private var content = ""
  @ObservationIgnored private var cached: PageSnapshot?
  var text: String {
    get { _ = revision; return content }
    set {
      content = newValue
      cached = nil
      revision &+= 1
    }
  }
  var snapshot: PageSnapshot {
    _ = revision
    if let cached { return cached }
    let fresh = PageSnapshot(content)
    cached = fresh
    return fresh
  }
  func replacing(at offset: Int, original: String, with line: String) -> PageSnapshot? {
    cached?.replacing(at: offset, original: original, with: line)
  }
  func cache(_ snapshot: PageSnapshot?) { cached = snapshot }
}

@MainActor
final class NotesSession: ObservableObject {
  private let modelResources: URL?
  private let pendingLinks: PendingNoteLinks
  init(modelResources: URL? = Bundle.main.resourceURL?.appendingPathComponent("LocalAssistant"),
       pendingLinks: PendingNoteLinks = PendingNoteLinks()) {
    self.modelResources = modelResources
    self.pendingLinks = pendingLinks
  }

  @Published private(set) var vault: URL?
  @Published private(set) var folder: URL?
  @Published private(set) var catalog = VaultCatalog() {
    didSet {
      catalogRevision &+= 1
      filteredNotes = nil
      cachedPins = nil
    }
  }
  private(set) var libraryIndex = LibraryIndex()
  private(set) var topicIndex = WritingTopicIndex()
  let writingWorker = WritingContextWorker()
  @Published private(set) var isIndexing = false
  func indexedNote(_ url: URL) -> NoteFile? {
    libraryIndex.position(of: url).map { catalog.notes[$0] }
  }

  // New, deleted or rescanned pages can change both ranking and link resolution.
  // An edit to a single paragraph keeps the path-based indexes intact.
  private func invalidatePaths() {
    clearRanker()
    generatedLinkIndex = nil
  }

  @Published private(set) var navigation = WorkspaceNavigation()
  @Published private var recentPaths: [String] = []
  @Published private(set) var homeNote: URL?
  @Published var showingQuickAdd = false
  @Published var showingWalkthrough = false
  @Published var showingBeam = false
  enum FilePanel { case openVault, importFiles }
  @Published var filePanel: FilePanel?
  @Published var isImporting = false

  func setHome(_ url: URL?) {
    guard let vault else { return }
    do {
      try HomeNote.save(url, in: vault)
      homeNote = url
    } catch { self.error = error.localizedDescription }
  }

  func forgetRecent(_ url: URL) {
    guard let vault, let recentsKey else { return }
    recentPaths.removeAll { vault.appendingPathComponent($0) == url }
    UserDefaults.standard.set(recentPaths, forKey: recentsKey)
  }
  private var recentsKey: String? { vault.map { "AetherNotes.recents." + $0.path } }
  var recentNotes: [NoteFile] {
    guard let vault else { return [] }
    return recentPaths.compactMap { indexedNote(vault.appendingPathComponent($0)) }
  }

  private func remember(_ url: URL) {
    guard let vault, let recentsKey else { return }
    let path = url.pathComponents.dropFirst(vault.pathComponents.count).joined(separator: "/")
    guard path != recentPaths.first else { return }
    recentPaths = [path] + recentPaths.filter { $0 != path }.prefix(7)
    UserDefaults.standard.set(recentPaths, forKey: recentsKey)
  }

  func historyDestination(_ direction: Int) -> Int? {
    navigation.next(direction) { place in
      switch place {
      case .library(let folder): return folder.map { libraryIndex.rootPosition[$0] != nil } ?? true
      case .page(let url, _): return indexedNote(url) != nil
      }
    }
  }

  func travel(_ direction: Int) {
    guard let destination = historyDestination(direction), save() else { return }
    switch navigation.places[destination] {
    case .library(let scope):
      folder = scope
      clearSelection()
    case .page(let url, let scope):
      guard selectNote(url, edit: false) else { return }
      isEditing = false
      folder = scope.flatMap { libraryIndex.rootPosition[$0] != nil ? $0 : nil }
    }
    search = ""
    navigation.select(destination)
  }

  var taskCounts: ChecklistProgress { libraryIndex.tasks }
  var folderCounts: [String: Int] { libraryIndex.counts }
  private(set) var catalogRevision: UInt64 = 0
  enum Picker { case switcher, link, phrase }
  let insertDrag = InsertDrag()
  let pageCommands = PassthroughSubject<StudioCommand, Never>()
  // Focus changes belong to the paragraph and its Format inspector. Moving
  // the caret must not invalidate every sidebar, tab and open sheet.
  var editingLineOffset: Int? {
    get { document.editingLineOffset }
    set { document.editingLineOffset = newValue }
  }
  var hasActiveParagraph: Bool {
    get { document.hasActiveParagraph }
    set {
      document.hasActiveParagraph = newValue
      if !newValue { releaseLinkPause() }
    }
  }
  var activeEmphasis: Set<InlineStyle> {
    get { document.activeEmphasis }
    set { document.activeEmphasis = newValue }
  }
  @Published var inspectorOpen = UserDefaults.standard.bool(forKey: "AetherNotes.showInspector") {
    didSet { UserDefaults.standard.set(inspectorOpen, forKey: "AetherNotes.showInspector") }
  }
  var firstTypingNote: URL?
  var firstClassNote: URL?
  @Published var showingBin = false
  var storageCandidate: URL?
  @Published var showingStorage = false
  @Published var showingDirectory = false
  @Published var showingChatStudy = false
  @Published var emblems = EmblemLibrary()
  @Published var covers = PageCovers()
  @Published var coverTarget: EmblemTarget?
  @Published var emblemTarget: EmblemTarget?
  @Published var linkedFolderPaths = Set(LinkedNotebook.all().map(\.path))
  private var linkRefresh: Task<Void, Never>?
  @Published var externalRevision: URL?
  var isLinked: Bool { vault.map { linkedFolderPaths.contains($0.path) } == true }
  @Published var webExport: StudyPage?

  func previewWebPage() {
    guard let note, let vault, save() else { return }
    webExport = StudyPage(source: text, note: note, vault: vault, theme: vaultStyle.look.preset ?? .halo)
  }
  @Published var showingTasks = false
  @Published var undoDeletion: VaultBin.Receipt?
  @Published private(set) var openPages: [URL] = []
  @Published private(set) var closedPages: [URL] = []
  weak var activeViewport: NoteViewport?
  var tabStops: [URL: NoteTabStop] = [:]
  var resumeTab: URL?
  let pickPage = PassthroughSubject<Picker, Never>()
  @Published var showingSwitcher = false
  @Published var showingVaultSearch = false
  let vaultSearch = VaultSearchModel()
  struct SearchReveal: Equatable {
    let id = UUID()
    let note: URL
    let offset: Int
  }
  @Published var searchReveal: SearchReveal?
  @Published var classReveal: ClassMatch?

  private(set) var openingQuestion: String?
  func showVaultSearch(_ phrase: String = "", ask: Bool = false) {
    guard vault != nil, save() else { return }
    showingSwitcher = false
    searchHandoff = nil
    let trimmed = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
    openingQuestion = ask && !trimmed.isEmpty ? trimmed : nil
    vaultSearch.query = phrase
    vaultSearch.refresh()
    showingVaultSearch = true
  }

  /// Recheck the live file before placing a highlight. A background search
  /// never owns the editor, and cannot replace an unsaved or newer draft.
  func openSearchHit(_ hit: VaultSearchHit, query: String) async -> Bool {
    guard !Task.isCancelled, let vault, save() else { return false }
    let revision = textRevision
    let previous = note
    do {
      let resolved = try await vaultSearch.worker.resolve(vault, path: hit.relativePath, query: query)
      guard !Task.isCancelled, self.vault == vault, textRevision == revision, note == previous, !isDirty else { return false }
      guard let opening = resolved else {
        error = "The paragraph changed or was removed. Search has been refreshed."
        vaultSearch.refresh()
        return false
      }
      let url = vault.appendingPathComponent(opening.hit.relativePath)
      // selectNote handles history and previous tabs. An already open note
      // can be stale even after an external edit of the same number of bytes.
      if note == url, opening.bytes != base {
        forgetArrangementUndo()
        text = opening.text
        savedText = opening.text
        base = opening.bytes
        arrangementRevision &+= 1
      }
      openLinkedPage(url)
      guard note == url, base == opening.bytes else { throw NoteFileError.changed }
      if CatalogFileStamp(url) != indexedNote(url)?.catalogStamp { reload(refreshSearch: false) }
      anchor = nil
      error = nil
      searchReveal = SearchReveal(note: url, offset: Int(opening.hit.paragraphUtf16Offset))
      return true
    } catch {
      guard !Task.isCancelled, self.vault == vault else { return false }
      self.error = "Couldn’t open this match. " + error.localizedDescription
      vaultSearch.refresh()
      return false
    }
  }
  private(set) var finderTab = FinderTab.pages
  func showFinder(_ tab: FinderTab) {
    finderTab = tab
    showingSwitcher = true
  }
  @Published var previewNote: NoteFile?
  @Published var vaultTool: VaultTool?
  @Published private(set) var vaultStyle = VaultStyle()

  func setVaultStyle(_ style: VaultStyle) {
    guard let vault else { return }
    style.save(for: vault)
    vaultStyle = style
  }

  func relativePath(_ page: NoteFile) -> String {
    page.url.pathComponents.dropFirst(vault?.pathComponents.count ?? 0).joined(separator: "/")
  }

  // Keep title and path strings in Rust between keystrokes. Several
  // overlapping searches can share construction of this immutable index.
  private var pageRanker: Task<PageRanker?, Never>?
  private func clearRanker() {
    pageRanker?.cancel()
    pageRanker = nil
  }

  func matchPages(_ query: String, limit: UInt32) async -> [NoteFile] {
    guard let vault, limit > 0 else { return [] }
    let notes = catalog.notes
    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return Array(notes.prefix(Int(limit)))
    }
    let revision = catalogRevision
    if pageRanker == nil {
      pageRanker = Task.detached(priority: .userInitiated) {
        let depth = vault.pathComponents.count
        var candidates: [PageCandidate] = []
        candidates.reserveCapacity(notes.count)
        for page in notes {
          guard !Task.isCancelled else { return nil }
          candidates.append(PageCandidate(
            title: page.title,
            relativePath: page.url.pathComponents.dropFirst(depth).joined(separator: "/")))
        }
        return Task.isCancelled ? nil : PageRanker(pages: candidates)
      }
    }
    guard let ranker = await pageRanker?.value, !Task.isCancelled,
          revision == catalogRevision, self.vault == vault else { return [] }
    let worker = Task.detached(priority: .userInitiated) { () -> [UInt32] in
      guard !Task.isCancelled else { return [] }
      return ranker.matches(query: query, limit: limit)
    }
    return await withTaskCancellationHandler {
      let results = await worker.value
      guard !Task.isCancelled, self.vault == vault, catalogRevision == revision else { return [] }
      return results.map { notes[Int($0)] }
    } onCancel: { worker.cancel() }
  }
  @Published private(set) var note: URL? {
    didSet { if oldValue != note { releaseLinkPause() } }
  }
  @Published private(set) var pins: Set<String> = [] {
    didSet { cachedPins = nil }
  }
  private let document = OpenDocument()
  var textRevision: UInt64 { document.revision }
  var pageSnapshot: PageSnapshot { document.snapshot }
  private(set) var text: String {
    get { document.text }
    set {
      document.text = newValue
      if recapRequest != nil { recapRequest = nil }
    }
  }
  private(set) var isDirty: Bool {
    get { document.dirty }
    set { document.dirty = newValue }
  }
  @Published var isEditing = false {
    didSet { if !isEditing { releaseLinkPause() } }
  }
  @Published private(set) var writingFocus = false

  func toggleWritingFocus() {
    guard note != nil else { return }
    writingFocus.toggle()
  }

  @Published var search = ""
  @Published var error: String?
  @Published var anchor: String?

  @Published private(set) var arrangementRevision: UInt64 = 0
  let pageEdits = PageEdits()
  private func forgetArrangementUndo() { pageEdits.reset() }

  @discardableResult
  func applyArrangement(note: URL, expected: String, replacement: String, undo: UndoManager?,
                        actionName: String = "Arrange Blocks", edit: PageEdits.Edit? = nil) -> Bool {
    guard self.note == note, text.utf8.elementsEqual(expected.utf8) else { return false }
    changeStructure(replacement, undo: undo, action: actionName, caret: false, edit: edit)
    arrangementRevision &+= 1
    return true
  }

  /// Structural edits change which native view owns the caret. Use the same
  /// history as typing so that undoing a new paragraph doesn't discard its text.
  func changeStructure(_ updated: String, undo: UndoManager?, action: String, caret: Bool = true, edit: PageEdits.Edit? = nil) {
    guard let note, !text.utf8.elementsEqual(updated.utf8) else { return }
    pageEdits.connect(undo)
    // Editing across CR + LF, a combining mark or an emoji sequence can
    // change a grapheme boundary. In that case expand the undo delta safely.
    let local = edit.flatMap { candidate -> PageEdits.Edit? in
      guard Range(candidate.removed, in: text) != nil,
            Range(candidate.inserted, in: updated) != nil else { return nil }
      return candidate
    }
    pageEdits.record(local ?? .init(before: text, after: updated), page: note, session: self, action: action, caret: caret)
    updateText(updated)
  }

  /// A final newline terminates a line. A second one keeps new writing out
  /// of a preceding paragraph, checklist or quote when rendered as Markdown.
  func continueParagraph(in page: URL, undo: UndoManager?) -> MarkdownBlock? {
    guard page == note, !isEditing else { return nil }
    let rows = pageSnapshot.rows
    guard let last = rows.last else { return nil }
    let prior = rows.dropLast().last
    let ending = prior?.separator ?? text.first(where: \.isNewline).map(String.init) ?? "\n"
    let padding: String
    if last.source.isEmpty {
      if let prior {
        // The empty row inside a fenced example belongs to the example.
        guard !last.isCode, !prior.source.trimmingCharacters(in: .whitespaces).isEmpty else { return last }
      } else {
        // Only a front matter delimiter at EOF needs terminating here.
        guard text != "\u{feff}", text.last?.isNewline == false else { return last }
      }
      padding = ending
    } else {
      padding = last.source.trimmingCharacters(in: .whitespaces).isEmpty ? ending : ending + ending
    }
    let delta = PageEdits.Edit(before: "", after: padding, offset: text.utf16.count)
    changeStructure(text + padding, undo: undo, action: "Continue Writing", edit: delta)
    return pageSnapshot.rows.last
  }

  /// Use the original row as a precondition. An edit arriving late from a
  /// reused text view must never overwrite a newer paragraph or a new note.
  @discardableResult
  func changeParagraph(in page: URL, at offset: Int, original: String, with line: String,
                       undo: UndoManager?, action: String, caret: Bool = true) -> Bool {
    guard page == note, offset >= 0, offset <= text.utf16.count,
          let range = Range(NSRange(location: offset, length: original.utf16.count), in: text),
          text[range].utf8.elementsEqual(original.utf8),
          (range.lowerBound == text.startIndex || text[text.index(before: range.lowerBound)].isNewline ||
            (offset == 1 && text.first == "\u{feff}")),
          range.upperBound == text.endIndex || text[range.upperBound].isNewline else { return false }
    guard !original.utf8.elementsEqual(line.utf8) else { return true }
    var replacement = text
    replacement.replaceSubrange(range, with: line)
    let delta = PageEdits.Edit(before: original, after: line, offset: offset)
    let prepared = document.replacing(at: offset, original: original, with: line)
    let needsCheck = checkRemovedLinks
    changeStructure(replacement, undo: undo, action: action, caret: caret, edit: delta)
    document.cache(prepared)
    // A single plain paragraph edit cannot change a generated card on a
    // different line. A fence or front matter edit never takes this path.
    // Preserve a pending check if an earlier edit in this save removed one.
    if prepared != nil, original.first != ">" { checkRemovedLinks = needsCheck }
    return true
  }

  func undoStructure(redo: Bool) -> Bool { pageEdits.replay(redo: redo) }

  func replayPageEdit(_ updated: String) {
    updateText(updated)
    arrangementRevision &+= 1
  }

  private(set) var semanticNotebook: SemanticNotebook?
  @Published var semanticSuggestions = UserDefaults.standard.object(forKey: "AetherNotes.semanticSuggestions") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(semanticSuggestions, forKey: "AetherNotes.semanticSuggestions")
      cancelLinkJobs()
      if !semanticSuggestions { pendingLinks.clear() }
      semanticNotebook = semanticSuggestions ? vault.map { SemanticNotebook(vault: $0, resources: modelResources) } : nil
    }
  }
  // Wiki links depend on filenames. A save at the same URL does not
  // invalidate the topology, even when its visible title changes.
  private var generatedLinkIndex: WikiLinkIndex?
  var wikiIndex: WikiLinkIndex? { vault.map { links(in: $0) } }

  private func links(in vault: URL) -> WikiLinkIndex {
    if let generatedLinkIndex { return generatedLinkIndex }
    let fresh = WikiLinkIndex(vault: vault, notes: catalog.notes)
    generatedLinkIndex = fresh
    return fresh
  }
  var inspectMapLink: URL?
  func pageForReference(_ block: MarkdownBlock, from page: URL) -> NoteFile? {
    guard let vault, let markup = block.generatedReference else { return nil }
    guard let url = links(in: vault).resolveGenerated(markup, from: page), url != page else { return nil }
    return indexedNote(url)
  }

  /// Remove the generated row, plus its spacer only when the neighbouring
  /// paragraph will keep a line break. Keep stale or edited quotes untouched.
  func removeGeneratedLink(_ block: MarkdownBlock, from page: URL, to target: URL, undo: UndoManager?) {
    guard note == page, pageForReference(block, from: page)?.url == target,
          let range = Range(block.range, in: text), text[range].utf8.elementsEqual(block.source.utf8) else { return }
    var lower = range.lowerBound
    var upper = range.upperBound
    if upper < text.endIndex, text[upper].isNewline { upper = text.index(after: upper) }
    let preceding = text[..<lower]
    if preceding.suffix(2).count == 2 && preceding.suffix(2).allSatisfy(\.isNewline) &&
        (upper == text.endIndex || text[upper].isNewline) {
      lower = text.index(before: lower)
    }
    var updated = text
    updated.removeSubrange(lower..<upper)
    changeStructure(updated, undo: undo, action: "Remove Suggested Link", caret: false)
    if save() { linkStatus = "Link removed" }
  }

  var afterMap: TutorRequest?
  @Published var recapRequest: UUID?
  @Published var tutorRequest: TutorRequest?
  func openTutor() {
    if note != nil, !isEditing, let view = NSApp.keyWindow?.firstResponder as? BlockTextView,
       view.documentEdits === pageEdits, !view.hasMarkedText(),
       let passage = TutorRequest.selection(view.selectedRange(), in: view.string) {
      tutorRequest = passage
    } else {
      tutorRequest = TutorRequest()
    }
  }
  @Published var showingMindMap = false
  @Published var showingLecture = false
  @Published var automaticLinks = UserDefaults.standard.object(forKey: "AetherNotes.automaticLinks") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(automaticLinks, forKey: "AetherNotes.automaticLinks")
      if !automaticLinks { cancelLinkJobs(); pendingLinks.clear() }
    }
  }
  @Published var linkStatus = ""
  @Published var writingIssue: String?
  @Published var researchTab: ResearchTab?
  var searchHandoff: WorkspaceCommand?

  func openResearch(_ destination: ResearchDestination? = nil) {
    guard vault != nil else { return }
    let tab = researchTab ?? ResearchTab()
    if let destination { tab.search(destination) }
    researchTab = tab
  }

  func closeResearch() {
    researchTab?.stop()
    researchTab = nil
  }

  func keepResearch(_ markup: String, from tab: ResearchTab, undo: UndoManager?) {
    guard researchTab === tab, !markup.isEmpty else { return }
    if note == nil {
      let host = tab.current?.host?.prefix(80) ?? "Research"
      createPage(name: "Research", source: "# Research · \(host)\n\n" + markup + "\n")
      if note != nil { closeResearch() }
    } else if isEditing {
      let eol = text.first(where: \.isNewline).map(String.init) ?? "\n"
      changeStructure(text + eol + eol + markup.replacingOccurrences(of: "\n", with: eol) + eol,
                      undo: undo, action: "Clip source", caret: false)
    } else {
      pageCommands.send(.markup(markup))
    }
  }
  private var linkJobs: [URL: Task<Void, Never>] = [:]
  private var linkRevisions: [URL: UUID] = [:]
  /// Only the front page can own an insertion point. Matching may run while
  /// typing, but its results must not change the layout or the undo stack.
  @Published private(set) var waitingConnectionTitles: [String] = []
  private var linkPause: (page: URL, revision: UUID, end: AsyncStream<Void>.Continuation)?

  private func releaseLinkPause() {
    guard let pause = linkPause else { return }
    linkPause = nil
    if !waitingConnectionTitles.isEmpty { waitingConnectionTitles = [] }
    pause.end.finish()
  }

  private func cancelComparison(for page: URL) {
    linkJobs.removeValue(forKey: page)?.cancel()
    linkRevisions.removeValue(forKey: page)
    if linkPause?.page == page { releaseLinkPause() }
  }

  /// Suspend until the paragraph ends or the page changes. Cancellation and
  /// the revision check prevent an old comparison from waking a newer one.
  private func waitForWriting(page: URL, revision: UUID, titles: [String]) async throws {
    try Task.checkCancellation()
    guard note == page, linkRevisions[page] == revision else { throw CancellationError() }
    let (signal, end) = AsyncStream<Void>.makeStream()
    linkPause = (page, revision, end)
    waitingConnectionTitles = titles
    defer { if linkPause?.revision == revision { releaseLinkPause() } }
    var events = signal.makeAsyncIterator()
    _ = await events.next()
    try Task.checkCancellation()
  }

  private var waitingForLinks: [URL: PendingNoteLinks.Receipt] = [:]
  private var readingForLinks: Task<Void, Never>?

  private func excludedLinkKey(_ note: URL) -> String { "AetherNotes.dismissedLinks." + note.path }

  private func cancelLinkJobs() {
    readingForLinks?.cancel()
    readingForLinks = nil
    waitingForLinks.removeAll()
    linkJobs.values.forEach { $0.cancel() }
    linkJobs.removeAll()
    linkRevisions.removeAll()
    releaseLinkPause()
    linkStatus = ""
  }

  /// Resume only work started by this installation. Opening a folder of
  /// existing Markdown files never schedules edits to its other pages.
  private func recoverLinks(in vault: URL, generation: UUID) {
    guard automaticLinks else { return }
    let receipts = pendingLinks.pending(in: vault)
    guard !receipts.isEmpty else { return }
    let notes = catalog.notes
    Task { [weak self] in
      let candidates = await Task.detached(priority: .utility) {
        PendingNoteLinks.candidates(for: receipts, in: notes)
      }.value
      guard let self, self.vault == vault, self.generation == generation, self.automaticLinks else { return }
      for pending in candidates where linkJobs[pending.page] == nil {
        waitingForLinks[pending.page] = pending.receipt
      }
      drainPendingLinks()
    }
  }

  /// Limit retained Markdown snapshots. A busy notebook queues the next
  /// comparison instead of dropping another class's work at random.
  private func drainPendingLinks() {
    guard let vault, automaticLinks, !waitingForLinks.isEmpty, readingForLinks == nil, linkJobs.count < 3 else { return }
    readingForLinks = Task { [weak self] in
      guard let self else { return }
      defer { if !Task.isCancelled { readingForLinks = nil } }
      while !Task.isCancelled, self.vault == vault, automaticLinks, linkJobs.count < 3,
            let next = waitingForLinks.min(by: { $0.value.time < $1.value.time }) {
        let (url, ticket) = next
        waitingForLinks[url] = nil
        guard linkJobs[url] == nil, let page = indexedNote(url),
              pendingLinks.pending(in: vault).contains(ticket) else { continue }
        let pair = await Task.detached(priority: .utility) {
          PendingNoteLinks.read(page, receipt: ticket, vault: vault)
        }.value
        guard !Task.isCancelled, self.vault == vault, automaticLinks else { return }
        guard linkJobs[url] == nil, pendingLinks.pending(in: vault).contains(ticket) else { continue }
        guard let (source, bytes) = pair, page.catalogStamp == indexedNote(url)?.catalogStamp,
              note != url || (!isDirty && base == bytes) else {
          pendingLinks.finish(ticket)
          continue
        }
        scheduleLinks(note: url, vault: vault, source: source, baseline: bytes,
                      afterClass: ticket.afterClass, resuming: ticket)
      }
    }
  }

  func dismissedLinks(for note: URL) -> Set<URL> {
    Set((UserDefaults.standard.stringArray(forKey: excludedLinkKey(note)) ?? []).map { URL(fileURLWithPath: $0) })
  }

  func dismissConnection(_ url: URL, for note: URL) {
    waitingForLinks[note] = nil
    pendingLinks.remove(note)
    cancelComparison(for: note)
    let muted = dismissedLinks(for: note).union([url])
    UserDefaults.standard.set(muted.map(\.path).sorted(), forKey: excludedLinkKey(note))
    linkStatus = "Suggestion hidden"
    catalogRevision &+= 1
  }

  func resetConnections(for note: URL) {
    UserDefaults.standard.removeObject(forKey: excludedLinkKey(note))
    linkStatus = ""
    catalogRevision &+= 1
  }

  /// Every view and the save pipeline use the same vault-scoped model and passage selection.
  func ideas(for page: NoteFile, draft: String? = nil) async throws -> [IdeaMatch] {
    guard semanticSuggestions, let semanticNotebook else { return [] }
    let notes = catalog.notes, excluded = dismissedLinks(for: page.url)
    let query: [String]
    if let draft {
      query = await Task.detached(priority: .utility) {
        MarkdownBlock.ideaBlocks(in: MarkdownBlock.parse(draft)).compactMap(\.ideaText)
      }.value
    } else { query = page.ideaPassages }
    try Task.checkCancellation()
    let result = try await semanticNotebook.matches(passages: query, current: page.url, pages: notes, excluding: excluded, classes: page.classPassages)
    try Task.checkCancellation()
    guard self.semanticNotebook === semanticNotebook else { throw CancellationError() }
    return result
  }

  /// Called when the recording or a supplied script is ready. The student may
  /// already be in another note. Never redirect this work to the front window.
  func classFinished(note page: URL, sessionID: UUID) async {
    guard let vault, let prior = indexedNote(page), let stamp = prior.catalogStamp else { return }
    let pair = await Task.detached(priority: .utility) { () -> ([ClassPassage], String, Data)? in
      guard let (original, bytes) = try? NoteFiles.read(page, in: vault), CatalogFileStamp(page) == stamp else { return nil }
      return (ClassPassage.recent(note: page, startingWith: sessionID), original, bytes)
    }.value
    guard self.vault == vault, let (samples, source, bytes) = pair,
          let i = libraryIndex.position(of: page),
          catalog.notes[i].catalogStamp == stamp, CatalogFileStamp(page) == stamp else { return }
    var record = catalog.notes[i]
    record.classPassages = samples
    replaceRecord(at: i, with: record)
    guard automaticLinks, semanticSuggestions, !samples.isEmpty,
          note != page || (!isDirty && base == bytes) else { return }
    scheduleLinks(note: page, vault: vault, source: source, baseline: bytes, afterClass: true)
  }

  func connectTopics(manual: Bool = false, accepting proposed: URL? = nil) {
    guard (automaticLinks || manual), let note, let vault, !isDirty else { return }
    scheduleLinks(note: note, vault: vault, source: text, baseline: base, manual: manual, proposed: proposed)
  }

  private func scheduleLinks(note: URL, vault: URL, source: String, baseline: Data,
                             manual: Bool = false, proposed: URL? = nil, afterClass: Bool = false,
                             resuming: PendingNoteLinks.Receipt? = nil) {
    guard source.utf8.count < 180_000 else {
      pendingLinks.remove(note)
      if manual { linkStatus = "This page is too long for automatic edits. Use a wiki-link instead." }
      return
    }
    waitingForLinks[note] = nil
    cancelComparison(for: note)
    var receipt = resuming
    if manual {
      pendingLinks.remove(note)
    } else if receipt == nil, var page = indexedNote(note) {
      // The preview may still describe the previous save. Bind the receipt
      // to the current file identity and bytes while its new preview is built.
      page.catalogStamp = CatalogFileStamp(note)
      receipt = pendingLinks.save(page, in: vault, bytes: baseline, afterClass: afterClass)
    }
    if let receipt, linkJobs.count >= 3 {
      waitingForLinks[note] = receipt
      return
    }
    let revision = UUID()
    let records = catalog.notes, topics = topicIndex, notebook = semanticNotebook, knownLinks = generatedLinkIndex
    let classes = indexedNote(note)?.classPassages ?? []
    let topic = indexedNote(note)?.title ?? ""
    let excluded = dismissedLinks(for: note)
    linkRevisions[note] = revision
    if manual { linkStatus = "Comparing passages on this Mac…" }
    linkJobs[note] = Task { [receipt] in
      defer {
        if linkRevisions[note] == revision {
          linkJobs[note] = nil
          linkRevisions[note] = nil
          if !Task.isCancelled, let receipt { pendingLinks.finish(receipt) }
        }
        drainPendingLinks()
      }
      do {
        if !manual && !afterClass { try await Task.sleep(for: .seconds(3)) }
        try Task.checkCancellation()
        let job = Task.detached(priority: .utility) { () throws -> [ContextLinkChoice] in
          let index = knownLinks ?? WikiLinkIndex(vault: vault, notes: records)
          let blocks = MarkdownBlock.parse(source)
          let room = 3 - blocks.lazy.compactMap(\.generatedReference).prefix(3).count
          guard manual || room > 0 else { return [] }
          let passages = MarkdownBlock.ideaBlocks(in: blocks).compactMap(\.ideaText)
          var ideas: [IdeaMatch] = []
          if let notebook {
            do { ideas = try await notebook.matches(passages: passages, current: note, pages: records,
                                                    excluding: excluded, classes: classes) }
            catch is CancellationError { throw CancellationError() }
            catch { if proposed != nil { throw error } }
          }
          try Task.checkCancellation()
          if let proposed {
            return [ContextLinkChoice.byMeaning(source: source, current: note, index: index, ideas: ideas, accepting: proposed)].compactMap { $0 }
          }
          let query = KnowledgeConnections.queryText(title: topic, blocks: blocks)
          let urls = Set(topics.related(query, excluding: note, limit: 24))
          let reviewed = Set(ideas.map(\.page.url))
          let subset = records.filter { page in
            urls.contains(page.url) && !excluded.contains(page.url) && !reviewed.contains(page.url)
              && !page.wikiLinks.contains { index.resolve($0.target, from: page.url) == note }
          }
          let options = ContextLinkChoice.shortlist(source: source, current: note, vault: vault, candidates: subset, index: index)
          let cap = manual || classes.isEmpty ? 1 : room
          var picks: [ContextLinkChoice] = []
          if let exact = options.first, exact.exact { picks.append(exact) }
          if picks.count < cap {
            let known = Set(MarkdownBlock.references(in: blocks).compactMap { index.resolve($0.target, from: note) })
            // One course can touch several distinct pages. Keep only strong,
            // non-duplicate matches and require a real placement for each one.
            for match in ideas where !known.contains(match.page.url) && match.canAutoLink {
              guard !match.page.wikiLinks.contains(where: { index.resolve($0.target, from: match.page.url) == note }),
                    let placement = ContextLinkChoice.placement(for: match, in: blocks) else { continue }
              picks.append(.init(target: match.page, passage: placement, exact: false,
                                 score: Int(match.similarity * 100), idea: match))
              if picks.count >= cap { break }
            }
          }
          if !picks.isEmpty { return picks }
          if manual, let picked = try await ContextLinkChoice.pick(options) { return [picked] }
          return []
        }
        let picks = try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
        try Task.checkCancellation()
        guard let first = picks.min(by: { $0.passage.id < $1.passage.id }) else {
          if manual && self.note == note { linkStatus = "No new strong match. Review suggestions in the mind map." }
          return
        }
        // Explicit requests from the map can still append below a live
        // paragraph. Only a completed page edit unlocks automatic writes.
        let mayAppend = manual && MarkdownBlock.parse(source).last?.isCode == false
        while self.vault == vault && self.note == note && !isDirty && base == baseline &&
          (isEditing || (hasActiveParagraph && (!manual || (!mayAppend && (editingLineOffset ?? Int.max) > first.passage.id)))) {
          if manual { linkStatus = "Finish editing the paragraph to place the link." }
          try await waitForWriting(page: note, revision: revision, titles: picks.map { $0.target.title })
        }
        try Task.checkCancellation()
        guard self.vault == vault, linkRevisions[note] == revision, manual || automaticLinks,
              self.note != note || (!isDirty && text.utf8.elementsEqual(source.utf8) && base == baseline),
              indexedNote(note) != nil else { return }
        let index = links(in: vault)
        let muted = dismissedLinks(for: note)
        let choices = picks.filter { item in
          let url = item.target.url
          guard !muted.contains(url), indexedNote(url) != nil,
                (self.note != url || !isDirty),
                (try? NoteFiles.validate(url, in: vault)) != nil,
                let stamp = CatalogFileStamp(url), stamp == item.target.catalogStamp,
                item.idea == nil || (semanticSuggestions && item.idea?.evidenceIsCurrent(from: note) == true)
          else { return false }
          let ref = WikiCompletion.link(to: item.target, from: note, in: index)
          return index.resolveGenerated(ref, from: note) == url
        }
        guard !choices.isEmpty else {
          if manual && self.note == note { linkStatus = "The other note changed. Refresh the vault to compare again." }
          return
        }
        let offset = self.note == note && hasActiveParagraph ? (editingLineOffset ?? Int.max) : nil
        let output = ContextLinkChoice.joined(choices, source: source, current: note, index: index, protecting: offset)
        guard output != source else { return }
        let bytes = try NoteFiles.save(note, in: vault, text: output, expected: baseline)
        vaultSearch.update(note)
        if self.note == note {
          pageEdits.record(.init(before: source, after: output), page: note, session: self, action: "Link Related Notes", caret: false)
          self.text = output
          savedText = output
          base = bytes
          linkStatus = choices.count == 1 ? "Linked " + choices[0].target.title : "Linked \(choices.count) related notes"
        }
        updateCatalogueEntry(note)
      } catch is CancellationError { }
      catch { if manual && self.note == note { linkStatus = error.localizedDescription } }
    }
  }

  private func replaceRecord(at index: Int, with record: NoteFile) {
    precondition(catalog.notes[index].url == record.url)
    let prior = catalog.notes[index]
    if !prior.title.utf8.elementsEqual(record.title.utf8) { clearRanker() }
    libraryIndex.update(from: prior, to: record)
    catalog.notes[index] = record
  }

  private let descriptions = SavedPageDescriptions()
  private var descriptionJobs: [URL: Task<Void, Never>] = [:]

  private func updateCatalogueEntry(_ note: URL) {
    // The comparison limit is unrelated to how much Markdown fits in a
    // frame. Apply small checklist edits immediately, and compute previews,
    // passages, links and task counts for longer notes on the serial worker.
    // Never drain a queue of superseded previews after a burst of saves.
    // Jobs are per URL so switching pages still publishes the previous note.
    descriptionJobs.removeValue(forKey: note)?.cancel()
    guard let vault, let stamp = CatalogFileStamp(note) else { return }
    if stamp.size <= 4096 {
      applyDescription(NoteFiles.describe(note, modified: .now))
      return
    }
    descriptionJobs[note] = Task(priority: .medium) { [weak self, descriptions] in
      let record = await descriptions.read(note, vault: vault, expected: stamp)
      // A replacement owns this dictionary entry after cancellation.
      guard !Task.isCancelled, let self else { return }
      self.descriptionJobs[note] = nil
      guard let record, self.vault == vault, CatalogFileStamp(note) == stamp else { return }
      self.applyDescription(record)
    }
  }

  private func applyDescription(_ record: NoteFile) {
    guard let index = libraryIndex.position(of: record.url) else { return }
    var updated = record
    updated.classPassages = catalog.notes[index].classPassages
    replaceRecord(at: index, with: updated)
    topicIndex.update(updated)
  }

  private func rememberRemovedLinks(before: String, note: URL, vault: URL) {
    guard checkRemovedLinks,
          before.contains(MarkdownBlock.referenceMarker) || before.contains(MarkdownBlock.semanticMarker) else { return }
    let old = Set(MarkdownBlock.parse(before).compactMap(\.generatedReference))
    let current = Set(pageSnapshot.rows.compactMap(\.generatedReference))
    guard !old.isSubset(of: current) else { return }
    let index = links(in: vault)
    func references(_ markup: Set<String>) -> Set<URL> {
      Set(markup.compactMap { index.resolveGenerated($0, from: note) })
    }
    let removed = references(old).subtracting(references(current))
    guard !removed.isEmpty else { return }
    let key = excludedLinkKey(note)
    UserDefaults.standard.set(dismissedLinks(for: note).union(removed).map(\.path).sorted(), forKey: key)
  }

  private var base = Data()
  private var checkRemovedLinks = false
  private var savedText = "" { didSet { checkRemovedLinks = false } }
  private var delayedSave: Task<Void, Never>?
  private var generation = UUID()
  private var catalogueScan: Task<Void, Never>?

  private var filteredNotes: (folder: URL?, search: String, pages: [NoteFile])?
  var visibleNotes: [NoteFile] {
    if folder == nil && search.isEmpty { return catalog.notes }
    let folder = self.folder, search = self.search
    if let cached = filteredNotes, cached.folder == folder, cached.search == search { return cached.pages }
    let prefix = folder.map { $0.path + "/" }
    let pages = catalog.notes.filter { record in
      let inside = prefix.map { record.url.path.hasPrefix($0) } ?? true
      return inside
        && (search.isEmpty || record.title.localizedCaseInsensitiveContains(search)
          || record.summary.localizedCaseInsensitiveContains(search)
          || record.url.lastPathComponent.localizedCaseInsensitiveContains(search))
    }
    filteredNotes = (folder, search, pages)
    return pages
  }

  var title: String {
    guard let note else { return "" }
    return indexedNote(note)?.title
      ?? note.deletingPathExtension().lastPathComponent
  }

  func start() {
    guard vault == nil else { return }
    let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
      ?? FileManager.default.temporaryDirectory
    guard useDeviceSearchCache(directory: base.appendingPathComponent("AetherOmni/Search", isDirectory: true).path) else {
      error = "Couldn’t initialise the local search cache. Reopen Aether and try again."
      return
    }
    LectureCapture.shared.didFinishClass = { [weak self] page, id in
      await self?.classFinished(note: page, sessionID: id)
    }
    do {
      if let path = UserDefaults.standard.string(forKey: "AetherNotes.lastVault"),
         let saved = LinkedNotebook.all().first(where: { $0.path == path }) {
        do {
          let current = try saved.resolve()
          try NotebookTransfer.requireLocal(current)
          openVault(current, remember: false)
          linkedFolderPaths.insert(current.path)
        } catch {
          self.error = "The last linked folder is unavailable. Connect the drive and choose Linked folders."
          showingStorage = true
        }
      } else if let path = UserDefaults.standard.string(forKey: "AetherNotes.lastVault"),
        FileManager.default.fileExists(atPath: path)
      {
        openVault(URL(fileURLWithPath: path, isDirectory: true), remember: false)
      } else {
        openVault(try NoteFiles.sampleVault(), preferWelcome: true)
      }
    } catch { self.error = error.localizedDescription }
  }

  func openVault(_ url: URL, preferWelcome: Bool = false, remember: Bool = true) {
    guard save() else { return }
    let root = NoteFiles.canonical(url)
    let speech = QuickDictation.shared
    guard root == vault || (!LectureCapture.shared.occupied && !speech.busy && speech.state != .review) else {
      error = "Finish your class or dictation before opening another folder."
      return
    }
    linkRefresh?.cancel()
    for job in descriptionJobs.values { job.cancel() }
    descriptionJobs.removeAll()
    externalRevision = nil
    if remember { UserDefaults.standard.set(root.path, forKey: "AetherNotes.lastVault") }
    previewNote = nil
    closeResearch()
    searchHandoff = nil
    cancelLinkJobs()
    firstTypingNote = nil
    firstClassNote = nil
    undoDeletion = nil
    showingBin = false
    webExport = nil
    openingQuestion = nil
    tutorRequest = nil
    vault = root
    vaultSearch.setVault(root)
    classReveal = nil
    semanticNotebook = semanticSuggestions ? SemanticNotebook(vault: root, resources: modelResources) : nil
    navigation = WorkspaceNavigation()
    recentPaths = recentsKey.flatMap { UserDefaults.standard.stringArray(forKey: $0) } ?? []
    emblemTarget = nil
    emblems = EmblemLibrary(vault: root)
    coverTarget = nil
    covers = PageCovers(vault: root)
    vaultStyle = VaultStyle.load(for: root)
    openPages = []
    closedPages = []
    tabStops.removeAll()
    resumeTab = nil
    pins = Set(UserDefaults.standard.stringArray(forKey: Self.pinKey(root)) ?? [])
    folder = nil
    anchor = nil
    search = ""
    invalidatePaths()
    libraryIndex = LibraryIndex()
    catalog = VaultCatalog()
    topicIndex = WritingTopicIndex()
    clearSelection()
    homeNote = HomeNote.load(in: root)
    let fallback = preferWelcome ? root.appendingPathComponent("Start here.md") : nil
    reload(selecting: homeNote ?? fallback, refreshSearch: false)
  }

  func reload(selecting url: URL? = nil, edit: Bool = false, refreshSearch: Bool = true) {
    guard let vault else { return }
    if refreshSearch { vaultSearch.refresh() }
    let id = UUID()
    catalogueScan?.cancel()
    generation = id
    isIndexing = true
    let previous = catalog.notes
    let revision = catalogRevision
    let priorSelection = (note, folder, text, search)
    catalogueScan = Task {
      defer { if id == generation { isIndexing = false; catalogueScan = nil } }
      do {
        try Task.checkCancellation()
        let worker = Task.detached(priority: .userInitiated) {
          try Task.checkCancellation()
          let old = Dictionary(previous.lazy.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
          let records = try NoteFiles.catalog(vault, previous: old)
          try Task.checkCancellation()
          let topics = WritingTopicIndex(records.notes)
          try Task.checkCancellation()
          let links = WikiLinkIndex(vault: vault, notes: records.notes)
          try Task.checkCancellation()
          return (records, topics, links, LibraryIndex(records, root: vault))
        }
        let (records, topics, preparedLinks, index) = try await withTaskCancellationHandler {
          try await worker.value
        } onCancel: { worker.cancel() }
        guard !Task.isCancelled, id == generation else { return }
        // Import and directory indexing suspend separately. The writer may
        // have changed their text or navigated during either operation.
        let stillHere = !isDirty && (note, folder, text, search) == priorSelection
        if revision != catalogRevision {
          // A save or a class checkpoint landed while the directory was
          // being scanned. Reuse its newer stamp instead of losing its index.
          reload(selecting: stillHere ? url : nil, edit: edit, refreshSearch: false)
          return
        }
        topicIndex = topics
        clearRanker()
        libraryIndex = index
        catalog = records
        generatedLinkIndex = preparedLinks
        recoverLinks(in: vault, generation: id)
        if stillHere, let url, let found = records.notes.first(where: { $0.url.path == url.path })?.url {
          openNote(found, edit: edit)
        }
      } catch {
        guard id == generation else { return }
        self.error = error.localizedDescription
      }
    }
  }

  /// Reactivation picks up provider changes. An open editor is never
  /// replaced from underneath the writer. The normal save path checks bytes.
  func reviewExternalChanges() {
    linkRefresh?.cancel()
    guard let vault, isLinked, !showingStorage, !isIndexing else { return }
    let selected = note
    linkRefresh = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
      guard let self, self.vault == vault, self.note == selected, !isIndexing else { return }
      if let selected {
        let current = await Task.detached(priority: .utility) { try? NoteFiles.read(selected, in: vault).1 }.value
        guard !Task.isCancelled, self.vault == vault, self.note == selected else { return }
        if current != base && !isDirty { externalRevision = selected }
      }
      if !Task.isCancelled, !isDirty, self.vault == vault { reload() }
    }
  }

  func refresh() {
    guard save() else { return }
    if externalRevision != nil, let page = note, let vault {
      do { _ = try NoteFiles.read(page, in: vault) }
      catch { self.error = error.localizedDescription; return }
    }
    externalRevision = nil
    let previouslyOpen = note
    let editing = isEditing
    clearSelection()
    reload(selecting: previouslyOpen, edit: editing)
  }

  func showFolder(_ selected: URL?) {
    guard save() else { return }
    folder = selected
    navigation.visit(.library(folder: selected))
    search = ""
    clearSelection()
  }

  var libraryFolders: [NoteFolder] {
    guard let context = folder ?? vault else { return [] }
    return libraryIndex.folders[context.path] ?? []
  }

  var libraryNotes: [NoteFile] {
    guard let folder, search.isEmpty else { return visibleNotes }
    return (libraryIndex.pages[folder.path] ?? []).compactMap { indexedNote($0) }
  }

  private var cachedPins: [NoteFile]?
  var pinnedNotes: [NoteFile] {
    guard !pins.isEmpty else { return [] }
    if let cachedPins { return cachedPins }
    let pages = pins.compactMap { libraryIndex.position(of: URL(fileURLWithPath: $0, isDirectory: false)) }
      .sorted().map { catalog.notes[$0] }
    cachedPins = pages
    return pages
  }

  func togglePin(_ url: URL) {
    guard let vault, indexedNote(url) != nil else { return }
    if !pins.insert(url.path).inserted { pins.remove(url.path) }
    UserDefaults.standard.set(pins.sorted(), forKey: Self.pinKey(vault))
  }

  private static func pinKey(_ root: URL) -> String { "AetherNotes.pins." + root.path }

  private func indexedLocation(_ url: URL) -> URL {
    // File pickers can give a different spelling of a vault path (for
    // example /var versus /private/var). Resolve only validated descendants,
    // never an untrusted symlink. Keep one tab and index key for that page.
    guard indexedNote(url) == nil, let vault,
          (try? NoteFiles.validate(url, in: vault)) != nil else { return url }
    return indexedNote(NoteFiles.canonical(url))?.url ?? url
  }

  func openNote(_ requested: URL, edit: Bool = false) {
    let url = indexedLocation(requested)
    if selectNote(url, edit: edit) { navigation.visit(.page(url, folder: folder)) }
  }

  private func selectNote(_ url: URL, edit: Bool) -> Bool {
    guard let vault, save() else { return false }
    if note == url {
      if edit { isEditing = true }
      return true
    }
    do {
      let (source, bytes) = try NoteFiles.read(url, in: vault)
      captureTabIfNeeded()
      forgetArrangementUndo()
      linkStatus = ""
      externalRevision = nil
      text = source
      savedText = source
      base = bytes
      hasActiveParagraph = false
      activeEmphasis = []
      editingLineOffset = nil
      resumeTab = nil
      closedPages.removeAll { $0 == url }
      note = url
      searchReveal = nil
      if !openPages.contains(url) { openPages.append(url) }
      anchor = nil
      isEditing = edit
      isDirty = false
      error = nil
      remember(url)
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  private func rememberClosed(_ page: URL) {
    closedPages.removeAll { $0 == page }
    closedPages.append(page)
    if closedPages.count > 16 { tabStops.removeValue(forKey: closedPages.removeFirst()) }
  }

  func closePage(_ url: URL) {
    guard let index = openPages.firstIndex(of: url) else { return }
    if note == url {
      guard save() else { return }
      let others = openPages.filter { $0 != url }
      if others.isEmpty { showFolder(folder) }
      else {
        let neighbour = others[min(index, others.count - 1)]
        switchTab(to: neighbour)
        guard note == neighbour else { return }
      }
    }
    openPages.remove(at: index)
    rememberClosed(url)
  }

  func closeOtherTabs() {
    guard let note else { return }
    for page in openPages.reversed() where page != note { rememberClosed(page) }
    openPages = [note]
  }

  func reopenTab() {
    while let page = closedPages.last {
      if !FileManager.default.fileExists(atPath: page.path) {
        closedPages.removeLast()
        tabStops.removeValue(forKey: page)
        continue
      }
      openLinkedPage(page)
      if note == page { resumeTab = page }
      return
    }
  }

  private func captureTabIfNeeded() {
    guard let note, openPages.contains(note) else { return }
    tabStops[note] = isEditing ? nil : activeViewport?.stop(for: note, in: pageSnapshot)
    activeViewport = nil
  }

  private func clearSelection() {
    captureTabIfNeeded()
    hasActiveParagraph = false
    editingLineOffset = nil
    activeEmphasis = []
    resumeTab = nil
    forgetArrangementUndo()
    writingFocus = false
    note = nil
    searchReveal = nil
    anchor = nil
    text = ""
    savedText = ""
    base = Data()
    isDirty = false
    isEditing = false
  }

  var backlinks: [NoteFile] {
    guard let vault, let note else { return [] }
    let index = links(in: vault)
    return catalog.notes.filter { candidate in
      candidate.url != note
        && candidate.wikiLinks.contains { index.resolve($0.target, from: candidate.url) == note }
    }
  }

  func follow(_ target: String, anchor destination: String?) {
    guard let vault, let note else { return }
    let index = links(in: vault)
    guard let url = index.resolve(target, from: note) else {
      error =
        "Aether could not find a unique note for “" + target
        + "”. Use the vault-relative path for duplicate names."
      return
    }
    openLinkedPage(url)
    if self.note == url { anchor = destination }
  }

  func openLinkedPage(_ requested: URL) {
    let url = indexedLocation(requested)
    guard selectNote(url, edit: false) else { return }
    search = ""
    if let folder, !url.path.hasPrefix(folder.path + "/") { self.folder = nil }
    navigation.visit(.page(url, folder: folder))
    isEditing = false
  }

  func replace(_ block: MarkdownBlock, with value: String) {
    guard let note else { return }
    changeParagraph(in: note, at: block.id, original: block.source, with: value,
                    undo: nil, action: WritingLine(block.source).isTask ? "Toggle Task" : "Edit Block", caret: false)
  }

  func changeText(_ newValue: String) {
    guard !text.utf8.elementsEqual(newValue.utf8) else { return }
    forgetArrangementUndo()
    updateText(newValue)
  }

  private func updateText(_ newValue: String) {
    checkRemovedLinks = true
    text = newValue
    if let note {
      cancelComparison(for: note)
      if !linkStatus.isEmpty { linkStatus = "" }
      LectureCapture.shared.noteChanged(NoteFiles.body(newValue), for: note)
    }
    let changed = !newValue.utf8.elementsEqual(savedText.utf8)
    if isDirty != changed { isDirty = changed }
    delayedSave?.cancel()
    if !isDirty {
      if error != nil { error = nil }
      return
    }
    delayedSave = Task { [weak self] in
      do { try await Task.sleep(for: .milliseconds(720)) } catch { return }
      _ = self?.save()
    }
  }

  @discardableResult
  func save() -> Bool {
    delayedSave?.cancel()
    guard isDirty, let note, let vault else { return true }
    do {
      base = try NoteFiles.save(note, in: vault, text: text, expected: base)
      vaultSearch.update(note)
      rememberRemovedLinks(before: savedText, note: note, vault: vault)
      savedText = text
      if externalRevision != nil { externalRevision = nil }
      isDirty = false
      if error != nil { error = nil }
      updateCatalogueEntry(note)
      connectTopics()
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  /// Make the page available immediately. A full scan must not hold up the first keystroke.
  private func indexNewPage(_ url: URL) {
    let page = NoteFiles.describe(url, modified: .now)
    clearRanker()
    if let old = libraryIndex.position(of: page.url) {
      // A provider may already have added this URL before a restore completed.
      libraryIndex.remove(catalog.notes[old])
      catalog.notes.remove(at: old)
    } else {
      generatedLinkIndex?.insert(page.url)
    }
    libraryIndex.prepend(page)
    catalog.notes.insert(page, at: 0)
    vaultSearch.update(url)
    topicIndex.update(page)
    if isIndexing { reload() }
  }

  func keepStudyDraft(_ answer: String) -> Bool {
    guard vault != nil, !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    let previous = note
    createPage(name: "ChatGPT study draft", source: StudyPacket.draft(answer))
    return note != nil && note != previous
  }

  func newNote() { createPage(name: "Untitled", source: "# \n\n") }

  @discardableResult
  func startForcePractice(dark: Bool, beam: BeamBalance? = nil) -> Bool {
    guard let vault, save() else { return false }
    do {
      let url = try VelinBoardLink.practiceNote(in: vault, folder: folder ?? vault, dark: dark, beam: beam)
      search = ""
      indexNewPage(url)
      openNote(url)
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  func quickClass(_ subject: String = "") {
    let page = QuickClassPage(subject: subject)
    createPage(name: page.filename, source: page.markdown, isClass: true)
  }

  private func createPage(name: String, source: String, isClass: Bool = false) {
    guard let vault, save() else { return }
    do {
      let url = try NoteFiles.create(vault, in: folder ?? vault, name: name, text: source)
      firstClassNote = isClass ? url : nil
      firstTypingNote = isClass ? nil : url
      search = ""
      indexNewPage(url)
      openNote(url)
    } catch { self.error = error.localizedDescription }
  }

  func trashNote(_ url: URL) {
    guard let vault, save(), let page = indexedNote(url) else { return }
    let capture = LectureCapture.shared
    let speech = QuickDictation.shared
    guard !capture.preparing, capture.recording != url, capture.importing != url, capture.processing != url,
      speech.target?.note != url || (!speech.busy && speech.state != .review)
    else { error = "Finish the recording or dictation for this page before moving it to Recently Deleted."; return }
    do {
      let expected: Data
      if note == url { expected = base }
      else {
        guard let stamp = page.catalogStamp, CatalogFileStamp(url) == stamp else { throw NoteFileError.changed }
        expected = try NoteFiles.read(url, in: vault).1
        guard CatalogFileStamp(url) == stamp else { throw NoteFileError.changed }
      }
      let receipt = try VaultBin.store(page, in: vault, expected: expected, starred: pins.contains(url.path))
      emblems.move(url, to: VaultBin.file(receipt, in: vault))
      covers.move(url, to: VaultBin.file(receipt, in: vault))
      pendingLinks.remove(url)
      waitingForLinks[url] = nil
      cancelComparison(for: url)
      if receipt.starred { togglePin(url) }
      if homeNote == url { setHome(nil) }
      if previewNote?.url == url { previewNote = nil }
      if note == url {
        clearSelection()
        navigation.visit(.library(folder: folder))
      }
      openPages.removeAll { $0 == url }
      closedPages.removeAll { $0 == url }
      tabStops.removeValue(forKey: url)
      recentPaths.removeAll { $0 == receipt.originalPath }
      if let recentsKey { UserDefaults.standard.set(recentPaths, forKey: recentsKey) }
      topicIndex.remove(url)
      if let index = libraryIndex.position(of: url) {
        clearRanker()
        generatedLinkIndex?.remove(page.url)
        libraryIndex.remove(page)
        catalog.notes.remove(at: index)
      }
      vaultSearch.update(url)
      if isIndexing { reload() }
      undoDeletion = receipt
      error = nil
    } catch { self.error = error.localizedDescription }
  }

  func restoreNote(_ receipt: VaultBin.Receipt, open: Bool) throws {
    guard let vault else { throw NoteFileError.outsideVault }
    if open && !save() { return }
    let url = try VaultBin.restore(receipt, in: vault)
    emblems.move(VaultBin.file(receipt, in: vault), to: url)
    covers.move(VaultBin.file(receipt, in: vault), to: url)
    indexNewPage(url)
    if receipt.starred && !pins.contains(url.path) { togglePin(url) }
    if undoDeletion?.id == receipt.id { undoDeletion = nil }
    if open { openLinkedPage(url) }
  }

  func saveCopy() {
    guard let vault, let note, isDirty else { return }
    do {
      let url = try NoteFiles.create(
        vault, in: note.deletingLastPathComponent(), name: "Recovered note", text: text)
      isDirty = false
      error = nil
      reload(selecting: url, edit: true)
    } catch { self.error = error.localizedDescription }
  }

  func newFolder(_ name: String) {
    guard let vault, save() else { return }
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !title.isEmpty, !title.hasPrefix("."), title != "_assets",
      !title.contains(where: { "/\\:*?\"<>|".contains($0) || $0.isNewline })
    else {
      error = "Enter a folder name without slashes or reserved characters."
      return
    }
    let target = (folder ?? vault).appendingPathComponent(title, isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
      showFolder(target)
      reload()
    } catch { self.error = error.localizedDescription }
  }

  func importURLs(_ urls: [URL]) async -> [String] {
    guard let vault, save() else { return [] }
    let priorSelection = (note, folder, text, search)
    let destination =
      folder.map { $0.pathComponents.dropFirst(vault.pathComponents.count).joined(separator: "/") }
      ?? ""
    let results = await Task.detached(priority: .userInitiated) {
      var receipts: [String] = []
      var messages: [String] = []
      for url in urls {
        let grant = url.isFileURL && url.startAccessingSecurityScopedResource()
        defer { if grant { url.stopAccessingSecurityScopedResource() } }
        do {
          let result = try importDrop(
            vault: vault.path, folder: destination,
            source: url.isFileURL ? url.path : url.absoluteString,
            lecture: nil, renderedHtml: nil, recognizedText: ImageText.recognize(url))
          receipts.append(contentsOf: result.notes)
          if let warning = result.indexWarning { messages.append(warning) }
        } catch { messages.append(error.localizedDescription) }
      }
      return (receipts, messages)
    }.value
    if self.vault == vault {
      // A long PDF or browser-note import may finish after the student has moved
      // to another note or resumed typing. Refresh search without moving focus.
      if !isDirty, (note, folder, text, search) == priorSelection, let first = results.0.first {
        search = ""
        reload(selecting: vault.appendingPathComponent(first))
      } else {
        reload()
      }
    }
    return results.1
  }
}

/// Serialise expensive scans so repeated saves cannot start an unbounded
/// number of simultaneous file reads. Drop superseded work before parsing it.
private actor SavedPageDescriptions {
  func read(_ page: URL, vault: URL, expected stamp: CatalogFileStamp) -> NoteFile? {
    guard !Task.isCancelled, CatalogFileStamp(page) == stamp,
          (try? NoteFiles.validate(page, in: vault)) != nil else { return nil }
    let record = NoteFiles.describe(page, modified: .now)
    return record.catalogStamp == stamp ? record : nil
  }
}
