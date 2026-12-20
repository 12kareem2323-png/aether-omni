import Darwin
import Foundation

struct CatalogFileStamp: Equatable, Sendable {
  let device: dev_t
  let inode: ino_t
  let size: off_t
  let changedSeconds, changedNanos, modifiedSeconds, modifiedNanos: Int

  init?(_ url: URL) {
    var info = stat()
    guard lstat(url.path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
    device = info.st_dev; inode = info.st_ino; size = info.st_size
    changedSeconds = info.st_ctimespec.tv_sec; changedNanos = info.st_ctimespec.tv_nsec
    modifiedSeconds = info.st_mtimespec.tv_sec; modifiedNanos = info.st_mtimespec.tv_nsec
  }
}

struct NoteFile: Identifiable, Sendable {
  let url: URL
  let title: String
  let summary: String
  let modified: Date
  let wikiLinks: [WikiLink]
  var topics: Set<String> = []
  var catalogStamp: CatalogFileStamp? = nil
  var ideaPassages: [String] = []
  var classPassages: [ClassPassage] = []
  var semanticReferences: [String] = []
  var tasks = ChecklistProgress()
  var hasDrawing = false

  var id: URL { url }
}

struct NoteFolder: Identifiable, Sendable {
  let url: URL
  let title: String
  let depth: Int

  var id: URL { url }
}

struct VaultCatalog: Sendable {
  var folders: [NoteFolder] = []
  var notes: [NoteFile] = []
}

enum NoteFileError: LocalizedError {
  case outsideVault
  case notText
  case changed
  case tooLarge

  var errorDescription: String? {
    switch self {
    case .outsideVault: "Choose a regular file or folder inside the vault."
    case .notText: "Aether can edit UTF-8 Markdown files."
    case .changed:
      "This note changed on disk. Save your edits as a new note or keep editing this draft."
    case .tooLarge: "This note is larger than the 16 MB editor limit."
    }
  }
}

enum NoteFiles {
  private static let limit = 16 * 1024 * 1024

  static func canonical(_ url: URL) -> URL {
    url.withUnsafeFileSystemRepresentation { path in
      guard let path, let resolved = Darwin.realpath(path, nil) else {
        return url.resolvingSymlinksInPath().standardizedFileURL
      }
      defer { free(resolved) }
      return URL(
        fileURLWithFileSystemRepresentation: resolved, isDirectory: url.hasDirectoryPath,
        relativeTo: nil)
    }
  }

  static func sampleVault() throws -> URL {
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let vault = support.appendingPathComponent("Aether Omni/Notes Starter Vault", isDirectory: true)
    if !FileManager.default.fileExists(atPath: vault.path) {
      let subject = vault.appendingPathComponent("Mechanics", isDirectory: true)
      try FileManager.default.createDirectory(at: subject, withIntermediateDirectories: true)
      try create(
        vault, in: vault, name: "Start here",
        text: """
          # Start here

          Aether keeps your pages as Markdown files in a folder you choose.

          Click any paragraph to write. Press ⌘N to start a note, or ⇧⌘N for a class page. Aether saves as you type.

          ## Try it

          Use /whiteboard on an empty line to draw here. Type 10 plus 5 and press Tab to accept a suggested result.

          Press ⌘K and ask “What is gravitational potential energy?” Try a practice question or change a value on the graph.

          Strong matches can add links as you write or after a class. Review the evidence with ⌥⌘M. You can remove links or turn off automatic linking in Settings.

          ## Make it yours

          Open your own vault with the folder button. Use Import to bring a PDF, image, Craft Markdown export, or web page into the current folder.

          """)
      try create(
        vault, in: subject, name: "Rotational motion",
        text: """
          # Rotational motion

          Torque is the turning effect of a force about a pivot.

          ## Worked example

          A force of **10 N** acts at a perpendicular distance of **2 m** from the pivot.

          > Torque = force × perpendicular distance
          > τ = 10 N × 2 m = 20 N·m

          ## Check your understanding

          - Sketch the pivot and line of action.
          - Mark the perpendicular distance.
          - Write the answer in newton metres.

          """)
      try create(
        vault, in: subject, name: "Study plan",
        text: """
          # Study plan

          ## Before the next class

          - Review the torque example.
          - Try the same calculation with a shorter lever arm.
          - Import the worksheet alongside your notes.

          """)
    }
    return vault
  }

