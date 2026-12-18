import Foundation

struct LibraryFolderBranch: Identifiable, Sendable {
  let folder: NoteFolder
  let children: [LibraryFolderBranch]?
  var id: URL { folder.url }
}

/// The catalogue owns the records. This index stores their locations, so a
/// saved page is immediately current in the sidebar, folders and recent list.
/// Construct the full index on the scanner's worker, never in a View body.
struct LibraryIndex: Sendable {
  private(set) var tree = [LibraryFolderBranch]()
  private(set) var folders = [String: [NoteFolder]]()
  private(set) var rootPosition = [URL: Int]()
  private(set) var pages = [String: [URL]]()
  private(set) var counts = [String: Int]()
  private(set) var tasks = ChecklistProgress()

  // New notes go at the front. Counting positions from the tail keeps
  // every existing position valid on insert, even in a very large vault.
  private var distanceFromEnd = [URL: Int]()
  private var count = 0

  init() {}

  init(_ catalog: VaultCatalog, root: URL) {
    let groups = Dictionary(grouping: catalog.folders) { $0.url.deletingLastPathComponent().path }
    folders = groups
    var positions = [URL: Int]()
    func branches(_ directory: URL, under inherited: Int?) -> [LibraryFolderBranch] {
      (groups[directory.path] ?? []).enumerated().map { position, folder in
        let rootIndex = inherited ?? position
        positions[folder.url] = rootIndex
        let children = branches(folder.url, under: rootIndex)
        return LibraryFolderBranch(folder: folder, children: children.isEmpty ? nil : children)
      }
    }
    tree = branches(root, under: nil)
    rootPosition = positions
    count = catalog.notes.count
    distanceFromEnd.reserveCapacity(count)
    for (index, note) in catalog.notes.enumerated() {
      distanceFromEnd[note.url] = count - 1 - index
      let folder = note.url.deletingLastPathComponent().path
      pages[folder, default: []].append(note.url)
      tasks.add(note.tasks)
    }
    counts = pages.mapValues(\.count)
  }

  func position(of url: URL) -> Int? { distanceFromEnd[url].map { count - 1 - $0 } }

  mutating func prepend(_ page: NoteFile) {
    distanceFromEnd[page.url] = count
    count += 1
    let folder = page.url.deletingLastPathComponent().path
    pages[folder, default: []].insert(page.url, at: 0)
    counts[folder, default: 0] += 1
    tasks.add(page.tasks)
  }

  mutating func update(from old: NoteFile, to new: NoteFile) {
    tasks.done += new.tasks.done - old.tasks.done
    tasks.total += new.tasks.total - old.tasks.total
  }

  mutating func remove(_ page: NoteFile) {
    guard let removed = distanceFromEnd.removeValue(forKey: page.url) else { return }
    count -= 1
    // Only entries nearer the front shift. No file reads or path
    // normalization are necessary to adjust the remaining positions.
    if removed < count {
      distanceFromEnd = distanceFromEnd.mapValues { $0 > removed ? $0 - 1 : $0 }
    }
    let folder = page.url.deletingLastPathComponent().path
    pages[folder]?.removeAll { $0 == page.url }
    if let remaining = pages[folder]?.count, remaining > 0 {
      counts[folder] = remaining
    } else {
      counts[folder] = nil
      pages[folder] = nil
    }
    tasks.done -= page.tasks.done
    tasks.total -= page.tasks.total
  }
}
