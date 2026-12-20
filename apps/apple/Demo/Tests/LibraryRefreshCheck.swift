import AppKit

@main struct LibraryRefreshCheck {
  @MainActor static func main() async throws {
    _ = NSApplication.shared
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory)
      .appendingPathComponent(UUID().uuidString, isDirectory: true)
    let lab = root.appendingPathComponent("Lab", isDirectory: true)
    let drafts = lab.appendingPathComponent("Drafts", isDirectory: true)
    try FileManager.default.createDirectory(at: drafts, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let page = try NoteFiles.create(root, in: lab, name: "Experiment",
      text: "# Experiment\n\nValve pressure\n\n- [ ] Graph\n\n> See also · [[Reference]]")
    let reference = try NoteFiles.create(root, in: root, name: "Reference", text: "# Reference")
    let nested = try NoteFiles.create(root, in: drafts, name: "Record", text: "# Record\n\nValve test")
    let session = NotesSession(modelResources: nil)
    session.openVault(root, remember: false)
    for _ in 0..<250 where session.isIndexing { try await Task.sleep(for: .milliseconds(20)) }
    precondition(!session.isIndexing)
    let cache = LibraryBrowser.LibraryListCache()
    func urls(_ filter: LibraryBrowser.Filter = .all, _ order: LibraryBrowser.Order = .title) -> [URL] {
      cache.result(session: session, filter: filter, order: order).map(\.url)
    }
    precondition(urls() == [page, nested, reference])
    precondition(urls(.starred).isEmpty)
    session.togglePin(page)
    precondition(urls(.starred) == [page])
    session.togglePin(reference)
    precondition(session.pinnedNotes.map(\.url) == session.catalog.notes.filter { $0.url != nested }.map(\.url))
    session.togglePin(reference)
    session.togglePin(page)
    precondition(urls(.starred).isEmpty && session.pinnedNotes.isEmpty)
    session.showFolder(lab)
    precondition(urls() == [page] && session.visibleNotes.count == 2)
    precondition(session.libraryIndex.noteCount(in: lab) == .init(direct: 1, total: 2))
    precondition(cache.result(session: session, filter: .all, order: .title, recursive: true).map(\.url) == [page, nested])
    precondition(cache.result(session: session, filter: .remaining, order: .title, recursive: true).map(\.url) == [page])
    precondition(urls() == [page])
    session.search = "valve"
    precondition(urls() == [page, nested])
    session.search = "test"
    precondition(urls() == [nested])
    session.search = ""
    session.showFolder(nil)
    precondition(urls(.remaining) == [page] && urls(.all, .links).first == page)
    session.openNote(page)
    func edit(_ original: String, _ replacement: String) {
      let offset = session.pageSnapshot.rows.first { $0.source == original }!.id
      precondition(session.changeParagraph(in: page, at: offset, original: original,
                                           with: replacement, undo: nil, action: "Typing"))
    }
    edit("- [ ] Graph", "- [x] Graph")
    session.togglePin(page)
    precondition(session.pinnedNotes.first?.tasks.done == 0)
    precondition(session.save() && session.dismissedLinks(for: page).isEmpty)
    precondition(session.pinnedNotes.first?.tasks.done == 1)
    session.togglePin(page)
    precondition(urls(.remaining).isEmpty && urls(.complete) == [page])
    edit("> See also · [[Reference]]", "")
    edit("Valve pressure", "Gauge pressure")
    precondition(session.save() && session.dismissedLinks(for: page).contains(reference))
    precondition(urls(.connected).isEmpty)
    session.resetConnections(for: page)
    session.search = "valve"
    precondition(urls() == [nested])
    let obsolete = Task { @MainActor in await session.matchPages("Reference", limit: 3) }
    obsolete.cancel()
    let none = await obsolete.value
    precondition(none.isEmpty)
    let matches = await session.matchPages("Reference", limit: 3)
    precondition(matches.first?.url == reference)
    print("PASS filters, nested search, starred notes, linked edits, task counts and cancelled results.")
  }
}