  static func catalog(_ vault: URL, previous: [URL: NoteFile] = [:]) throws -> VaultCatalog {
    let keys: [URLResourceKey] = [
      .isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey,
    ]
    guard
      let entries = FileManager.default.enumerator(
        at: vault, includingPropertiesForKeys: keys,
        options: [.skipsHiddenFiles, .skipsPackageDescendants])
    else { throw NoteFileError.outsideVault }

    var result = VaultCatalog()
    let requestedKeys = Set(keys)
    let rootDepth = vault.pathComponents.count
    for case let url as URL in entries {
      try Task.checkCancellation()
      guard let values = try? url.resourceValues(forKeys: requestedKeys) else { continue }
      if values.isSymbolicLink == true || url.lastPathComponent == "_assets"
        || (values.isDirectory == true && url.pathExtension.lowercased() == "assets")
      {
        entries.skipDescendants()
        continue
      }
      if values.isDirectory == true {
        result.folders.append(
          NoteFolder(
            url: url, title: url.lastPathComponent,
            depth: url.pathComponents.count - rootDepth - 1))
      } else if values.isRegularFile == true && url.pathExtension.lowercased() == "md" {
        let stamp = CatalogFileStamp(url)
        if let stamp, var prior = previous[url], prior.catalogStamp == stamp {
          prior.classPassages = ClassPassage.recent(note: url)
          result.notes.append(prior)
        } else {
          var record = describe(url, modified: values.contentModificationDate ?? .distantPast)
          if stamp == CatalogFileStamp(url) { record.catalogStamp = stamp }
          record.classPassages = ClassPassage.recent(note: url)
          result.notes.append(record)
        }
      }
    }

    let orderURL = vault.appendingPathComponent(".aether-library.json")
    let savedOrder =
      (try? Data(contentsOf: orderURL)).flatMap {
        try? JSONDecoder().decode([String].self, from: $0)
      } ?? []
    let rank = Dictionary(savedOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: min)
    try Task.checkCancellation()
    // Decode each path once. A directory copied in one operation often
    // contains thousands of files with an identical modification date.
    result.folders = result.folders.map { folder in
      let root = folder.url.pathComponents.dropFirst(rootDepth).first ?? ""
      return (folder, rank[root, default: Int.max], folder.url.path)
    }.sorted { lhs, rhs in
      if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
      return lhs.2.localizedStandardCompare(rhs.2) == .orderedAscending
    }.map(\.0)
    result.notes = result.notes.map { ($0, $0.url.path) }.sorted {
      if $0.0.modified != $1.0.modified { return $0.0.modified > $1.0.modified }
      return $0.1.localizedStandardCompare($1.1) == .orderedAscending
    }.map(\.0)
    return result
  }

  static func describe(_ url: URL, modified: Date) -> NoteFile {
    let stamp = CatalogFileStamp(url)
    let size = stamp.map { Int($0.size) } ?? limit + 1
    let data =
      size <= limit ? (try? Data(contentsOf: url, options: .mappedIfSafe)) ?? Data() : Data()
    let source = String(validating: data, as: UTF8.self) ?? ""
    let blocks = MarkdownBlock.parse(source)
    let scaffold = MarkdownBlock.classScaffold(in: blocks)
    let lines = blocks.lazy.prefix { $0.id < 16_384 }.filter {
      !$0.isCode && !scaffold.contains($0.id) && $0.generatedReference == nil
    }.map { String($0.source.prefix(16_384)).trimmingCharacters(in: .whitespaces) }
    let title = lines.first(where: { $0.hasPrefix("# ") }).map { String($0.dropFirst(2)) }
    let summary = lines.first {
      !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("![") && !$0.hasPrefix("<!--")
    } ?? ""
    return NoteFile(
      url: url, title: title.map(displayText) ?? url.deletingPathExtension().lastPathComponent,
      summary: displayText(summary), modified: modified,
      wikiLinks: MarkdownBlock.references(in: blocks),
      topics: topics(in: source, blocks: blocks),
      catalogStamp: stamp == CatalogFileStamp(url) ? stamp : nil,
      ideaPassages: MarkdownBlock.ideaBlocks(in: blocks).compactMap(\.ideaText),
      semanticReferences: blocks.filter { $0.source.hasPrefix(MarkdownBlock.semanticMarker) }.compactMap(\.generatedReference),
      tasks: ChecklistProgress(in: blocks),
      hasDrawing: blocks.contains { block in
        guard !block.isCode, block.source.utf8.contains(91) else { return false }
        if VelinBoardLink.drawingPath(block.source) != nil { return true }
        guard block.source.hasPrefix("!["),
              let image = PageImageReference(block.source, note: url, vault: url.deletingLastPathComponent())
        else { return false }
        return MobileSketch.recognizes(image)
      })
  }

