import AppKit
import Darwin
import SwiftUI

/// The transaction order matters. A crash before the move leaves the note in
/// place. After the move the complete note and its recovery instructions coexist.
enum VaultBin {
  struct Receipt: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let title: String
    let components: [String]
    let deleted: Date
    let starred: Bool
    var originalPath: String { components.joined(separator: "/") }
  }

  enum Problem: LocalizedError {
    case unsafe, collision, missingFolder
    var errorDescription: String? {
      switch self {
      case .unsafe: "The original note location could not be verified."
      case .collision: "A note already uses this name. Rename that note first, or reveal the deleted file in Finder."
      case .missingFolder: "The original folder is missing. Recreate it or reveal the deleted file in Finder."
      }
    }
  }

  static func root(_ vault: URL) -> URL {
    vault.appendingPathComponent(".aether/Recently Deleted", isDirectory: true)
  }

  static func file(_ receipt: Receipt, in vault: URL) -> URL {
    root(vault).appendingPathComponent(receipt.id.uuidString, isDirectory: true).appendingPathComponent("note.md")
  }

  static func destination(_ receipt: Receipt, in vault: URL) throws -> URL {
    guard !receipt.components.isEmpty, receipt.components.allSatisfy({
      !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("/") && !$0.contains("\0")
    }) else { throw Problem.unsafe }
    let url = vault.appendingPathComponent(receipt.originalPath)
    guard url.pathExtension.lowercased() == "md",
      url.pathComponents == vault.pathComponents + receipt.components else { throw Problem.unsafe }
    try NoteFiles.validate(url, in: vault)
    return url
  }

  private static func receipt(at folder: URL, vault: URL) throws -> Receipt {
    let url = folder.appendingPathComponent("receipt.json")
    try NoteFiles.validate(url, in: vault)
    guard let stamp = CatalogFileStamp(url), stamp.size <= 32_768 else { throw Problem.unsafe }
    let row = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: url))
    guard row.id.uuidString == folder.lastPathComponent else { throw Problem.unsafe }
    let source = file(row, in: vault)
    try NoteFiles.validate(source, in: vault)
    guard CatalogFileStamp(source) != nil else { throw Problem.unsafe }
    return row
  }

  static func list(in vault: URL) throws -> [Receipt] {
    let directory = root(vault)
    try NoteFiles.validate(directory, in: vault)
    guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
    return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
      .filter { UUID(uuidString: $0.lastPathComponent) != nil }
      .compactMap { try? receipt(at: $0, vault: vault) }
      .sorted { $0.deleted > $1.deleted }
  }

  private static func move(_ source: URL, to target: URL, in vault: URL, expected: Data) throws {
    var problem: NSError?, failure: Error?
    NSFileCoordinator(filePresenter: nil).coordinate(
      writingItemAt: source, options: .forMoving, writingItemAt: target, options: [],
      error: &problem
    ) { from, to in
      do {
        try NoteFiles.validate(to, in: vault)
        guard try NoteFiles.read(from, in: vault).1 == expected else { throw NoteFileError.changed }
        // macOS moveItem can fall back to copy and unlink across volumes.
        // The vault bin must always be on the same volume and never overwrite.
        guard renamex_np(from.path, to.path, UInt32(RENAME_EXCL)) == 0 else {
          let code = errno
          if code == EEXIST { throw Problem.collision }
          throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
      } catch { failure = error }
    }
    if let failure { throw failure }
    if let problem { throw problem }
  }

  static func store(_ page: NoteFile, in vault: URL, expected: Data, starred: Bool) throws -> Receipt {
    try NoteFiles.validate(page.url, in: vault)
    let path = Array(page.url.pathComponents.dropFirst(vault.pathComponents.count))
    let row = Receipt(id: UUID(), title: String(page.title.prefix(200)), components: path, deleted: .now, starred: starred)
    guard try destination(row, in: vault).path == page.url.path else { throw Problem.unsafe }
    let target = file(row, in: vault), folder = target.deletingLastPathComponent()
    try NoteFiles.validate(target, in: vault)
    try FileManager.default.createDirectory(at: root(vault), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    try NoteFiles.validate(folder, in: vault)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
      attributes: [.posixPermissions: 0o700])
    let metadata = folder.appendingPathComponent("receipt.json")
    try JSONEncoder().encode(row).write(to: metadata, options: .withoutOverwriting)
    do { try move(page.url, to: target, in: vault, expected: expected) }
    catch {
      // Clean up only our manifest if the move did not happen. Never delete a note.
      if CatalogFileStamp(target) == nil { unlink(metadata.path); rmdir(folder.path) }
      throw error
    }
    return row
  }

  static func restore(_ row: Receipt, in vault: URL) throws -> URL {
    let source = file(row, in: vault), folder = source.deletingLastPathComponent()
    guard try receipt(at: folder, vault: vault) == row else { throw Problem.unsafe }
    let target = try destination(row, in: vault)
    guard (try? target.deletingLastPathComponent().resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    else { throw Problem.missingFolder }
    let expected = try NoteFiles.read(source, in: vault).1
    try move(source, to: target, in: vault, expected: expected)
    // Never recurse into a recovery directory. Other files may have been placed here.
    unlink(folder.appendingPathComponent("receipt.json").path)
    rmdir(folder.path)
    return target
  }
}

struct RecentlyDeletedView: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var entries: [VaultBin.Receipt] = []
  @State private var issue: String?
  @State private var loading = true

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Recently Deleted", systemImage: "trash").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Text("Restoring a note puts the Markdown file back in its original folder. Attachments and recordings stay in place.")
        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      Divider()
      if loading { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
      else if entries.isEmpty {
        ContentUnavailableView("No deleted notes", systemImage: "trash")
      } else {
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(entries) { row in
              HStack(spacing: 12) {
                Image(systemName: "doc.text").font(.title2).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                  Text(row.title).font(.headline).lineLimit(1)
                  Text(row.originalPath).font(.caption).lineLimit(1).truncationMode(.middle)
                  Text(row.deleted, style: .relative).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Show in Finder", systemImage: "folder") {
                  if let vault = session.vault {
                    let file = VaultBin.file(row, in: vault)
                    guard (try? NoteFiles.validate(file, in: vault)) != nil else { return }
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                  }
                }.labelStyle(.iconOnly).buttonStyle(.borderless)
                Button("Restore") {
                  do {
                    try session.restoreNote(row, open: false)
                    withAnimation(reduced ? nil : .snappy(duration: 0.24)) { entries.removeAll { $0.id == row.id } }
                    issue = nil
                  } catch { issue = error.localizedDescription }
                }.accessibilityLabel("Restore \(row.title)")
              }.padding(.vertical, 5)
              Divider()
            }
          }.padding(.trailing, 8)
        }
      }
      if let issue { Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
    }
    .padding(22).frame(width: 500, height: 395)
    .task(id: session.vault) {
      guard let vault = session.vault else { return }
      do { entries = try await Task.detached { try VaultBin.list(in: vault) }.value }
      catch { issue = error.localizedDescription }
      loading = false
    }
  }
}

