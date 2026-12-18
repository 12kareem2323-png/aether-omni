import CryptoKit
import Darwin
import Foundation

struct VaultGitRevision: Identifiable, Sendable {
  let id: String
  let date: Date
  let message: String
}

struct VaultGitSnapshot: Sendable {
  let id: String
  let changed: Bool
}

struct VaultGitHistory: Sendable {
  struct Failure: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
    init(_ reason: String) { self.reason = reason }
  }

  let vault: URL
  private let directory: URL
  private var repo: URL { directory.appendingPathComponent("notes.git", isDirectory: true) }
  private static let branch = "refs/heads/notes"

  init(vault: URL, storage: URL? = nil) throws {
    self.vault = NoteFiles.canonical(vault)
    let support = try storage ?? FileManager.default.url(for: .applicationSupportDirectory,
      in: .userDomainMask, appropriateFor: nil, create: false)
      .appendingPathComponent("Aether Omni/Git Histories", isDirectory: true)
    let key = SHA256.hash(data: Data(self.vault.path.utf8)).map { String(format: "%02x", $0) }.joined()
    directory = support.appendingPathComponent(key, isDirectory: true)
  }

  func revisions(for note: URL?) throws -> [VaultGitRevision] {
    guard FileManager.default.fileExists(atPath: repo.appendingPathComponent("HEAD").path),
          try head() != nil else { return [] }
    var args = ["log", "-n", "100", "--format=%H%x09%ct%x09%s", Self.branch]
    if let note { args += ["--", ":(literal)" + (try relativePath(note))] }
    return try string(args).split(separator: "\n").compactMap { line in
      let fields = line.split(separator: "\t", maxSplits: 2)
      guard fields.count == 3, let seconds = Double(fields[1]) else { return nil }
      return VaultGitRevision(id: String(fields[0]), date: Date(timeIntervalSince1970: seconds),
                              message: String(fields[2]))
    }
  }

  func text(at revision: String, note: URL) throws -> String {
    guard revision.count == 40, revision.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
      throw Failure("Choose a version from this vault’s history.")
    }
    let spec = revision + ":" + (try relativePath(note))
    guard let size = Int(try string(["cat-file", "-s", spec])), size <= 16 * 1024 * 1024 else {
      throw NoteFileError.tooLarge
    }
    let data = try run(["cat-file", "blob", spec]).data
    guard let text = String(validating: data, as: UTF8.self) else { throw NoteFileError.notText }
    return text
  }

  func snapshot(message: String) throws -> VaultGitSnapshot {
    try locked { try snapshotLocked(message: message) }
  }

  // Save the entire pre-restore state to the same history before replacing a page.
  // NoteFiles also checks expected bytes again inside its coordinated write.
  func restore(note: URL, revision: String, expected: Data) throws {
    try locked {
      let previous = try text(at: revision, note: note)
      guard try NoteFiles.read(note, in: vault).1 == expected else { throw NoteFileError.changed }
      if Data(previous.utf8) == expected { return }
      let before = try snapshotLocked(message: "Before restoring " + note.lastPathComponent)
      guard Data(try text(at: before.id, note: note).utf8) == expected else { throw NoteFileError.changed }
      _ = try NoteFiles.save(note, in: vault, text: previous, expected: expected)
    }
  }

  private func relativePath(_ note: URL) throws -> String {
    try NoteFiles.validate(note, in: vault)
    let relative = note.pathComponents.dropFirst(vault.pathComponents.count)
    guard !relative.isEmpty, note.pathExtension.lowercased() == "md",
          !relative.contains(where: { $0.hasPrefix(".") || $0 == "_assets" || $0.lowercased().hasSuffix(".assets") })
    else { throw NoteFileError.outsideVault }
    // Finder can enumerate decomposed names while callers hold the composed spelling.
    return relative.joined(separator: "/").precomposedStringWithCanonicalMapping
  }

  private func locked<T>(_ operation: () throws -> T) throws -> T {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                          attributes: [.posixPermissions: 0o700])
    let path = directory.appendingPathComponent("history.lock").path
    let descriptor = Darwin.open(path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
    defer { Darwin.close(descriptor) }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { throw Failure("Another snapshot is in progress. Try again in a moment.") }
    return try operation()
  }

  private func head() throws -> String? {
    let result = try run(["rev-parse", "--quiet", "--verify", Self.branch], accepting: [0, 1])
    return result.status == 0 ? String(decoding: result.data, as: UTF8.self).trimmingCharacters(in: .newlines) : nil
  }

  private func snapshotLocked(message: String) throws -> VaultGitSnapshot {
    if !FileManager.default.fileExists(atPath: repo.appendingPathComponent("HEAD").path) {
      _ = try run(["init", "--bare", "--initial-branch=notes", "--template=", repo.path], useRepo: false)
    }
    let old = try head()
    let ref = "refs/aether/snapshot-" + UUID().uuidString
    defer { _ = try? run(["update-ref", "-d", ref]) }
    let subject = String(message.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(150))
    let title = subject.isEmpty ? "Vault snapshot" : subject
    _ = try run(["fast-import", "--quiet", "--done"], writeInput: { input in
      func send(_ line: String) throws { try input.write(contentsOf: Data(line.utf8)) }
      try send("commit \(ref)\ncommitter Aether Omni <aether@localhost> \(Int(Date().timeIntervalSince1970)) +0000\ndata \(title.utf8.count)\n\(title)\n")
      if let old { try send("from \(old)\n") }
      try send("deleteall\n")
      try forEachNote { url in
        try Task.checkCancellation()
        let path = try relativePath(url)
        let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw NoteFileError.changed }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var before = stat(), after = stat()
        guard fstat(file.fileDescriptor, &before) == 0, before.st_mode & S_IFMT == S_IFREG else { throw NoteFileError.changed }
        try send("M 100644 inline \(Self.quoted(path))\ndata \(before.st_size)\n")
        var remaining = before.st_size
        while remaining > 0 {
          guard let chunk = try file.read(upToCount: Int(min(remaining, 256 * 1024))), !chunk.isEmpty else {
            throw NoteFileError.changed
          }
          try input.write(contentsOf: chunk)
          remaining -= Int64(chunk.count)
        }
        guard fstat(file.fileDescriptor, &after) == 0, after.st_size == before.st_size,
              after.st_mtimespec.tv_sec == before.st_mtimespec.tv_sec,
              after.st_mtimespec.tv_nsec == before.st_mtimespec.tv_nsec else { throw NoteFileError.changed }
        try send("\n")
      }
      try send("done\n")
    })
    let new = try string(["rev-parse", ref])
    if let old, try string(["rev-parse", old + "^{tree}"]) == string(["rev-parse", new + "^{tree}"]) {
      return VaultGitSnapshot(id: old, changed: false)
    }
    _ = try run(["update-ref", Self.branch, new, old ?? String(repeating: "0", count: 40)])
    return VaultGitSnapshot(id: new, changed: true)
  }

  private func forEachNote(_ body: (URL) throws -> Void) throws {
    let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
    var traversalError: Error?
    guard let entries = FileManager.default.enumerator(at: vault, includingPropertiesForKeys: Array(keys),
      options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { _, error in
        traversalError = error
        return false
      }) else { throw NoteFileError.outsideVault }
    for case let url as URL in entries {
      let values = try url.resourceValues(forKeys: keys)
      if values.isSymbolicLink == true || (values.isDirectory == true &&
           (url.lastPathComponent == "_assets" || url.pathExtension.lowercased() == "assets")) {
        entries.skipDescendants()
      } else if values.isRegularFile == true && url.pathExtension.lowercased() == "md" {
        try body(url)
      }
    }
    if let traversalError { throw traversalError }
  }

  // fast-import expects Git's C-style quoted paths, including unusual filename bytes.
  private static func quoted(_ path: String) -> String {
    var result = "\""
    for byte in path.utf8 {
      if byte == 34 || byte == 92 { result += "\\" + String(UnicodeScalar(byte)) }
      else if (32...126).contains(byte) { result.append(Character(UnicodeScalar(byte))) }
      else { result += String(format: "\\%03o", byte) }
    }
    return result + "\""
  }

  private func string(_ arguments: [String]) throws -> String {
    String(decoding: try run(arguments).data, as: UTF8.self).trimmingCharacters(in: .newlines)
  }

  // The system Git launcher loads the Mac's developer tools. A translated
  // Intel process cannot load an arm64-only libxcrun, so launch Git natively.
  static func gitProcess(_ arguments: [String]) -> Process {
    let process = Process()
    let git = "/usr/bin/git"
    #if arch(x86_64)
      var translated: Int32 = 0
      var size = MemoryLayout.size(ofValue: translated)
      if sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0, translated == 1 {
        process.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
        process.arguments = ["-arm64", git] + arguments
        return process
      }
    #endif
    process.executableURL = URL(fileURLWithPath: git)
    process.arguments = arguments
    return process
  }

  private func run(_ arguments: [String], useRepo: Bool = true, accepting: Set<Int32> = [0],
                   writeInput: ((FileHandle) throws -> Void)? = nil) throws -> (status: Int32, data: Data) {
    let process = Self.gitProcess(["-c", "core.hooksPath=/dev/null", "-c", "gc.auto=0"] +
      (useRepo ? ["--git-dir=" + repo.path] : []) + arguments)
    let stdout = Pipe(), stdin = Pipe()
    process.currentDirectoryURL = directory
    process.environment = ["PATH": "/usr/bin:/bin", "LC_ALL": "C", "GIT_CONFIG_NOSYSTEM": "1",
      "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_TERMINAL_PROMPT": "0"]
    // stderr is an unlinked file so a full stderr pipe cannot block a long import.
    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let fd = Darwin.open(tmp.path, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
    guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
    let err = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    Darwin.unlink(tmp.path)
    process.standardError = err
    process.standardOutput = stdout
    process.standardInput = writeInput == nil ? FileHandle.nullDevice : stdin.fileHandleForReading
    try process.run()
    if let writeInput {
      try? stdin.fileHandleForReading.close()
      let pipe = stdin.fileHandleForWriting
      _ = fcntl(pipe.fileDescriptor, F_SETNOSIGPIPE, 1)
      do {
        try writeInput(pipe)
        try pipe.close()
      } catch {
        try? pipe.close()
        process.waitUntilExit()
        throw error
      }
    }
    let data = stdout.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard accepting.contains(process.terminationStatus) else {
      try err.seek(toOffset: 0)
      let details = String(decoding: (try err.read(upToCount: 2048)) ?? Data(), as: UTF8.self)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      throw Failure(details.isEmpty ? "Git could not read the local note history." : details)
    }
    return (process.terminationStatus, data)
  }
}