  // Recognize ordinary Obsidian tags and simple scalar/list topic fields.
  // This reader never serializes frontmatter back to the document.
  static func topics(in source: String, blocks: [MarkdownBlock]) -> Set<String> {
    var tags: Set<String> = []
    func insert(_ value: String) {
      let trim = CharacterSet(charactersIn: " \t\"'#")
      let clean = value.trimmingCharacters(in: trim).lowercased()
      if !clean.isEmpty, clean.count <= 80, tags.count < 96 { tags.insert(clean) }
    }
    let first = source.unicodeScalars.first
    let lines = first == "-" || first.map(CharacterSet.whitespaces.contains) == true
      ? source.prefix(16_384).split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) : []
    if lines.first?.trimmingCharacters(in: .whitespaces) == "---",
       let end = lines.dropFirst().firstIndex(where: { ["---", "..."].contains($0.trimmingCharacters(in: .whitespaces)) }) {
      var list = false
      for raw in lines[1..<end] {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("#") { continue }
        if list && line.hasPrefix("- ") { insert(String(line.dropFirst(2))); continue }
        list = false
        let pair = raw.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard pair.count == 2, ["tags", "topics", "topic"].contains(pair[0].lowercased()) else { continue }
        let value = pair[1].trimmingCharacters(in: .whitespaces)
        if value.isEmpty { list = true }
        else if value.hasPrefix("["), value.hasSuffix("]") {
          for item in value.dropFirst().dropLast().split(separator: ",") { insert(String(item)) }
        } else { insert(value) }
      }
    }
    for block in blocks where !block.isCode && block.source.utf8.contains(35) {
      if block.source.hasPrefix("# "), !block.source.utf8.dropFirst().contains(35) { continue }
      for match in block.source.matches(of: NotePatterns.current.hashtag) {
        if let tag = match.output.1 { insert(String(tag)) }
      }
    }
    return tags
  }

