import Foundation
import CryptoKit
import SwiftUI

enum HomeNote {
  private static func key(_ vault: URL) -> String {
    let hash = SHA256.hash(data: Data(vault.standardizedFileURL.path.utf8))
    return "AetherNotes.startPage." + Data(hash).base64EncodedString()
  }

  static func save(_ page: URL?, in vault: URL, defaults: UserDefaults = .standard) throws {
    guard let page else { defaults.removeObject(forKey: key(vault)); return }
    try NoteFiles.validate(page, in: vault)
    guard page.pathExtension.lowercased() == "md", FileManager.default.fileExists(atPath: page.path)
      else { throw NoteFileError.outsideVault }
    let name = page.pathComponents.dropFirst(vault.pathComponents.count).joined(separator: "/")
    defaults.set(name, forKey: key(vault))
  }

  static func load(in vault: URL, defaults: UserDefaults = .standard) -> URL? {
    guard let name = defaults.string(forKey: key(vault)), !name.hasPrefix("/"),
          !name.split(separator: "/").contains("..") else { return nil }
    let url = vault.appendingPathComponent(name)
    guard url.pathExtension.lowercased() == "md", (try? NoteFiles.validate(url, in: vault)) != nil,
          FileManager.default.fileExists(atPath: url.path) else { return nil }
    return url
  }
}

struct SetHomeButton: View {
  @ObservedObject var session: NotesSession
  let page: URL
  var body: some View {
    let current = session.homeNote == page
    Button(current ? "Start in All Notes" : "Make Home Note",
           systemImage: current ? "house.fill" : "house") {
      session.setHome(current ? nil : page)
    }.help(current ? "Open the library next time" : "Open this page when you return to this notebook on this Mac")
  }
}

struct RecentNoteMenu: View {
  @ObservedObject var session: NotesSession
  let page: NoteFile
  var body: some View {
    Button("Preview", systemImage: "eye") { session.previewNote = page }
    SetHomeButton(session: session, page: page.url)
    ChangeEmblemButton(session: session, url: page.url)
    Divider()
    Button("Remove from Recent Notes", systemImage: "clock.badge.xmark") { session.forgetRecent(page.url) }
      .help("Keep the note in its folder")
  }
}
