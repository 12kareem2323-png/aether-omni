import Darwin
import Foundation

/// Drive providers stay in charge of authentication and file transfer. Aether
/// only works with a folder the student picked in Finder, never an entire drive.
enum StorageProvider: String, Identifiable, Codable, CaseIterable, Sendable {
  case iCloud = "iCloud Drive", google = "Google Drive", oneDrive = "OneDrive"
  case dropbox = "Dropbox", other = "Other folder"
  var id: String { rawValue }
  var symbol: String {
    switch self {
    case .iCloud: "icloud.fill"
    case .google: "triangle.fill"
    case .oneDrive: "cloud.fill"
    case .dropbox: "shippingbox.fill"
    case .other: "folder.fill"
    }
  }
  var help: URL? {
    switch self {
    case .iCloud: URL(string: "https://support.apple.com/guide/mac-help/store-files-in-icloud-drive-mchle5a61431/mac")
    case .google: URL(string: "https://www.google.com/drive/download/")
    case .oneDrive: URL(string: "https://www.microsoft.com/microsoft-365/onedrive/download")
    case .dropbox: URL(string: "https://www.dropbox.com/install")
    case .other: nil
    }
  }

  struct Location: Identifiable, Sendable {
    let provider: StorageProvider
    let folder: URL
    var id: String { folder.path }
  }

  static func locations(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [Location] {
    let fm = FileManager.default
    let library = home.appendingPathComponent("Library", isDirectory: true)
    var roots: [Location] = []
    func add(_ provider: Self, _ url: URL) {
      var isFolder: ObjCBool = false
      guard fm.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else { return }
      let canonical = NoteFiles.canonical(url)
      guard !roots.contains(where: { $0.folder.path == canonical.path }) else { return }
      roots.append(Location(provider: provider, folder: canonical))
    }
    add(.iCloud, library.appendingPathComponent("Mobile Documents/com~apple~CloudDocs", isDirectory: true))
    let cloud = library.appendingPathComponent("CloudStorage", isDirectory: true)
    let folders = (try? fm.contentsOfDirectory(at: cloud, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
    for url in folders.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
      let name = url.lastPathComponent.lowercased().replacingOccurrences(of: " ", with: "")
      if name.hasPrefix("googledrive") { add(.google, url) }
      else if name.hasPrefix("onedrive") { add(.oneDrive, url) }
      else if name.hasPrefix("dropbox") { add(.dropbox, url) }
      else { add(.other, url) }
    }
    for (name, type) in [("Dropbox", Self.dropbox), ("Google Drive", .google), ("OneDrive", .oneDrive)] {
      add(type, home.appendingPathComponent(name, isDirectory: true))
    }
    return roots
  }

  static func source(of folder: URL, in locations: [Location]) -> Self {
    let path = NoteFiles.canonical(folder).path
    return locations.first { path == $0.folder.path || path.hasPrefix($0.folder.path + "/") }?.provider ?? .other
  }
}

struct LinkedNotebook: Identifiable, Codable, Sendable {
  let path: String
  let title: String
  let provider: StorageProvider
  let bookmark: Data?
  var id: String { path }

  init(_ url: URL, provider: StorageProvider) {
    let root = NoteFiles.canonical(url)
    self.path = root.path
    self.title = root.lastPathComponent
    self.provider = provider
    self.bookmark = try? root.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
  }

  func resolve() throws -> URL {
    if let bookmark {
      var stale = false
      // Never reconnect a disconnected drive or trigger a sign-in dialog on launch.
      if let folder = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                               relativeTo: nil, bookmarkDataIsStale: &stale),
         (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
        return NoteFiles.canonical(folder)
      }
      // A same-named replacement folder may be a different person's drive.
      throw StorageIssue.unavailable
    }
    let folder = URL(fileURLWithPath: path, isDirectory: true)
    guard (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
      throw StorageIssue.unavailable
    }
    return NoteFiles.canonical(folder)
  }

  static let preference = "AetherNotes.linkedNotebooks"
  static func all(in defaults: UserDefaults = .standard) -> [Self] {
    guard let data = defaults.data(forKey: preference) else { return [] }
    return (try? JSONDecoder().decode([Self].self, from: data)) ?? []
  }

  static func save(_ items: [Self], in defaults: UserDefaults = .standard) throws {
    var seen = Set<String>()
    let records = items.filter { seen.insert($0.path).inserted }
    defaults.set(try JSONEncoder().encode(records), forKey: preference)
  }
}

enum StorageIssue: LocalizedError {
  case root, unavailable, placeholder(String), nested, empty, changed(String), busy, blocked, mismatch, unfinished
  var errorDescription: String? {
    switch self {
    case .root: "Pick or create a folder for your notes inside the drive. Keep unrelated files outside it."
    case .unavailable: "This folder is unavailable. Check the desktop sync app or choose the folder again in Finder."
    case let .placeholder(name): "“\(name)” is online only. In Finder, choose Keep Downloaded or Make Available Offline for the folder and try again."
    case .nested: "Choose a destination outside this notebook."
    case .empty: "There are no Markdown notes to copy yet. You can still link an empty folder."
    case let .changed(name): "“\(name)” changed during the copy. Your original is untouched. Try again."
    case .busy: "Finish recording, dictating or transcribing before switching notebooks."
    case .blocked: "Choose a readable, writable folder with ordinary local files."
    case .mismatch: "The folder is outside that account. Choose a folder in the selected drive or use Other folder."
    case .unfinished: "The operation stopped before the folder was ready. Check that the provider is running and has space."
    }
  }
}

struct NotebookTransfer: Sendable {
  struct Entry: Sendable, Equatable {
    let path: String
    let stamp: CatalogFileStamp
    let asset: Bool
  }
  let source: URL
  var notes: Int
  var files: [Entry]
  var bytes: Int64 { files.reduce(0) { $0 + $1.stamp.size } }

