import CryptoKit
import Foundation

/// A manual, two-folder comparison. Without a common ancestor a missing file
/// may mean a deletion or an addition, so never apply a deletion to either side.
struct NotebookComparison: Sendable {
  enum Difference: String, Sendable {
    case current = "Here only", other = "Other only", both = "Two versions"
  }
  struct Change: Identifiable, Sendable {
    let path: String
    let difference: Difference
    let alternate: String?
    var id: String { path }
  }
  private struct Output: Sendable {
    let file: NotebookTransfer.Entry
    let path: String
  }
  let here: NotebookTransfer
  let there: NotebookTransfer
  let unchanged: Int
  let changes: [Change]
  private let incoming: [Output]
  var total: Int { here.files.count + incoming.count }

  private static func key(_ path: String) -> String {
    path.precomposedStringWithCanonicalMapping.lowercased()
  }

  private static func digest(_ file: NotebookTransfer.Entry, in plan: NotebookTransfer) throws -> SHA256.Digest {
    var hash = SHA256()
    try plan.stream(file) { hash.update(data: $0) }
    return hash.finalize()
  }

  init(_ current: URL, with other: URL) throws {
    let here = try NotebookTransfer.review(current)
    let there = try NotebookTransfer.review(other)
    guard here.source != there.source,
          !here.source.path.hasPrefix(there.source.path + "/"),
          !there.source.path.hasPrefix(here.source.path + "/") else { throw StorageIssue.nested }
    guard here.notes + there.notes > 0 else { throw StorageIssue.empty }

    var incoming = [Output](), changes = [Change](), same = 0
    var used = Set<String>(), local = [String: NotebookTransfer.Entry]()
    for entry in here.files {
      let name = Self.key(entry.path)
      // Do not flatten two distinct case-sensitive paths on an insensitive volume.
      guard used.insert(name).inserted else { throw StorageIssue.blocked }
      local[name] = entry
    }
    for entry in there.files { used.insert(Self.key(entry.path)) }
    for entry in there.files {
      try Task.checkCancellation()
      let name = Self.key(entry.path)
      var path = entry.path
      if let match = local.removeValue(forKey: name) {
        if match.stamp.size == entry.stamp.size,
           try Self.digest(match, in: here) == Self.digest(entry, in: there) {
          same += 1
          continue
        }
        let base = (path as NSString).deletingPathExtension
        var count = 1
        repeat {
          path = base + " (other" + (count == 1 ? "" : " \(count)") + ").md"
          count += 1
        } while !used.insert(Self.key(path)).inserted
        changes.append(Change(path: entry.path, difference: .both, alternate: path))
      } else {
        changes.append(Change(path: entry.path, difference: .other, alternate: nil))
      }
      incoming.append(Output(file: entry, path: path))
    }
    for entry in local.values {
      changes.append(Change(path: entry.path, difference: .current, alternate: nil))
    }
    self.here = here
    self.there = there
    self.unchanged = same
    self.incoming = incoming
    self.changes = changes.sorted {
      if ($0.alternate == nil) != ($1.alternate == nil) { return $0.alternate != nil }
      return $0.path < $1.path
    }
  }

  func combine(in parent: URL) throws -> URL {
    let stem = String(here.source.lastPathComponent.prefix(54)) + " – Combined"
    return try NotebookTransfer.publish(in: parent, stem: stem, excluding: [here.source, there.source]) { stage in
      for entry in here.files { try here.write(entry, as: entry.path, in: stage) }
      for entry in incoming { try there.write(entry.file, as: entry.path, in: stage) }
      // Check additions and removals too, including identical files we skipped.
      for plan in [here, there] {
        guard try NotebookTransfer.review(plan.source).files == plan.files
          else { throw StorageIssue.changed(plan.source.lastPathComponent) }
      }
    }
  }
}
