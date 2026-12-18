import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Parsing a row performs no file I/O. Resolve the URL again on each load,
/// including cache hits, so a replaced file or symlink cannot reuse old pixels.
struct PageImageReference: Hashable, Sendable {
  let path: String
  let note: URL
  let vault: URL
  let label: String

  init?(_ line: String, note: URL, vault: URL?) {
    guard line.hasPrefix("!["), let vault,
          let match = line.firstMatch(of: /^!\[([^\]]*)\]\((.+)\)$/) else { return nil }
    let raw = String(match.output.2).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
    guard let url = URLComponents(string: raw), url.scheme == nil, url.host == nil,
          !url.path.isEmpty, !url.path.hasPrefix("/"), !url.path.utf8.contains(0),
          let type = UTType(filenameExtension: (url.path as NSString).pathExtension),
          type.conforms(to: .image) else { return nil }
    self.path = url.path
    self.note = note
    self.vault = vault
    let name = String(match.output.1)
    label = name.isEmpty ? (url.path as NSString).lastPathComponent : name
  }
}

/// One decoder bounds concurrent work during a fast scroll. This cache holds
/// only reduced previews. Closing or leaving a row releases its view's copy.
actor PageImages {
  static let shared = PageImages()
  static let limit = 20_000_000
  static let maximumSide = 1600

  enum Preview: Sendable {
    case raster(CGImage)
    case svg(Data)
    var cost: Int {
      switch self {
      case .raster(let image): image.bytesPerRow * image.height
      case .svg(let data): data.count
      }
    }
  }

  private struct Entry {
    let file: CatalogFileStamp
    let preview: Preview
    var lastUse: UInt64
  }

  private var previews: [URL: Entry] = [:]
  private var sequence: UInt64 = 0
  private let budget: Int
  private(set) var residentBytes = 0
  init(budget: Int = 32 * 1024 * 1024) { self.budget = max(0, budget) }

  func load(_ source: PageImageReference) -> Preview? {
    guard !Task.isCancelled,
          let url = NoteFiles.localAttachment(source.path, beside: source.note, in: source.vault),
          let stamp = CatalogFileStamp(url), stamp.size > 0, stamp.size <= Self.limit else { return nil }
    sequence &+= 1
    if let prior = previews[url] {
      if prior.file == stamp {
        previews[url]?.lastUse = sequence
        return prior.preview
      }
      evict(url)
    }
    guard let result = autoreleasepool(invoking: { Self.decode(url) }),
          !Task.isCancelled, CatalogFileStamp(url) == stamp else { return nil }
    if result.cost <= budget {
      while residentBytes + result.cost > budget || previews.count >= 40 {
        guard let oldest = previews.min(by: { $0.value.lastUse < $1.value.lastUse })?.key else { break }
        evict(oldest)
      }
      previews[url] = Entry(file: stamp, preview: result, lastUse: sequence)
      residentBytes += result.cost
    }
    return result
  }

  private func evict(_ url: URL) {
    if let old = previews.removeValue(forKey: url) { residentBytes -= old.preview.cost }
  }

  private static func decode(_ url: URL) -> Preview? {
    // Avoid following a last-component symlink even if an external editor
    // replaces the path between validation and open.
    let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
    guard descriptor >= 0 else { return nil }
    let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    defer { try? input.close() }
    var info = stat()
    guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
          let data = try? input.read(upToCount: limit + 1), data.count <= limit,
          !Task.isCancelled else { return nil }
    if url.pathExtension.lowercased() == "svg" { return .svg(data) }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maximumSide,
      kCGImageSourceShouldCacheImmediately: true
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
          max(image.width, image.height) <= maximumSide else { return nil }
    return .raster(image)
  }
}

struct PageImage: View {
  let source: PageImageReference
  let revision: UInt64
  @State private var image: NSImage?
  @State private var unavailable = false

  var body: some View {
    Group {
      if let image {
        Image(nsImage: image).resizable().scaledToFit()
          .frame(maxHeight: 350).clipShape(RoundedRectangle(cornerRadius: 7))
          .accessibilityLabel(source.label)
      } else if unavailable {
        Label("Image unavailable · \(source.label)", systemImage: "photo.badge.exclamationmark")
          .font(.callout).foregroundStyle(.secondary)
      } else {
        RoundedRectangle(cornerRadius: 7).fill(.quaternary.opacity(0.25))
          .frame(height: 160)
          .overlay { Label(source.label, systemImage: "photo").foregroundStyle(.secondary) }
      }
    }
    .task(id: revision, priority: .utility) {
      let preview = await PageImages.shared.load(source)
      guard !Task.isCancelled else { return }
      switch preview {
      case .raster(let bitmap): image = NSImage(cgImage: bitmap, size: .zero)
      case .svg(let bytes): image = NSImage(data: bytes)
      case nil: image = nil
      }
      unavailable = image == nil
    }
    .onDisappear { image = nil }
  }
}
