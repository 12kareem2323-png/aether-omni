import Foundation
import Observation

/// Each editor retains its last durable version while a save is in flight.
/// Switching pages can neither redirect a pending write nor discard its text.
@Observable @MainActor
final class Draft {
    private(set) var base: PocketNote
    private(set) var text: String
    private(set) var revision: UInt64 = 0
    private(set) var latestSketch: SketchRef?
    private(set) var dirty = false
    private(set) var saving = false
    private(set) var error: String?
    @ObservationIgnored private var delay: Task<Void, Never>?
    @ObservationIgnored private var owner: Task<Bool, Never>?
    @ObservationIgnored private let store: PocketStore
    @ObservationIgnored private let onSave: (PocketNote) -> Void

    init(_ note: PocketNote, store: PocketStore = .live, onSave: @escaping (PocketNote) -> Void) {
        self.store = store
        base = note
        text = note.text
        latestSketch = SketchTokens.references(in: note.text).last?.1
        self.onSave = onSave
    }

    /// Keep byte fidelity for CRLF and composed accents. A cached result avoids
    /// re-comparing a long note for every toolbar, focus or selection change.
    private func refreshDirty() {
        dirty = text.utf8.count != base.text.utf8.count || !text.utf8.elementsEqual(base.text.utf8)
    }

    func edit(_ newValue: String) {
        text = newValue
        refreshDirty()
        revision &+= 1
        delay?.cancel()
        guard error == nil else { return }
        delay = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(380)) } catch { return }
            _ = await self?.save()
        }
    }

    @discardableResult
    func save() async -> Bool {
        if let owner { return await owner.value }
        guard dirty else { error = nil; return true }
        saving = true
        let job = Task { @MainActor in
            defer { self.owner = nil; self.saving = false }
            do {
                while self.dirty {
                    let content = self.text
                    let savingRevision = self.revision
                    let copy = try await self.store.update(self.base, text: content)
                    self.base = copy
                    if self.revision == savingRevision { self.dirty = false }
                    else { self.refreshDirty() }
                    self.latestSketch = SketchTokens.references(in: copy.text).last?.1
                    self.onSave(copy)
                }
                self.error = nil
                return true
            } catch {
                self.error = error.localizedDescription
                return false
            }
        }
        owner = job
        return await job.value
    }

    /// A Files copy can take long enough for another edit. Never clear text
    /// typed after the copy started or discard a save in progress.
    func discardAfterCopy(of copiedRevision: UInt64) -> Bool {
        guard revision == copiedRevision, !saving else { return false }
        delay?.cancel()
        error = nil
        text = base.text
        dirty = false
        revision &+= 1
        return true
    }

    func checkTask() {
        guard text.hasPrefix("- [ ] ") || text.hasPrefix("- [x] ") || text.hasPrefix("- [X] ") else { return }
        edit((text.hasPrefix("- [ ] ") ? "- [x] " : "- [ ] ") + text.dropFirst(6))
    }
}

@Observable @MainActor
final class Notebook {
    var notes: [PocketNote] = []
    var trash: [PocketNote] = []
    var filter: Filter = .all {
        didSet {
            guard filter != oldValue else { return }
            if scope != .everything { scope = .everything }
            else { scheduleSearch(switchedView: true) }
        }
    }
    var scope: ContentScope = .everything {
        didSet { if scope != oldValue { scheduleSearch(switchedView: true) } }
    }
    var query = "" {
        didSet { if query != oldValue { scheduleSearch(fromTyping: true) } }
    }
    var writingStart: (url: URL, position: Int)?
    private(set) var results = NotebookResults()
    private(set) var searching = false
    @ObservationIgnored private let searchIndex = PageIndex()
    @ObservationIgnored let topics = LocalTopics()
    var returnLink: (from: URL, to: URL)?
    @ObservationIgnored private var searchJob: Task<Void, Never>?
    @ObservationIgnored private var queryID = UUID()
    var problem: String?
    private(set) var drafts: [URL: Draft] = [:]
    private var refreshID = 0
    @ObservationIgnored private var retainedURL: URL?

    enum Filter: String, CaseIterable, Identifiable {
        case all = "Notes", tasks = "Tasks", deleted = "Deleted"
        var id: Self { self }
    }

    var visible: [PocketNote] {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && filter != .tasks && scope == .everything {
            return filter == .deleted ? trash : notes
        }
        return results.rows
    }

