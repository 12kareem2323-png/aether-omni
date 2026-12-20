import Darwin
import Foundation
import ImageIO
import SwiftUI
import VelinLinked

/// A PNG with an Aether filename is still just an ordinary image until its
/// sibling is found. Do no disk work while evaluating the SwiftUI view tree.
struct MobileSketch: Equatable, Sendable {
  let image: PageImageReference
  let preview: URL
  let strokes: URL
  let previewStamp: CatalogFileStamp
  let strokeStamp: CatalogFileStamp

  static func recognizes(_ source: PageImageReference) -> Bool {
    let prefix = "_assets/sketch-"
    let path = source.path
    guard path.hasPrefix(prefix), path.hasSuffix(".png"), path.utf8.count == prefix.utf8.count + 40 else { return false }
    return UUID(uuidString: String(path.dropFirst(prefix.count).dropLast(4))) != nil
  }

  init?(_ source: PageImageReference) {
    guard Self.recognizes(source),
          let png = NoteFiles.localAttachment(source.path, beside: source.note, in: source.vault),
          let ink = NoteFiles.localAttachment(String(source.path.dropLast(4)) + ".drawing",
                                              beside: source.note, in: source.vault),
          let first = CatalogFileStamp(png), first.size > 0,
          let second = CatalogFileStamp(ink), second.size > 0 else { return nil }
    image = source
    preview = png
    strokes = ink
    previewStamp = first
    strokeStamp = second
  }
}

/// Keep even very large drawings away from the main thread. Load just the
/// paper metadata and one PencilKit document at a time, only by explicit request.
actor MobileInkReader {
  static let shared = MobileInkReader()

  private struct OversizedInk: LocalizedError {
    var errorDescription: String? { "The pen drawing exceeds the 32 MB limit. Its preview is still available." }
  }

  struct Copy: Sendable {
    let file: URL
    let stamp: CatalogFileStamp
    let token: String
  }

  func find(_ image: PageImageReference) -> MobileSketch? {
    Task.isCancelled ? nil : MobileSketch(image)
  }

  func prepare(_ sketch: MobileSketch) throws -> Data {
    try Task.checkCancellation()
    guard MobileSketch(sketch.image) == sketch else { throw NoteFileError.changed }
    let limit = 32 * 1024 * 1024
    guard sketch.strokeStamp.size <= limit else { throw OversizedInk() }
    let fd = Darwin.open(sketch.strokes.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else { throw NoteFileError.changed }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var info = stat()
    guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
          info.st_dev == sketch.strokeStamp.device, info.st_ino == sketch.strokeStamp.inode,
          let data = try handle.read(upToCount: limit + 1), data.count == sketch.strokeStamp.size
    else { throw NoteFileError.changed }
    let style = paper(sketch.preview)
    guard MobileSketch(sketch.image) == sketch else { throw NoteFileError.changed }
    let title = sketch.image.note.deletingPathExtension().lastPathComponent + " · Sketch"
    return try VelinLinked.pencilBoard(from: data, title: title, paper: style)
  }

  private func paper(_ url: URL) -> VelinLinked.Paper {
    guard let image = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
          let properties = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
          let png = properties[kCGImagePropertyPNGDictionary] as? [CFString: Any],
          let label = png[kCGImagePropertyPNGDescription] as? String else { return .blank }
    switch label {
    case "Aether paper Dots": return .dots
    case "Aether paper Grid": return .grid
    case "Aether paper Ruled": return .lines
    default: return .blank
    }
  }

  func persist(_ data: Data, for sketch: MobileSketch) throws -> Copy {
    try Task.checkCancellation()
    guard MobileSketch(sketch.image) == sketch else { throw NoteFileError.changed }
    return try VelinBoardLink.saveCopy(data, in: sketch.image.vault, beside: sketch.image.note)
  }

  // A cancelled insertion may clean up only the exact, newly created file.
  func discard(_ copy: Copy, in vault: URL) {
    guard (try? NoteFiles.validate(copy.file, in: vault)) != nil,
          CatalogFileStamp(copy.file) == copy.stamp else { return }
    try? FileManager.default.removeItem(at: copy.file)
  }
}

struct MobileSketchAction: View {
  let source: PageImageReference
  let revision: UInt64
  let session: NotesSession
  let insert: (String) -> Bool
  @State private var asset: MobileSketch?
  @State private var request: UInt64?

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      if let asset {
        Button {
          request = session.textRevision
        } label: {
          HStack(spacing: 6) {
            if request != nil { ProgressView().controlSize(.small) }
            else { Image(systemName: "pencil.and.scribble") }
            Text(request == nil ? "Make editable whiteboard" : "Converting pen strokes…")
          }
        }
        .disabled(request != nil)
        .buttonStyle(.link)
        .help("Insert a separate Velin board below this sketch. Brushes may look different. The original stays here.")
        .accessibilityIdentifier("sketch.makeBoard")
        .task(id: request) {
          guard let version = request else { return }
          defer { request = nil }
          do {
            let reader = MobileInkReader.shared
            let board = try await reader.prepare(asset)
            try Task.checkCancellation()
            guard session.note == source.note, session.textRevision == version else { throw NoteFileError.changed }
            let copy = try await reader.persist(board, for: asset)
            guard !Task.isCancelled, session.note == source.note, session.textRevision == version else {
              await reader.discard(copy, in: source.vault)
              throw NoteFileError.changed
            }
            if !insert(copy.token) { await reader.discard(copy, in: source.vault) }
          } catch {
            if !Task.isCancelled, session.note == source.note { session.error = error.localizedDescription }
          }
        }
      }
    }
    .task(id: revision) {
      let found = await MobileInkReader.shared.find(source)
      if !Task.isCancelled { asset = found }
    }
  }
}
