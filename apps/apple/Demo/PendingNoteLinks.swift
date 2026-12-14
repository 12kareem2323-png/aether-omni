import CryptoKit
import Foundation

/// A small, local receipt for a saved note still waiting for comparison.
/// The receipt contains no path, topic, transcript, vector or note text.
/// Only a page that still has the same bytes and file identity is eligible.
@MainActor
struct PendingNoteLinks {
  struct Receipt: Codable, Equatable, Sendable {
    let id: UUID
    let time: Date
    let vault: Data
    let page: Data
    let revision: Data
    let afterClass: Bool
  }

  struct Candidate: Sendable {
    let page: URL
    let receipt: Receipt
  }

  private let preferences: UserDefaults
  private let key = "AetherNotes.pendingConnections.v1"
  init(_ preferences: UserDefaults = .standard) { self.preferences = preferences }

  private nonisolated static func digest(_ text: String) -> Data { Data(SHA256.hash(data: Data(text.utf8))) }

  private nonisolated static func revision(_ note: NoteFile, bytes: Data) -> Data? {
    func stamp(_ item: CatalogFileStamp) -> String {
      "\(item.device):\(item.inode):\(item.size):\(item.changedSeconds):\(item.changedNanos):\(item.modifiedSeconds):\(item.modifiedNanos)"
    }
    guard let file = note.catalogStamp, file.size == bytes.count else { return nil }
    let classes = Set(note.classPassages.map { $0.session.uuidString + ":" + stamp($0.stamp) }).sorted()
    var hash = SHA256()
    hash.update(data: Data(([stamp(file)] + classes).joined(separator: "/").utf8))
    hash.update(data: bytes)
    return Data(hash.finalize())
  }

  private var records: [Receipt] {
    get {
      guard let data = preferences.data(forKey: key), data.count < 32_768,
            let history = try? JSONDecoder().decode([Receipt].self, from: data) else { return [] }
      return history.filter { $0.time > Date.now.addingTimeInterval(-86_400) }
    }
    nonmutating set {
      if newValue.isEmpty { clear() }
      else if let data = try? JSONEncoder().encode(Array(newValue.suffix(12))) { preferences.set(data, forKey: key) }
    }
  }

  func clear() { preferences.removeObject(forKey: key) }
  func pending(in vault: URL) -> [Receipt] {
    let id = Self.digest(vault.path)
    return records.filter { $0.vault == id }
  }

  func save(_ note: NoteFile, in vault: URL, bytes: Data, afterClass: Bool) -> Receipt? {
    guard let digest = Self.revision(note, bytes: bytes) else { return nil }
    let page = Self.digest(note.url.path)
    let receipt = Receipt(id: UUID(), time: .now, vault: Self.digest(vault.path), page: page,
                          revision: digest, afterClass: afterClass)
    records = records.filter { $0.page != page } + [receipt]
    return receipt
  }

  func remove(_ page: URL) {
    let digest = Self.digest(page.path)
    records = records.filter { $0.page != digest }
  }

  func finish(_ ticket: Receipt) {
    // A cancelled, older edit must never consume the receipt for a new edit.
    records = records.filter { $0.id != ticket.id }
  }

  nonisolated static func candidates(for receipts: [Receipt], in notes: [NoteFile]) -> [Candidate] {
    guard !receipts.isEmpty else { return [] }
    var byDigest = Dictionary(receipts.map { ($0.page, $0) }, uniquingKeysWith: { _, last in last })
    var matches = [Candidate]()
    for note in notes {
      if Task.isCancelled || byDigest.isEmpty { break }
      if let receipt = byDigest.removeValue(forKey: digest(note.url.path)) {
        matches.append(Candidate(page: note.url, receipt: receipt))
      }
    }
    return matches
  }

  nonisolated static func read(_ page: NoteFile, receipt: Receipt, vault: URL) -> (String, Data)? {
    guard receipt.vault == digest(vault.path), receipt.page == digest(page.url.path),
          let stamp = page.catalogStamp, stamp.size <= 180_004, CatalogFileStamp(page.url) == stamp,
          page.classPassages.allSatisfy({ $0.isCurrent(note: page.url) }),
          let pair = try? NoteFiles.read(page.url, in: vault),
          CatalogFileStamp(page.url) == stamp, revision(page, bytes: pair.1) == receipt.revision else { return nil }
    return pair
  }
}