    /// The library displays small previews immediately. Expensive matches
    /// happen later. An earlier request cannot put back a deleted page.
    private func scheduleSearch(fromTyping: Bool = false, refresh: Bool = false, switchedView: Bool = false) {
        searchJob?.cancel()
        let request = UUID()
        queryID = request
        let mode = filter, raw = query, selection = scope, entries = mode == .deleted ? trash : notes
        let index = searchIndex
        let querying = !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        searching = !entries.isEmpty && (mode == .tasks || querying || selection != .everything)
        // Keep stable rows through a save. Dropping the selected row in a split
        // view can close the note while the student is still typing in it.
        if switchedView || fromTyping || entries.isEmpty {
            results = .init()
        } else {
            let current = Set(entries.map(\.id))
            results.rows.removeAll { !current.contains($0.id) }
        }
        searchJob = Task { [weak self] in
            do {
                if refresh { await index.reset() }
                if fromTyping && querying { try await Task.sleep(for: .milliseconds(160)) }
                try Task.checkCancellation()
                let found = try await index.search(entries, deleted: mode == .deleted, onlyTasks: mode == .tasks, query: raw, scope: selection)
                guard let self, self.queryID == request, !Task.isCancelled else { return }
                self.results = found
                self.searching = false
            } catch is CancellationError { return }
            catch {
                guard let self, self.queryID == request else { return }
                self.searching = false
                self.problem = error.localizedDescription
            }
        }
    }

    func releaseCache() {
        let index = searchIndex
        let topics = self.topics
        Task { await index.reset(); await topics.unload(clear: true) }
    }

    func refresh() async {
        refreshID += 1
        let key = refreshID
        do {
            let items = try await PocketStore.live.list()
            let removed = try await PocketStore.live.list(deleted: true)
            guard refreshID == key, !Task.isCancelled else { return }
            notes = items
            trash = removed
            scheduleSearch(refresh: true)
        } catch is CancellationError {
        } catch { problem = error.localizedDescription }
    }

    private func publish(_ note: PocketNote) {
        refreshID += 1
        let excerpt = String(decoding: note.text.utf8.prefix(1536), as: UTF8.self)
        notes.removeAll { $0.id == note.id }
        let count = note.text.utf8.count
        notes.insert(PocketNote(url: note.url, text: excerpt, modified: note.modified,
                                needsFullRead: count > 1536, byteCount: count), at: 0)
        scheduleSearch()
    }

    func draft(_ url: URL, refresh: Bool = false) async -> Draft? {
        if let current = drafts[url], !refresh || current.dirty || current.saving { return current }
        do {
            let file = try await PocketStore.live.open(url)
            if let current = drafts[url], !refresh || current.dirty || current.saving ||
                current.base.text.utf8.elementsEqual(file.text.utf8) { return current }
            let draft = Draft(file) { [weak self] saved in self?.publish(saved) }
            drafts[url] = draft
            return draft
        } catch { problem = error.localizedDescription; return nil }
    }

    func create(_ text: String = "", importURL: URL? = nil, copyingSketches: Bool = false) async -> URL? {
        do {
            let item: PocketNote
            if let importURL { item = try await PocketStore.live.importNote(from: importURL) }
            else if copyingSketches { item = try await PocketStore.live.duplicate(text) }
            else { item = try await PocketStore.live.create(text) }
            publish(item)
            filter = .all
            scope = .everything
            query = ""
            return item.id
        } catch { problem = error.localizedDescription; return nil }
    }

    func keepDrawing(_ sample: SketchExport) async throws -> URL {
        let note = try await PocketStore.live.recoverSketch(sample)
        publish(note)
        filter = .all
        scope = .everything
        query = ""
        return note.id
    }

    func newPractice(beam: BeamBalance? = nil) async -> URL? {
        do {
            let sample = try await SketchExport.make(BeamPractice.drawing(beam ?? BeamBalance()), paper: .dots)
            let page = try await PocketStore.live.createPractice(sample, beam: beam)
            publish(page)
            filter = .all
            scope = .everything
            query = ""
            return page.id
        } catch {
            problem = error.localizedDescription
            return nil
        }
    }

    func newClass(_ subject: String) async -> URL? {
        let page = QuickClassPage(subject: subject)
        guard let url = await create(page.markdown) else { return nil }
        let range = (page.markdown as NSString).range(of: "\n## Key ideas\n\n")
        if range.location != NSNotFound { writingStart = (url, NSMaxRange(range)) }
        return url
    }

    func move(_ url: URL, toTrash: Bool) async -> Bool {
        if let draft = drafts[url], !(await draft.save()) {
            problem = draft.error
            return false
        }
        do {
            try await PocketStore.live.move(url, toTrash: toTrash)
            drafts.removeValue(forKey: url)
            await refresh()
            return true
        } catch { problem = error.localizedDescription; return false }
    }

    func flush(except retained: URL? = nil) async {
        retainedURL = retained
        for (url, draft) in drafts where url != retained {
            // A later selection can reopen this editor while the file write
            // awaits the notebook actor. Keep its current draft registered.
            if await draft.save(), url != retainedURL, !draft.dirty && !draft.saving && drafts[url] === draft {
                drafts.removeValue(forKey: url)
            } else if let error = draft.error { problem = error }
        }
    }
}