  /// Only local Finder paths can be reviewed. Never treat an address pasted
  /// into the path field as permission to mount a server or follow a web link.
  static func localPath(_ value: String) -> URL? {
    let path = value.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !path.contains("\0"), !path.contains(where: \.isNewline) else { return nil }
    if path.hasPrefix("/") || path.hasPrefix("~/") {
      guard !path.hasPrefix("//") else { return nil }
      return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true).standardized
    }
    guard let url = URL(string: path), url.isFileURL,
          url.host == nil || url.host == "" || url.host == "localhost",
          url.user == nil, url.password == nil, url.port == nil,
          url.query == nil, url.fragment == nil,
          url.path.hasPrefix("/"), !url.path.hasPrefix("//"), !url.path.contains("\0") else { return nil }
    return URL(fileURLWithPath: url.path, isDirectory: true).standardized
  }

  static func checkFolder(_ folder: URL, locations: [StorageProvider.Location], destination: Bool = false) throws -> URL {
    guard folder.isFileURL, folder.host == nil || folder.host == "" || folder.host == "localhost" else { throw StorageIssue.unavailable }
    let root = NoteFiles.canonical(folder)
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser
    let protected = ["/", "/Users", "/Volumes", home.path, home.appendingPathComponent("Library").path,
      home.appendingPathComponent("Library/CloudStorage").path, home.appendingPathComponent("Library/Mobile Documents").path]
    guard !protected.contains(root.path) else { throw StorageIssue.root }
    if !destination {
      guard !locations.contains(where: { $0.folder.path == root.path }) else { throw StorageIssue.root }
      if locations.contains(where: { $0.provider == .google && root.deletingLastPathComponent().path == $0.folder.path }),
         ["my drive", "shared drives"].contains(root.lastPathComponent.lowercased()) {
        throw StorageIssue.root
      }
    }
    let info = try root.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isReadableKey, .isWritableKey])
    guard info.isDirectory == true, info.isPackage != true, info.isReadable == true, info.isWritable == true else {
      throw StorageIssue.blocked
    }
    try requireLocal(root)
    return root
  }

  static func requireLocal(_ url: URL) throws {
    var info = stat()
    guard lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) != S_IFLNK else { throw StorageIssue.unavailable }
    if info.st_flags & UInt32(SF_DATALESS) != 0 || url.lastPathComponent.hasSuffix(".icloud") {
      throw StorageIssue.placeholder(url.lastPathComponent)
    }
  }

  /// One-time copy of Markdown, optional ordinary assets and boards. Never
  /// include a search index, Git directory, recordings, sidecars or trash.
  static func review(_ root: URL, assets: Bool = false) throws -> Self {
    let source = NoteFiles.canonical(root)
    let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .isPackageKey]
    var error: Error?
    guard let enumerator = FileManager.default.enumerator(at: source, includingPropertiesForKeys: keys,
      options: [.skipsPackageDescendants], errorHandler: { _, issue in error = issue; return false }) else {
      throw StorageIssue.unavailable
    }
    var files = [Entry](), notes = 0
    let media = Set(["png", "jpg", "jpeg", "webp", "gif", "heic", "svg", "pdf", "engboard", "canvas", "ink", "pencil"])
    for case let url as URL in enumerator {
      try Task.checkCancellation()
      let name = url.lastPathComponent
      let ext = url.pathExtension.lowercased()
      if name.hasPrefix(".") || ext == "assets" {
        enumerator.skipDescendants()
        if name.hasSuffix(".md.icloud") { throw StorageIssue.placeholder(name) }
        continue
      }
      let meta = try url.resourceValues(forKeys: Set(keys))
      if meta.isSymbolicLink == true || meta.isPackage == true || (!assets && name == "_assets") {
        enumerator.skipDescendants()
        continue
      }
      if meta.isDirectory == true { try requireLocal(url); continue }
      guard meta.isRegularFile == true else { continue }
      let path = url.pathComponents.dropFirst(source.pathComponents.count).joined(separator: "/")
      let asset = path.split(separator: "/").contains("_assets")
      guard (ext == "md" && !asset) || (assets && ((asset && media.contains(ext)) || ext == "canvas")) else { continue }
      try requireLocal(url)
      guard let stamp = CatalogFileStamp(url) else { throw StorageIssue.changed(name) }
      if ext == "md" { notes += 1 }
      files.append(Entry(path: path, stamp: stamp, asset: ext != "md"))
    }
    if let error { throw error }
    return Self(source: source, notes: notes, files: files.sorted { $0.path < $1.path })
  }

  /// Stream through a checked file descriptor. A review is invalid if Finder
  /// replaces the file, a symlink appears or the bytes change during a read.
  func stream(_ entry: Entry, consume: (Data) throws -> Void) throws {
    let src = source.appendingPathComponent(entry.path)
    try Task.checkCancellation()
    guard NoteFiles.canonical(src).path == src.path, CatalogFileStamp(src) == entry.stamp
      else { throw StorageIssue.changed(entry.path) }
    try Self.requireLocal(src)
    let fd = open(src.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else { throw StorageIssue.changed(entry.path) }
    let input = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? input.close() }
    var stat = stat()
    guard fstat(fd, &stat) == 0, (stat.st_mode & S_IFMT) == S_IFREG,
          stat.st_dev == entry.stamp.device && stat.st_ino == entry.stamp.inode else {
      throw StorageIssue.changed(entry.path)
    }
    var length: Int64 = 0
    while let chunk = try input.read(upToCount: 256 * 1024), !chunk.isEmpty {
      try Task.checkCancellation()
      length += Int64(chunk.count)
      guard length <= entry.stamp.size else { throw StorageIssue.changed(entry.path) }
      try consume(chunk)
    }
    guard length == entry.stamp.size, CatalogFileStamp(src) == entry.stamp else {
      throw StorageIssue.changed(entry.path)
    }
  }

  func write(_ entry: Entry, as path: String, in stage: URL) throws {
    let dst = stage.appendingPathComponent(path)
    guard dst.standardized.path.hasPrefix(stage.path + "/") else { throw StorageIssue.blocked }
    try FileManager.default.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard NoteFiles.canonical(dst.deletingLastPathComponent()).path == dst.deletingLastPathComponent().path
      else { throw StorageIssue.blocked }
    let out = open(dst.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    guard out >= 0 else { throw StorageIssue.unfinished }
    let output = FileHandle(fileDescriptor: out, closeOnDealloc: true)
    defer { try? output.close() }
    try stream(entry) { try output.write(contentsOf: $0) }
    try output.synchronize()
    try output.close()
  }

  /// Both single copies and combined copies publish a fresh folder. Never
  /// replace an existing path, even if it appears after the review.
  static func publish(in parent: URL, stem: String, excluding sources: [URL],
                      populate: (URL) throws -> Void) throws -> URL {
    let root = NoteFiles.canonical(parent)
    guard !sources.contains(where: { root.path == $0.path || root.path.hasPrefix($0.path + "/") })
      else { throw StorageIssue.nested }
    let fm = FileManager.default
    let stage = root.appendingPathComponent(".aether-transfer-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: stage) }
    try populate(stage)
    try Task.checkCancellation()
    for suffix in 1...1000 {
      let url = root.appendingPathComponent(stem + (suffix == 1 ? "" : " \(suffix)"), isDirectory: true)
      if renamex_np(stage.path, url.path, UInt32(RENAME_EXCL)) == 0 { return url }
      if errno != EEXIST { throw StorageIssue.unfinished }
    }
    throw StorageIssue.unfinished
  }

  func copy(to parent: URL) throws -> URL {
    guard notes > 0 else { throw StorageIssue.empty }
    let stem = String(source.lastPathComponent.prefix(70)) + " – Aether"
    return try Self.publish(in: parent, stem: stem, excluding: [source]) { stage in
      for entry in files { try write(entry, as: entry.path, in: stage) }
      for entry in files {
        try Task.checkCancellation()
        guard CatalogFileStamp(source.appendingPathComponent(entry.path)) == entry.stamp
          else { throw StorageIssue.changed(entry.path) }
      }
    }
  }
}
