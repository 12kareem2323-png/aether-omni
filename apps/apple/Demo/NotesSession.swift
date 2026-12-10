import AppKit
import Combine
import SwiftUI

@MainActor
final class NotesSession: ObservableObject {
  @Published private(set) var vault: URL?
  @Published private(set) var folder: URL?
  @Published private(set) var catalog = VaultCatalog() {
    didSet {
      catalogRevision &+= 1
      notesByURL = Dictionary(catalog.notes.map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
      folderURLs = Set(catalog.folders.map(\.url))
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

  private(set) var folderCounts: [String: Int] = [:]
  private(set) var catalogRevision: UInt64 = 0
  enum Picker { case switcher, link }
  let pageCommands = PassthroughSubject<StudioCommand, Never>()
  var editingLineOffset: Int?
  @Published var hasActiveParagraph = false
  @Published var inspectorOpen = UserDefaults.standard.bool(forKey: "AetherNotes.showInspector") {
    didSet { UserDefaults.standard.set(inspectorOpen, forKey: "AetherNotes.showInspector") }
  }
  var firstTypingNote: URL?
  @Published private(set) var openPages: [URL] = []
  let pickPage = PassthroughSubject<Picker, Never>()
  @Published var showingSwitcher = false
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
  @Published private(set) var text = "" { didSet { textRevision &+= 1 } }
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
  private weak var arrangementUndo: UndoManager?

  private func forgetArrangementUndo() {
    arrangementUndo?.removeAllActions(withTarget: self)
    arrangementUndo = nil
  }

  @discardableResult
  func applyArrangement(note: URL, expected: String, replacement: String, undo: UndoManager?, actionName: String = "Arrange Blocks")
    -> Bool
  {
    guard self.note == note, text.utf8.elementsEqual(expected.utf8) else { return false }
    updateText(replacement)
    arrangementRevision &+= 1
    arrangementUndo = undo
    undo?.registerUndo(withTarget: self) { [weak undo] session in
      session.applyArrangement(note: note, expected: replacement, replacement: expected, undo: undo, actionName: actionName)
    }
    undo?.setActionName(actionName)
    return true
  }

  @Published var automaticLinks = UserDefaults.standard.object(forKey: "AetherNotes.automaticLinks") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(automaticLinks, forKey: "AetherNotes.automaticLinks")
      if !automaticLinks { linkJobs.values.forEach { $0.cancel() }; linkJobs.removeAll() }
    }
  }
  @Published var linkStatus = ""
  @Published var researchTab: ResearchTab?
  private var linkJobs: [URL: Task<Void, Never>] = [:]
  private var linkRevisions: [URL: UUID] = [:]

  private func excludedLinkKey(_ note: URL) -> String { "AetherNotes.dismissedLinks." + note.path }

  func connectTopics(manual: Bool = false) {
    guard (automaticLinks || manual), let note, let vault, !isDirty, text.utf8.count < 180_000 else { return }
    linkJobs[note]?.cancel()
    if linkJobs.count >= 3, let other = linkJobs.keys.first(where: { $0 != note }) {
      linkJobs.removeValue(forKey: other)?.cancel(); linkRevisions.removeValue(forKey: other)
    }
    let source = text, baseline = base, revision = UUID()
    let records = catalog.notes, topics = topicIndex
    let excluded = Set(UserDefaults.standard.stringArray(forKey: excludedLinkKey(note)) ?? [])
    linkRevisions[note] = revision
    if manual { linkStatus = "Looking for a related passage…" }
    linkJobs[note] = Task {
      defer {
        if linkRevisions[note] == revision { linkJobs.removeValue(forKey: note); linkRevisions.removeValue(forKey: note) }
      }
      do {
        if !manual { try await Task.sleep(for: .seconds(3)) }
        try Task.checkCancellation()
        let options = await Task.detached(priority: .utility) {
          let body = NoteFiles.body(source)
          let query = note.deletingPathExtension().lastPathComponent + " " + body.prefix(3200)
          let urls = Set(topics.related(query, excluding: note, limit: 24))
          let subset = records.filter { urls.contains($0.url) && !excluded.contains($0.url.path) }
          return ContextLinkChoice.shortlist(source: source, current: note, vault: vault,
            candidates: subset, index: WikiLinkIndex(vault: vault, notes: records))
        }.value
        try Task.checkCancellation()
        guard let choice = try await ContextLinkChoice.pick(options) else {
          if manual && self.note == note && !Task.isCancelled { linkStatus = "No new connection found in this passage." }
          return
        }
        try Task.checkCancellation()
        // Inserting above the caret would shift the active block's offsets. Wait until
        // that paragraph is committed or the writer switches notes.
        while self.vault == vault && self.note == note && !isDirty && base == baseline &&
          (isEditing || (hasActiveParagraph && (editingLineOffset ?? Int.max) > choice.passage.id)) {
          if manual { linkStatus = "Connection ready. Finish this paragraph to place it." }
          try await Task.sleep(for: .milliseconds(600))
        }
        try Task.checkCancellation()
        guard self.vault == vault, self.note != note || (!isDirty && text.utf8.elementsEqual(source.utf8) && base == baseline),
          let target = indexedNote(choice.target.url), FileManager.default.fileExists(atPath: target.url.path) else { return }
        let index = WikiLinkIndex(vault: vault, notes: catalog.notes)
        let link = WikiCompletion.link(to: target, from: note, in: index)
        let output = choice.materialize(in: source, link: link)
        let bytes = try NoteFiles.save(note, in: vault, text: output, expected: baseline)
        if self.note == note {
          self.text = output; savedText = output; base = bytes
          linkStatus = "Linked " + target.title
        }
        if let i = catalog.notes.firstIndex(where: { $0.url == note }) {
          let updated = NoteFiles.describe(note, modified: .now)
          catalog.notes[i] = updated; topicIndex.update(updated)
        }
      } catch is CancellationError { }
      catch { if manual && self.note == note { linkStatus = error.localizedDescription } }
    }
  }

  private func rememberRemovedLinks(before: String, after: String, note: URL, vault: URL) {
    let marker = "> See also · "
    guard before.contains(marker) else { return }
    func references(_ source: String) -> Set<String> {
      Set(source.split(whereSeparator: \.isNewline).filter { $0.hasPrefix(marker) }
        .flatMap { WikiLink.references(in: String($0)).map(\.target) })
    }
    let removed = references(before).subtracting(references(after))
    guard !removed.isEmpty else { return }
    let index = WikiLinkIndex(vault: vault, notes: catalog.notes)
    let key = excludedLinkKey(note)
    let previous = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
    UserDefaults.standard.set(Array(previous.union(removed.compactMap { index.resolve($0, from: note)?.path })), forKey: key)
  }

  private var base = Data()
  private var savedText = ""
  private var delayedSave: Task<Void, Never>?
  private var generation = UUID()

  var visibleNotes: [NoteFile] {
    catalog.notes.filter { record in
      let inside = folder.map { record.url.path.hasPrefix($0.path + "/") } ?? true
      return inside
        && (search.isEmpty || record.title.localizedCaseInsensitiveContains(search)
          || record.summary.localizedCaseInsensitiveContains(search)
          || record.url.lastPathComponent.localizedCaseInsensitiveContains(search))
    }
  }

  var title: String {
    guard let note else { return "" }
    return catalog.notes.first(where: { $0.url == note })?.title
      ?? note.deletingPathExtension().lastPathComponent
  }

  func start() {
    guard vault == nil else { return }
    do {
      if let path = UserDefaults.standard.string(forKey: "AetherNotes.lastVault"),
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
    if remember { UserDefaults.standard.set(root.path, forKey: "AetherNotes.lastVault") }
    previewNote = nil
    researchTab = nil
    vault = root
    navigation = WorkspaceNavigation()
    recentPaths = recentsKey.flatMap { UserDefaults.standard.stringArray(forKey: $0) } ?? []
    vaultStyle = VaultStyle.load(for: root)
    openPages = []
    pins = Set(UserDefaults.standard.stringArray(forKey: Self.pinKey(root)) ?? [])
    folder = nil
    anchor = nil
    search = ""
    catalog = VaultCatalog()
    topicIndex = WritingTopicIndex()
    clearSelection()
    reload(selecting: preferWelcome ? root.appendingPathComponent("Start here.md") : nil)
  }

  func reload(selecting url: URL? = nil, edit: Bool = false) {
    guard let vault else { return }
    let id = UUID()
    generation = id
    isIndexing = true
    let previous = notesByURL
    Task {
      defer { if id == generation { isIndexing = false } }
      do {
        let (records, topics) = try await Task.detached(priority: .userInitiated) {
          let records = try NoteFiles.catalog(vault, previous: previous)
          return (records, WritingTopicIndex(records.notes))
        }.value
        guard id == generation else { return }
        topicIndex = topics
        catalog = records
        if let url, records.notes.contains(where: { $0.url.path == url.path }) {
          if let found = records.notes.first(where: { $0.url.path == url.path })?.url {
            openNote(found, edit: edit)
          }
        }
      } catch {
        guard id == generation else { return }
        self.error = error.localizedDescription
      }
    }
  }

  func refresh() {
    guard save() else { return }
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

  var pinnedNotes: [NoteFile] { catalog.notes.filter { pins.contains($0.url.path) } }

  func togglePin(_ url: URL) {
    guard let vault, catalog.notes.contains(where: { $0.url == url }) else { return }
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
      forgetArrangementUndo()
      linkStatus = ""
      text = source
      savedText = source
      base = bytes
      hasActiveParagraph = false
      note = url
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

  func closePage(_ url: URL) {
    guard let index = openPages.firstIndex(of: url) else { return }
    if note == url {
      guard save() else { return }
      let others = openPages.filter { $0 != url }
      if others.isEmpty { showFolder(folder) }
      else {
        openLinkedPage(others[min(index, others.count - 1)])
        guard note != url else { return }
      }
    }
    openPages.remove(at: index)
  }

  private func clearSelection() {
    hasActiveParagraph = false
    forgetArrangementUndo()
    writingFocus = false
    note = nil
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
    changeText(current.replacingCharacters(in: block.range, with: value))
  }

  func changeText(_ newValue: String) {
    guard !text.utf8.elementsEqual(newValue.utf8) else { return }
    forgetArrangementUndo()
    updateText(newValue)
  }

  private func updateText(_ newValue: String) {
    text = newValue
    if let note { LectureCapture.shared.noteChanged(newValue, for: note) }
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
      rememberRemovedLinks(before: savedText, after: text, note: note, vault: vault)
      savedText = text
      isDirty = false
      error = nil
      if let index = catalog.notes.firstIndex(where: { $0.url == note }) {
        let updated = NoteFiles.describe(note, modified: .now)
        catalog.notes[index] = updated
        topicIndex.update(updated)
      }
      if text.split(whereSeparator: \.isNewline).filter({ $0.hasPrefix("> See also · ") }).prefix(3).count < 3 { connectTopics() }
      return true
    } catch {
      self.error = error.localizedDescription
      return false
    }
  }

  func newNote() {
    guard let vault, save() else { return }
    do {
      let url = try NoteFiles.create(
        vault, in: folder ?? vault, name: "Untitled", text: "# \n\n")
      firstTypingNote = url
      search = ""
      reload(selecting: url)
    } catch { self.error = error.localizedDescription }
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
    let sourceFolder = folder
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
      if folder == sourceFolder, let first = results.0.first {
        search = ""
        reload(selecting: vault.appendingPathComponent(first))
      } else {
        reload()
      }
    }
    return results.1
  }
}
