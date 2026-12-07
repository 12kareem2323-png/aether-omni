import Foundation
import UniformTypeIdentifiers

enum WritingContinuation {
  static func prefix(for left: String) -> String {
    if let task = left.firstMatch(of: /^(\s*[-+*])\s+\[[xX ]\]\s*/) { return String(task.output.1) + " [ ] " }
    if let list = left.firstMatch(of: /^(\s*[-+*])\s+/) { return String(list.output.1) + " " }
    if let list = left.firstMatch(of: /^(\s*)(\d{1,9})([.)])\s+/), let n = Int(list.output.2) {
      return String(list.output.1) + String(n + 1) + String(list.output.3) + " "
    }
    return ""
  }
}

extension NoteFiles {
  static func attach(_ original: URL, to note: URL, in vault: URL) throws -> String {
    try validate(note, in: vault)
    let folder = canonical(note.deletingLastPathComponent()).appendingPathComponent("_assets", isDirectory: true)
    if (try? folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
      throw NoteFileError.outsideVault
    }
    guard try original.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { throw NoteFileError.notText }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try validate(folder, in: vault)
    let first = folder.appendingPathComponent(original.lastPathComponent)
    var destination = first
    if original.standardizedFileURL != first.standardizedFileURL {
      if FileManager.default.fileExists(atPath: first.path) {
        destination = folder.appendingPathComponent(UUID().uuidString + "-" + original.lastPathComponent)
      }
      try FileManager.default.copyItem(at: original, to: destination)
    }
    let image = UTType(filenameExtension: destination.pathExtension)?.conforms(to: .image) ?? false
    let name = original.lastPathComponent.replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
    let safe = destination.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
    return (image ? "!" : "") + "[\(name)](_assets/\(safe))"
  }
}

