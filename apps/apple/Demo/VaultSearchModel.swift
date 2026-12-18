import Foundation
import Combine

/// One serial executor keeps SQLite and disk work off the UI thread. Results are
/// tagged by vault and query generations before they are published on MainActor.
actor VaultSearchWorker {
  func refresh(_ vault: URL, rebuild: Bool) throws -> SearchIndexStatus {
    try refreshVaultSearch(vault: vault.path, rebuild: rebuild)
  }

  func search(_ vault: URL, query: String) throws -> [VaultSearchHit] {
    try searchVault(vault: vault.path, query: query, limit: 100)
  }

  /// Reuse the validation and replacement transaction without issuing a full query.
  func update(_ vault: URL, path: String) throws {
    _ = try resolveVaultSearchHit(vault: vault.path, relativePath: path, query: "")
  }

  func resolve(_ vault: URL, path: String, query: String) throws -> SearchOpening? {
    let url = vault.appendingPathComponent(path)
    let before = try NoteFiles.readBytes(url, in: vault)
    let hit = try resolveVaultSearchHit(vault: vault.path, relativePath: path, query: query)
    let (text, bytes) = try NoteFiles.read(url, in: vault)
    guard bytes == before else { throw NoteFileError.changed }
    guard let hit else { return nil }
    return SearchOpening(hit: hit, text: text, bytes: bytes)
  }
}

struct SearchOpening: Sendable {
  let hit: VaultSearchHit
  let text: String
  let bytes: Data
}

@MainActor
final class VaultSearchModel: ObservableObject {
  @Published var query = "" { didSet { if query != oldValue { scheduleSearch() } } }
  @Published private(set) var hits: [VaultSearchHit] = []
  @Published private(set) var isIndexing = false
  @Published private(set) var isSearching = false
  @Published private(set) var error: String?
  @Published private(set) var indexedCount = 0
  @Published private(set) var skippedCount = 0
  let worker = VaultSearchWorker()
  private var vault: URL?
  private var generation = UUID()
  private var queryGeneration = UUID()
  private var searchTask: Task<Void, Never>?
  private var refreshTask: Task<Void, Never>?
  private var refreshAgain = false
  private var rebuildAgain = false

  func setVault(_ url: URL) {
    generation = UUID()
    searchTask?.cancel()
    refreshTask?.cancel()
    vault = url
    hits = []
    query = ""
    indexedCount = 0
    skippedCount = 0
    error = nil
    isIndexing = false
    isSearching = false
    refreshAgain = false
    rebuildAgain = false
    refresh()
  }

  func update(_ page: URL) {
    guard let vault, page.path.hasPrefix(vault.path + "/") else { return }
    let path = page.pathComponents.dropFirst(vault.pathComponents.count).joined(separator: "/")
    let request = generation
    Task { [weak self, worker] in
      do {
        try await worker.update(vault, path: path)
        guard let self, request == generation else { return }
        if !query.isEmpty { scheduleSearch() }
      } catch {
        guard let self, request == generation else { return }
        self.error = error.localizedDescription
      }
    }
  }

  func refresh(rebuild: Bool = false) {
    guard let vault else { return }
    if isIndexing {
      refreshAgain = true
      rebuildAgain = rebuildAgain || rebuild
      return
    }
    let request = generation
    isIndexing = true
    refreshTask = Task { [weak self, worker] in
      do {
        let status = try await worker.refresh(vault, rebuild: rebuild)
        guard let self, !Task.isCancelled, self.generation == request else { return }
        self.isIndexing = false
        self.error = nil
        self.indexedCount = Int(status.indexedNotes)
        self.skippedCount = Int(status.skippedNotes)
        if rebuild || status.updatedNotes > 0 || status.removedNotes > 0 || self.hits.isEmpty {
          self.scheduleSearch()
        }
        self.finishRefresh()
      } catch {
        guard let self, !Task.isCancelled, self.generation == request else { return }
        self.searchTask?.cancel()
        self.queryGeneration = UUID()
        self.isIndexing = false
        self.isSearching = false
        self.hits = []
        self.error = error.localizedDescription
        self.finishRefresh()
      }
    }
  }

  private func finishRefresh() {
    guard refreshAgain else { return }
    let rebuild = rebuildAgain
    refreshAgain = false
    rebuildAgain = false
    refresh(rebuild: rebuild)
  }

  private func scheduleSearch() {
    searchTask?.cancel()
    let request = UUID()
    queryGeneration = request
    hits = []
    let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let vault, !query.isEmpty else { isSearching = false; return }
    let vaultGeneration = generation
    isSearching = true
    searchTask = Task { [weak self, worker] in
      do {
        try await Task.sleep(for: .milliseconds(160))
        let results = try await worker.search(vault, query: query)
        guard let self, !Task.isCancelled, self.generation == vaultGeneration,
          self.queryGeneration == request else { return }
        self.hits = results
        self.isSearching = false
        self.error = nil
      } catch {
        guard let self, !Task.isCancelled, self.generation == vaultGeneration,
          self.queryGeneration == request else { return }
        self.isSearching = false
        self.error = error.localizedDescription
      }
    }
  }
}