struct TrashNoteButton: View {
  @ObservedObject var session: NotesSession
  let url: URL
  @Environment(\.accessibilityReduceMotion) private var reduced

  var body: some View {
    Button("Move to Recently Deleted", systemImage: "trash", role: .destructive) {
      withAnimation(reduced ? nil : .spring(duration: 0.3, bounce: 0.1)) { session.trashNote(url) }
    }
  }
}

struct DeletionToast: View {
  @ObservedObject var session: NotesSession
  let row: VaultBin.Receipt
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
  @State private var hovering = false
  private func hide() {
    guard session.undoDeletion?.id == row.id else { return }
    withAnimation(reduced ? nil : .easeOut(duration: 0.16)) { session.undoDeletion = nil }
  }

  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: "trash").foregroundStyle(.secondary)
      Text("Moved “\(row.title)” to Recently Deleted").lineLimit(1).truncationMode(.middle)
      Button("Undo") {
        do { try session.restoreNote(row, open: true) }
        catch { session.error = error.localizedDescription }
      }.buttonStyle(.borderedProminent)
      Button("Dismiss", systemImage: "xmark") { hide() }
        .labelStyle(.iconOnly).buttonStyle(.borderless)
    }.padding(11).workspaceGlass(radius: 18).padding(10)
      .onHover { hovering = $0 }
      .task(id: hovering) {
        guard !hovering && !voiceOver else { return }
        do { try await Task.sleep(for: .seconds(12)) } catch { return }
        hide()
      }
  }
}
