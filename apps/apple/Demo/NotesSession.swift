import AppKit
import Combine
import SwiftUI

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
  // A save changes one record. Structural changes still rebuild all lookups.
  private var updatingIndex: Int?
  @Published private(set) var catalog = VaultCatalog() {
    didSet {
      catalogRevision &+= 1
      generatedLinkIndex = nil
      if let i = updatingIndex, let prior = notesByURL[catalog.notes[i].url] {
        let record = catalog.notes[i]
        notesByURL[record.url] = record
        taskCounts.done += record.tasks.done - prior.tasks.done
        taskCounts.total += record.tasks.total - prior.tasks.total
        return
      }
      notesByURL = Dictionary(catalog.notes.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
      folderURLs = Set(catalog.folders.map(\.url))
      taskCounts = catalog.notes.reduce(into: ChecklistProgress()) { $0.add($1.tasks) }
      folderCounts = catalog.notes.reduce(into: [:]) { counts, item in
        counts[item.url.deletingLastPathComponent().path, default: 0] += 1
      }
    }
  }
  private var notesByURL: [URL: NoteFile] = [:]
  private(set) var topicIndex = WritingTopicIndex()
  @Published private(set) var isIndexing = false
  func indexedNote(_ url: URL) -> NoteFile? { notesByURL[url] }
  private var folderURLs: Set<URL> = []
  @Published private(set) var navigation = WorkspaceNavigation()
  @Published private var recentPaths: [String] = []
  @Published private(set) var homeNote: URL?
  @Published var showingQuickAdd = false
  @Published var showingWalkthrough = false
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
    return recentPaths.compactMap { notesByURL[vault.appendingPathComponent($0)] }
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
      case .library(let folder): return folder.map { folderURLs.contains($0) } ?? true
      case .page(let url, _): return notesByURL[url] != nil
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
      folder = scope.flatMap { folderURLs.contains($0) ? $0 : nil }
    }
    search = ""
    navigation.select(destination)
  }

  private(set) var taskCounts = ChecklistProgress()
  private(set) var folderCounts: [String: Int] = [:]
  private(set) var catalogRevision: UInt64 = 0
  enum Picker { case switcher, link, phrase }
  let insertDrag = InsertDrag()
  let pageCommands = PassthroughSubject<StudioCommand, Never>()
  @Published var editingLineOffset: Int?
  @Published var hasActiveParagraph = false
  @Published var activeEmphasis: Set<InlineStyle> = []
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

  func matchPages(_ query: String, limit: UInt32) async -> [NoteFile] {
    guard let vault else { return [] }
    let notes = catalog.notes
    if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return Array(notes.prefix(Int(limit)))
    }
    return await Task.detached(priority: .userInitiated) {
      let depth = vault.pathComponents.count
      let candidates = notes.map {
        PageCandidate(
          title: $0.title,
          relativePath: $0.url.pathComponents.dropFirst(depth).joined(separator: "/"))
      }
      return rankVaultPages(query: query, pages: candidates, limit: limit).map { notes[Int($0)] }
    }.value
  }
  @Published private(set) var note: URL?
  @Published private(set) var pins: Set<String> = []
  @Published private(set) var textRevision: UInt64 = 0
  private var renderedPage: PageSnapshot?
  var pageSnapshot: PageSnapshot {
    if let renderedPage { return renderedPage }
    let current = PageSnapshot(text)
    renderedPage = current
    return current
  }

  @Published private(set) var text = "" {
    didSet {
      renderedPage = nil
      if recapRequest != nil { recapRequest = nil }
      textRevision &+= 1
    }
  }
  @Published private(set) var isDirty = false
  @Published var isEditing = false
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
  func applyArrangement(note: URL, expected: String, replacement: String, undo: UndoManager?, actionName: String = "Arrange Blocks") -> Bool {
    guard self.note == note, text.utf8.elementsEqual(expected.utf8) else { return false }
    changeStructure(replacement, undo: undo, action: actionName, caret: false)
    arrangementRevision &+= 1
    return true
  }

  /// Structural edits change which native view owns the caret. Use the same
  /// history as typing so that undoing a new paragraph doesn't discard its text.
  func changeStructure(_ updated: String, undo: UndoManager?, action: String, caret: Bool = true, edit: PageEdits.Edit? = nil) {
    guard let note, !text.utf8.elementsEqual(updated.utf8) else { return }
    pageEdits.connect(undo)
    pageEdits.record(edit ?? .init(before: text, after: updated), page: note, session: self, action: action, caret: caret)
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
                       undo: UndoManager?, action: String) -> Bool {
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
    let prepared = renderedPage?.replacing(at: offset, original: original, with: line)
    changeStructure(replacement, undo: undo, action: action, edit: delta)
    renderedPage = prepared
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
  private var generatedLinkIndex: WikiLinkIndex?
  var inspectMapLink: URL?
  func pageForReference(_ block: MarkdownBlock, from page: URL) -> NoteFile? {
    guard let vault, let markup = block.generatedReference else { return nil }
    if generatedLinkIndex == nil { generatedLinkIndex = WikiLinkIndex(vault: vault, notes: catalog.notes) }
    guard let url = generatedLinkIndex?.resolveGenerated(markup, from: page), url != page else { return nil }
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
    linkJobs.removeValue(forKey: note)?.cancel()
    linkRevisions.removeValue(forKey: note)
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
          let i = catalog.notes.firstIndex(where: { $0.url == page }),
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
    linkJobs.removeValue(forKey: note)?.cancel()
    linkRevisions[note] = nil
    var receipt = resuming
    if manual {
      pendingLinks.remove(note)
    } else if receipt == nil, let page = indexedNote(note) {
      receipt = pendingLinks.save(page, in: vault, bytes: baseline, afterClass: afterClass)
    }
    if let receipt, linkJobs.count >= 3 {
      waitingForLinks[note] = receipt
      return
    }
    let revision = UUID()
    let records = catalog.notes, topics = topicIndex, notebook = semanticNotebook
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
          let index = WikiLinkIndex(vault: vault, notes: records)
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
        // The native block editor can append a link without moving a
        // student's active paragraph. In the raw editor, defer the change.
        let mayAppend = MarkdownBlock.parse(source).last?.isCode == false
        while self.vault == vault && self.note == note && !isDirty && base == baseline &&
          (isEditing || (!mayAppend && hasActiveParagraph && (editingLineOffset ?? Int.max) > first.passage.id)) {
          if manual { linkStatus = "Finish editing the paragraph to place the link." }
          try await Task.sleep(for: .milliseconds(600))
        }
        try Task.checkCancellation()
        guard self.vault == vault, linkRevisions[note] == revision, manual || automaticLinks,
              self.note != note || (!isDirty && text.utf8.elementsEqual(source.utf8) && base == baseline),
              indexedNote(note) != nil else { return }
        let index = WikiLinkIndex(vault: vault, notes: catalog.notes)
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
    updatingIndex = index
    defer { updatingIndex = nil }
    catalog.notes[index] = record
  }

  private let descriptions = SavedPageDescriptions()

  private func updateCatalogueEntry(_ note: URL) {
    // Large pages are outside the automatic-link size limit. Avoid scanning
    // the whole page on the main thread after every autosave.
    guard let vault, let stamp = CatalogFileStamp(note) else { return }
    if stamp.size < 180_000 {
      applyDescription(NoteFiles.describe(note, modified: .now))
      return
    }
    Task { [weak self, descriptions] in
      guard let record = await descriptions.read(note, vault: vault, expected: stamp),
            let self, self.vault == vault, CatalogFileStamp(note) == stamp else { return }
      self.applyDescription(record)
    }
  }

  private func applyDescription(_ record: NoteFile) {
    guard let index = catalog.notes.firstIndex(where: { $0.url == record.url }) else { return }
    var updated = record
    updated.classPassages = catalog.notes[index].classPassages
    replaceRecord(at: index, with: updated)
    topicIndex.update(updated)
  }

  private func rememberRemovedLinks(before: String, after: String, note: URL, vault: URL) {
    guard before.contains(MarkdownBlock.referenceMarker) || before.contains(MarkdownBlock.semanticMarker) else { return }
    let index = WikiLinkIndex(vault: vault, notes: catalog.notes)
    func references(_ source: String) -> Set<URL> {
      Set(MarkdownBlock.parse(source).compactMap(\.generatedReference).compactMap { index.resolveGenerated($0, from: note) })
    }
    let removed = references(before).subtracting(references(after))
    guard !removed.isEmpty else { return }
    let key = excludedLinkKey(note)
    UserDefaults.standard.set(dismissedLinks(for: note).union(removed).map(\.path).sorted(), forKey: key)
  }

  private var base = Data()
  private var savedText = ""
  private var delayedSave: Task<Void, Never>?
  private var generation = UUID()

  var visibleNotes: [NoteFile] {
    if folder == nil && search.isEmpty { return catalog.notes }
    return catalog.notes.filter { record in
      let inside = folder.map { record.url.path.hasPrefix($0.path + "/") } ?? true
      return inside
        && (search.isEmpty || record.title.localizedCaseInsensitiveContains(search)
          || record.summary.localizedCaseInsensitiveContains(search)
          || record.url.lastPathComponent.localizedCaseInsensitiveContains(search))
    }
  }

  var title: String {
    guard let note else { return "" }
    return notesByURL[note]?.title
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
    generation = id
    isIndexing = true
    let previous = notesByURL
    let revision = catalogRevision
    let priorSelection = (note, folder, text, search)
    Task {
      defer { if id == generation { isIndexing = false } }
      do {
        let (records, topics) = try await Task.detached(priority: .userInitiated) {
          let records = try NoteFiles.catalog(vault, previous: previous)
          return (records, WritingTopicIndex(records.notes))
        }.value
        guard id == generation else { return }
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
        catalog = records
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
    let context = folder ?? vault
    return catalog.folders.filter { $0.url.deletingLastPathComponent().path == context?.path }
  }

  var libraryNotes: [NoteFile] {
    let matches = visibleNotes
    guard let folder, search.isEmpty else { return matches }
    return matches.filter { $0.url.deletingLastPathComponent().path == folder.path }
  }

  var pinnedNotes: [NoteFile] { pins.isEmpty ? [] : catalog.notes.filter { pins.contains($0.url.path) } }

  func togglePin(_ url: URL) {
    guard let vault, notesByURL[url] != nil else { return }
    if !pins.insert(url.path).inserted { pins.remove(url.path) }
    UserDefaults.standard.set(pins.sorted(), forKey: Self.pinKey(vault))
  }

  private static func pinKey(_ root: URL) -> String { "AetherNotes.pins." + root.path }

  func openNote(_ url: URL, edit: Bool = false) {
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
    let index = WikiLinkIndex(vault: vault, notes: catalog.notes)
    return catalog.notes.filter { candidate in
      candidate.url != note
        && candidate.wikiLinks.contains { index.resolve($0.target, from: candidate.url) == note }
    }
  }

  func follow(_ target: String, anchor destination: String?) {
    guard let vault, let note else { return }
    let index = WikiLinkIndex(vault: vault, notes: catalog.notes)
    guard let url = index.resolve(target, from: note) else {
      error =
        "Aether could not find a unique note for “" + target
        + "”. Use the vault-relative path for duplicate names."
      return
    }
    openLinkedPage(url)
    if self.note == url { anchor = destination }
  }

  func openLinkedPage(_ url: URL) {
    guard selectNote(url, edit: false) else { return }
    search = ""
    if let folder, !url.path.hasPrefix(folder.path + "/") { self.folder = nil }
    navigation.visit(.page(url, folder: folder))
    isEditing = false
  }

  func replace(_ block: MarkdownBlock, with value: String) {
    let current = text as NSString
    guard NSMaxRange(block.range) <= current.length,
      current.substring(with: block.range) == block.source
    else { return }
    changeStructure(current.replacingCharacters(in: block.range, with: value), undo: nil,
                    action: WritingLine(block.source).isTask ? "Toggle Task" : "Edit Block", caret: false)
  }

  func changeText(_ newValue: String) {
    guard !text.utf8.elementsEqual(newValue.utf8) else { return }
    forgetArrangementUndo()
    updateText(newValue)
  }

  private func updateText(_ newValue: String) {
    text = newValue
    if let note {
      linkJobs.removeValue(forKey: note)?.cancel()
      linkRevisions.removeValue(forKey: note)
      if !linkStatus.isEmpty { linkStatus = "" }
      LectureCapture.shared.noteChanged(NoteFiles.body(newValue), for: note)
    }
    isDirty = !newValue.utf8.elementsEqual(savedText.utf8)
    delayedSave?.cancel()
    if !isDirty {
      error = nil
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
      rememberRemovedLinks(before: savedText, after: text, note: note, vault: vault)
      savedText = text
      externalRevision = nil
      isDirty = false
      error = nil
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

  func startForcePractice(dark: Bool) {
    guard let vault, save() else { return }
    do {
      let url = try VelinBoardLink.practiceNote(in: vault, folder: folder ?? vault, dark: dark)
      search = ""
      indexNewPage(url)
      openNote(url)
    } catch { self.error = error.localizedDescription }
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
      linkJobs.removeValue(forKey: url)?.cancel()
      linkRevisions.removeValue(forKey: url)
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
      catalog.notes.removeAll { $0.url == url }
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
