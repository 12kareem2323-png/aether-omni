import CryptoKit
import Foundation

private struct SearchCheckFailure: Error, CustomStringConvertible {
  let description: String
}

/// Runs against the actual Rust library and NotesSession, using temporary notes only.
@main
struct VaultSearchCheck {
  @MainActor
  static func main() async throws {
    let root = NoteFiles.canonical(URL(fileURLWithPath: NSTemporaryDirectory()))
      .appendingPathComponent("aether-search-check-" + UUID().uuidString)
    let firstVault = root.appendingPathComponent("First vault")
    let secondVault = root.appendingPathComponent("Second vault")
    let east = firstVault.appendingPathComponent("East")
    let west = firstVault.appendingPathComponent("West")
    let archive = firstVault.appendingPathComponent("Archive")
    for directory in [east, west, archive, secondVault] {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    defer { try? FileManager.default.removeItem(at: root) }

    // This command-line executable has its own preferences domain. Restore even that domain.
    let previousVault = UserDefaults.standard.object(forKey: "AetherNotes.lastVault")
    defer {
      if let previousVault {
        UserDefaults.standard.set(previousVault, forKey: "AetherNotes.lastVault")
      } else {
        UserDefaults.standard.removeObject(forKey: "AetherNotes.lastVault")
      }
    }

    let phrase = "orbital welding signal"
    let targetParagraph = "🪶 Café e\u{301}lan: the orbital welding signal reaches this paragraph."
    let prefix = "\u{feff}---\r\ntitle: Shared title\r\ntags: [synthetic]\r\n---\r\n# Shared title\r\n\r\n"
      + String(repeating: "Earlier synthetic engineering material with no search phrase.\r\n\r\n", count: 420)
    let source = prefix + targetParagraph + "\r\n\r\nFinal paragraph.\r\n"
    let longNote = east.appendingPathComponent("Long.md")
    let otherNote = west.appendingPathComponent("Other.md")
    let control = firstVault.appendingPathComponent("Control.md")
    try write(source, to: longNote)
    try write("# Shared title\n\nAnother orbital welding signal appears here.\n", to: otherNote)
    try write("# Control\n\nA quiet synthetic note.\n", to: control)
    try write("# Second\n\nsecondvaulttoken\n", to: secondVault.appendingPathComponent("Second.md"))
    let originalHashes = try hashes([longNote, otherNote, control])

    let session = NotesSession()
    session.openVault(firstVault)
    try await wait("initial vault index and catalog") {
      !session.vaultSearch.isIndexing && session.vaultSearch.indexedCount == 3
        && session.catalog.notes.count == 3
    }
    let hits = try await search(session.vaultSearch, phrase, expected: 2)
    try check(Set(hits.map(\.relativePath)) == ["East/Long.md", "West/Other.md"], "Duplicate titles must retain distinct paths")
    try check(Set(hits.map(\.title)) == ["Shared title"], "Both duplicate note titles must be returned")
    let longHit = try require(hits.first { $0.relativePath == "East/Long.md" }, "Long note result")
    let otherHit = try require(hits.first { $0.relativePath == "West/Other.md" }, "Other result")
    let expectedOffset = (source as NSString).range(of: targetParagraph).location
    try check(expectedOffset > 16_384, "Fixture must exercise body text beyond the title preview")
    try check(longHit.paragraphUtf16Offset == UInt64(expectedOffset), "Rust offset must include BOM, YAML, emoji and CRLF in UTF-16")
    try check(MarkdownBlock.parse(source).contains { $0.id == expectedOffset && $0.source == targetParagraph }, "Search destination must identify the actual Markdown block")
    try check(!longHit.highlights.isEmpty, "Search excerpt must include highlight ranges")
    for hit in hits {
      for mark in hit.highlights {
        let range = NSRange(location: Int(mark.start), length: Int(mark.length))
        try check(Range(range, in: hit.excerpt) != nil, "Highlight UTF-16 range must respect Unicode boundaries")
        let highlighted = (hit.excerpt as NSString).substring(with: range).lowercased()
        try check(!highlighted.isEmpty && phrase.contains(highlighted), "Highlight must identify search text")
      }
    }
    let quickOpen = await session.matchPages("Shared", limit: 100)
    try check(quickOpen.count == 2, "Quick Open still finds duplicate note titles")
    let bodyQuickOpen = await session.matchPages(phrase, limit: 100)
    try check(bodyQuickOpen.isEmpty, "Quick Open keeps title and path matching")
    try check(try hashes([longNote, otherNote, control]) == originalHashes, "Indexing must preserve exact source bytes")

    session.vaultSearch.refresh(rebuild: true)
    try await wait("cache rebuild") { !session.vaultSearch.isIndexing && !session.vaultSearch.isSearching }
    try check(try hashes([longNote, otherNote, control]) == originalHashes, "Cache rebuild must preserve exact source bytes")
    try check(session.vaultSearch.hits.count == 2, "Rebuild must retain search results")
    print("PASS: real UniFFI search, duplicate titles, long body, YAML/CRLF/Unicode offsets, highlight ranges, byte hashes and rebuild")

    let opened = await session.openSearchHit(longHit, query: phrase)
    try check(opened && session.note == longNote && session.text == source, "Search must open the exact note through NotesSession")
    try check(session.searchReveal?.offset == expectedOffset, "Session must publish the matching paragraph for scrolling")
    let externallyChanged = source.replacingOccurrences(of: targetParagraph, with: "Inserted external paragraph.\r\n\r\n" + targetParagraph)
    try write(externallyChanged, to: longNote)
    let reopened = await session.openSearchHit(longHit, query: phrase)
    let freshOffset = (externallyChanged as NSString).range(of: targetParagraph).location
    try check(reopened && session.text == externallyChanged, "Opening the same note must reload an external edit")
    try check(session.searchReveal?.offset == freshOffset && freshOffset != expectedOffset, "Stale results must resolve a fresh paragraph offset")

    session.changeText(session.text + "\r\ninternalquartzmarker\r\n")
    try check(session.save(), "Internal note save should succeed")
    let savedHits = try await search(session.vaultSearch, "internalquartzmarker", expected: 1)
    try check(savedHits.first?.relativePath == "East/Long.md", "Saved body changes must become searchable")
    let conflictBase = session.text
    let draft = conflictBase + "\r\nunsavedlocaldraft\r\n"
    session.changeText(draft)
    let diskConflict = conflictBase + "\r\nexternalconflicttoken\r\n"
    try write(diskConflict, to: longNote)
    let conflictOpened = await session.openSearchHit(otherHit, query: phrase)
    try check(!conflictOpened && session.note == longNote && session.text == draft && session.isDirty, "Search navigation must preserve an unsaved conflicting draft")
    try check(try Data(contentsOf: longNote) == Data(diskConflict.utf8), "Conflicting external bytes must remain unchanged")
    try write(conflictBase, to: longNote)
    session.changeText(conflictBase)
    try check(!session.isDirty, "Fixture conflict recovery should restore its saved base")
    print("PASS: open-at-match, fresh same-note offsets, internal save/requery and conflict-safe navigation")

    let importSource = root.appendingPathComponent("Imported.md")
    try write("# Imported synthetic note\n\nimportquartzmarker\n", to: importSource)
    let importWarnings = await session.importURLs([importSource])
    try check(importWarnings.isEmpty, "Synthetic Markdown import should succeed")
    _ = try await search(session.vaultSearch, "importquartzmarker", expected: 1)

    let renamed = archive.appendingPathComponent("Renamed.md")
    try FileManager.default.moveItem(at: longNote, to: renamed)
    let movedOpened = await session.openSearchHit(longHit, query: phrase)
    try check(!movedOpened, "A stale moved path must fail cleanly")
    session.vaultSearch.refresh()
    let movedHits = try await search(session.vaultSearch, phrase, expected: 2)
    try check(Set(movedHits.map(\.relativePath)) == ["Archive/Renamed.md", "West/Other.md"], "Refresh must replace a moved result path")
    try FileManager.default.removeItem(at: otherNote)
    let deletedOpened = await session.openSearchHit(otherHit, query: phrase)
    try check(!deletedOpened, "A stale deleted result must fail cleanly")
    session.vaultSearch.refresh()
    let remaining = try await search(session.vaultSearch, phrase, expected: 1)
    try check(remaining.first?.relativePath == "Archive/Renamed.md", "Deleted notes must leave the index")
    print("PASS: import, external rename and deletion refresh, and stale-result recovery")

    session.vaultSearch.query = phrase
    session.vaultSearch.query = "internalquartzmarker"
    session.vaultSearch.query = "nomatchuniquefinalquery"
    try await wait("rapid final query") { !session.vaultSearch.isSearching && !session.vaultSearch.isIndexing }
    try check(session.vaultSearch.query == "nomatchuniquefinalquery" && session.vaultSearch.hits.isEmpty, "Earlier queries must not publish stale hits")
    session.vaultSearch.query = phrase
    session.vaultSearch.refresh(rebuild: true)
    session.openVault(secondVault)
    let switched = try await search(session.vaultSearch, "secondvaulttoken", expected: 1)
    try check(session.vault == secondVault && switched.first?.relativePath == "Second.md", "A new vault must own all displayed results")
    try check(session.vaultSearch.indexedCount == 1, "An old refresh must not publish its index count into a new vault")
    try await Task.sleep(for: .milliseconds(250))
    try check(session.vaultSearch.query == "secondvaulttoken" && session.vaultSearch.hits.map(\.relativePath) == ["Second.md"], "Cancelled old-vault work must stay discarded")
    print("PASS: rapid query and vault-switch generation guards")
    print("Vault search Swift integration checks passed using synthetic temporary vaults.")
  }

  private static func write(_ text: String, to url: URL) throws {
    try Data(text.utf8).write(to: url, options: .atomic)
  }

  private static func hashes(_ files: [URL]) throws -> [String: String] {
    try Dictionary(uniqueKeysWithValues: files.map {
      ($0.path, SHA256.hash(data: try Data(contentsOf: $0)).map { String(format: "%02x", $0) }.joined())
    })
  }

  private static func check(_ condition: Bool, _ message: String) throws {
    guard condition else { throw SearchCheckFailure(description: message) }
  }

  private static func require<T>(_ value: T?, _ message: String) throws -> T {
    guard let value else { throw SearchCheckFailure(description: message) }
    return value
  }

  @MainActor
  private static func search(_ model: VaultSearchModel, _ query: String, expected: Int) async throws -> [VaultSearchHit] {
    model.query = query
    try await wait("search for \(query)") {
      !model.isSearching && !model.isIndexing && model.hits.count == expected
    }
    try check(model.error == nil, "Search reported an error: \(model.error ?? "")")
    return model.hits
  }

  @MainActor
  private static func wait(_ description: String, until condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now.advanced(by: .seconds(12))
    while !condition() {
      guard ContinuousClock.now < deadline else {
        throw SearchCheckFailure(description: "Timed out waiting for " + description)
      }
      try await Task.sleep(for: .milliseconds(25))
    }
  }
}