  private static func displayText(_ markdown: String) -> String {
    let line = markdown.hasPrefix("#") || markdown.hasPrefix(">")
      ? markdown.replacingOccurrences(of: #"^(?:>\s*)?(?:#{1,6}\s+)?"#, with: "", options: .regularExpression)
      : markdown
    guard mayContainMarkup(line) else { return line }
    if let content = try? AttributedString(
      markdown: WikiLink.preview(line),
      options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    {
      return String(content.characters)
    }
    return line
  }

  static func mayContainMarkup(_ text: String) -> Bool {
    text.utf8.contains {
      switch $0 {
      case 0, 9, 10, 13, 33, 38, 42, 60, 91, 92, 95, 96, 126: true
      default: false
      }
    }
  }

  static let yamlPadding = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{feff}"))

  /// Stop at the closing delimiter. Most edits are in the body of a long
  /// document, where we should never allocate an array of all its lines.
  static func body(_ source: String) -> String {
    guard let first = source.unicodeScalars.first, first == "-" || yamlPadding.contains(first),
          let end = source.firstIndex(where: \.isNewline),
          source[..<end].trimmingCharacters(in: yamlPadding) == "---"
    else { return source }
    var cursor = source.index(after: end)
    while cursor < source.endIndex {
      let next = source[cursor...].firstIndex(where: \.isNewline) ?? source.endIndex
      let line = source[cursor..<next].trimmingCharacters(in: .whitespaces)
      if line == "---" || line == "..." {
        return next == source.endIndex ? "" : String(source[source.index(after: next)...])
      }
      if next == source.endIndex { break }
      cursor = source.index(after: next)
    }
    return source
  }

  static func validate(_ url: URL, in vault: URL) throws {
    guard url.isFileURL, vault.isFileURL else { throw NoteFileError.outsideVault }
    let root = canonical(vault)
    let components = url.pathComponents
    // Foundation spells the same macOS temporary directory /var or /private/var
    // depending on whether its last component exists. Compare the selected root,
    // then inspect each descendant including dangling symlinks.
    let aliases = [vault.pathComponents, root.pathComponents, vault.standardizedFileURL.pathComponents]
    guard let prefix = aliases.first(where: { components.starts(with: $0) }) else {
      throw NoteFileError.outsideVault
    }
    var current = root
    for part in components.dropFirst(prefix.count) {
      guard part != "..", part != "." else { throw NoteFileError.outsideVault }
      current.appendPathComponent(part)
      var info = stat()
      if lstat(current.path, &info) == 0 {
        guard (info.st_mode & S_IFMT) != S_IFLNK else { throw NoteFileError.outsideVault }
      } else if errno != ENOENT {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
      }
    }
  }

  static func localAttachment(_ path: String, beside note: URL, in vault: URL) -> URL? {
    guard !path.isEmpty, !path.hasPrefix("/") else { return nil }
    let url = note.deletingLastPathComponent().appendingPathComponent(path).standardizedFileURL
    guard (try? validate(url, in: vault)) != nil,
      (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    else { return nil }
    return url
  }

  static func read(_ url: URL, in vault: URL) throws -> (String, Data) {
    let bytes = try readBytes(url, in: vault)
    guard let text = String(validating: bytes, as: UTF8.self) else { throw NoteFileError.notText }
    return (text, bytes)
  }

  static func readBytes(_ url: URL, in vault: URL) throws -> Data {
    try validate(url, in: vault)
    let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
    guard values.isRegularFile == true else { throw NoteFileError.outsideVault }
    guard (values.fileSize ?? limit + 1) <= limit else { throw NoteFileError.tooLarge }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let bytes = try handle.read(upToCount: limit + 1) ?? Data()
    guard bytes.count <= limit else { throw NoteFileError.tooLarge }
    return bytes
  }

  static func save(_ url: URL, in vault: URL, text: String, expected: Data) throws -> Data {
    let updated = Data(text.utf8)
    guard updated.count <= limit else { throw NoteFileError.tooLarge }
    try validate(url, in: vault)
    var coordinationError: NSError?
    var writeError: Error?
    NSFileCoordinator(filePresenter: nil).coordinate(
      writingItemAt: url, options: .forReplacing, error: &coordinationError
    ) { coordinatedURL in
      do {
        guard let original = try? readBytes(coordinatedURL, in: vault), original == expected else {
          throw NoteFileError.changed
        }
        try updated.write(to: coordinatedURL, options: .atomic)
      } catch {
        writeError = error
      }
    }
    if let coordinationError { throw coordinationError }
    if let writeError { throw writeError }
    return updated
  }

  @discardableResult
  static func create(_ vault: URL, in folder: URL, name: String, text: String) throws -> URL {
    try create(vault, in: folder, name: name, text: text, useExisting: false)
  }

  /// For identity-bearing filenames such as daily notes, concurrent callers share the first file.
  static func create(_ vault: URL, in folder: URL, name: String, text: String, useExisting: Bool) throws -> URL {
    try validate(folder, in: vault)
    guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains("\0") else {
      throw NoteFileError.outsideVault
    }
    let bytes = Data(text.utf8)
    guard bytes.count <= limit else { throw NoteFileError.tooLarge }
    let temporary = folder.appendingPathComponent(".aether-note-" + UUID().uuidString)
    try bytes.write(to: temporary, options: [.withoutOverwriting])
    defer { try? FileManager.default.removeItem(at: temporary) }

    for number in 1...10_000 {
      let filename = number == 1 ? name : "\(name) \(number)"
      let url = folder.appendingPathComponent(filename + ".md")
      // A trashed page may still own a recording folder. A new page must not
      // acquire a previous student's sessions by reusing an available filename.
      let sidecar = folder.appendingPathComponent(filename + ".assets")
      if FileManager.default.fileExists(atPath: sidecar.path) {
        if !useExisting { continue }
        // Daily notes use a fixed filename. Reopen an existing daily note but
        // never create a new one over the retained audio of a deleted page.
        try validate(url, in: vault)
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw NoteFileError.outsideVault }
        return url
      }
      if Darwin.link(temporary.path, url.path) == 0 { return url }
      if errno != EEXIST {
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
      }
      if useExisting {
        try validate(url, in: vault)
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw NoteFileError.outsideVault }
        return url
      }
    }
    throw CocoaError(.fileWriteFileExists)
  }
}
