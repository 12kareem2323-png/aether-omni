import Foundation
import AVKit
import SwiftUI
import VelinLinked

@main struct WalkthroughCheck {
  @MainActor static func main() async throws {
    let fm = FileManager.default
    let root = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString, isDirectory: true)
    let vault = root.appendingPathComponent("Notes", isDirectory: true)
    let folder = vault.appendingPathComponent("Mechanics", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      try? fm.removeItem(at: root)
      UserDefaults.standard.removeObject(forKey: "AetherNotes.recents." + vault.path)
    }

    // Mount the real Mac player. Timing tests alone cannot catch view-bridge
    // failures that occur as a sheet creates its first native subview.
    _ = NSApplication.shared
    let player = AVPlayer(url: URL(fileURLWithPath: "docs/assets/aether-in-60-seconds.mp4"))
    player.isMuted = true
    let host = NSHostingView(rootView: LessonMovieSurface(player: player).frame(width: 480, height: 270))
    host.frame = NSRect(x: 0, y: 0, width: 480, height: 270)
    host.layoutSubtreeIfNeeded()
    func mountedPlayer(_ view: NSView) -> AVPlayerView? {
      if let surface = view as? AVPlayerView { return surface }
      return view.subviews.lazy.compactMap { mountedPlayer($0) }.first
    }
    guard let surface = mountedPlayer(host) else { preconditionFailure("Lesson player did not mount") }
    precondition(surface.player === player && surface.videoGravity == .resizeAspect)
    for screen in [CGSize(width: 640, height: 520), CGSize(width: 1024, height: 640),
                   CGSize(width: 1440, height: 850), CGSize(width: 1920, height: 1080)] {
      let layout = LessonLayout(screen: screen)
      precondition(layout.sheetWidth <= screen.width - 40)
      precondition(layout.videoHeight * 16 == layout.videoWidth * 9)
      precondition(layout.videoHeight + 250 <= screen.height)
      if screen.width >= 1200 { precondition(layout.videoWidth >= 600) }
    }
    precondition(abs(surface.frame.height - 270) < 1 && abs(surface.frame.width - 480) < 1)
    LessonMovieSurface.dismantleNSView(surface, coordinator: ())
    precondition(surface.player == nil)
    player.replaceCurrentItem(with: nil)

    let vtt = try String(contentsOfFile: "docs/assets/aether-in-60-seconds.vtt", encoding: .utf8)
    let cues = NotebookCue.parse(vtt)
    precondition(cues.count == 16 && cues.first?.start == 0 && cues.last?.end == 60)
    precondition(zip(cues, cues.dropFirst()).allSatisfy { $0.end == $1.start })
    precondition(NotebookCue.parse(vtt.replacingOccurrences(of: "\n", with: "\r\n")) == cues)
    precondition(NotebookCue.parse("00:02:00.000 --> 00:01:30.000\nbad\n\n00:00:75 --> 00:02:00\nbad").isEmpty)
    precondition(NotebookChapter.all.count == 7)
    // Exercise a private pasteboard so the test never replaces a student's clipboard.
    let clipboard = NSPasteboard.withUniqueName()
    defer { clipboard.releaseGlobally() }
    let hostURL = "https://12kareem2323-png.github.io/aether-omni/"
    let site = try String(contentsOfFile: "docs/index.html", encoding: .utf8)
    let links: [(LessonLink, String)] = [(.film, "tutorial"), (.practice, "practice"), (.downloads, "video-files")]
    for (link, anchor) in links {
      precondition(site.contains("id=\"\(anchor)\""))
      precondition(link.copy(to: clipboard))
      precondition(clipboard.string(forType: .string) == hostURL + "#" + anchor)
    }
    let slugs = ["quick-class", "key-ideas", "whiteboard", "forces", "writing", "auto-link", "vault-map"]
    for (step, slug) in zip(NotebookChapter.all, slugs) {
      let seconds = step.seconds.formatted(.number.locale(Locale(identifier: "en_US_POSIX")))
      precondition(site.contains("data-at=\"\(seconds)\" data-step=\"\(slug)\""))
      precondition(LessonLink.chapter(step).copy(to: clipboard))
      precondition(clipboard.string(forType: .string) == hostURL + "?step=" + slug + "#tutorial")
      precondition(clipboard.pasteboardItems?.count == 1)
    }
    for step in NotebookChapter.all {
      precondition(cues.contains { $0.start == step.seconds })
      precondition(NotebookChapter.current(at: step.seconds) == step)
    }
    precondition(NotebookChapter.current(at: 17.499).seconds == 10)
    precondition(NotebookChapter.current(at: 17.5).seconds == 17.5)
    precondition(NotebookChapter.current(at: 59).seconds == 47.5)
    let prior = try NoteFiles.create(vault, in: folder, name: "Balanced forces — Practice", text: "# My work\n")
    let session = NotesSession(modelResources: nil)
    session.openVault(vault, remember: false)
    for _ in 0..<200 where session.isIndexing { try await Task.sleep(for: .milliseconds(10)) }
    session.showFolder(folder)
    precondition(WorkspaceCommand.ranked("tutorial", in: session).first == .walkthrough)
    precondition(WorkspaceCommand.ranked("browser zip", in: session).first == .importFiles)
    session.isImporting = true
    precondition(!WorkspaceCommand.available(in: session).contains(.importFiles))
    session.isImporting = false
    session.openNote(prior)
    session.changeText("# My work\nKeep my changes.\n")

    var boardIDs = Set<String>()
    var practice = [URL]()
    for dark in [false, true] {
      session.startForcePractice(dark: dark)
      guard let note = session.note, note != prior, note.deletingLastPathComponent().path == folder.path,
            let reference = session.text.components(separatedBy: "\n").first(where: { $0.hasPrefix("[Whiteboard]") }),
            let file = VelinBoardLink.resolve(reference, in: vault, beside: note) else {
        preconditionFailure("The session did not open the practice board")
      }
      let data = try VelinLinked.validatedBytes(at: file)
      let board = try JSONSerialization.jsonObject(with: data) as! [String: Any]
      precondition(boardIDs.insert(board["id"] as! String).inserted)
      precondition(board["background"] as? String == (dark ? "Dark board" : "Plain"))
      let elements = board["elements"] as! [[String: Any]]
      precondition(elements.filter { $0["kind"] as? String == "arrow" }.count == 4)
      precondition(elements.allSatisfy { $0["locked"] as? Bool == false })
      let answer = "It keeps a constant velocity. Δv = 0."
      session.changeText(session.text.replacingOccurrences(of: "Explain how the trolley moves and why.", with: answer))
      precondition(session.save())
      practice.append(note)
    }
    precondition(Set(practice).count == 2)
    let original = try String(contentsOf: prior, encoding: .utf8)
    precondition(original == "# My work\nKeep my changes.\n")
    session.openNote(practice[0])
    precondition(session.text.contains("Δv = 0."))
    // Start the second (cataloguing) phase of an import, then type or navigate
    // before the actor can deliver it. Neither action should be reversed.
    session.reload(selecting: practice[1])
    session.changeText(session.text + "Another idea while importing.\n")
    for _ in 0..<300 where session.isIndexing { try await Task.sleep(for: .milliseconds(10)) }
    precondition(!session.isIndexing && session.note == practice[0] && session.text.hasSuffix("while importing.\n"))
    precondition(session.save())
    session.reload(selecting: practice[1])
    session.showFolder(nil)
    for _ in 0..<300 where session.isIndexing { try await Task.sleep(for: .milliseconds(10)) }
    precondition(!session.isIndexing && session.note == nil && session.folder == nil)
    session.showFolder(folder)
    session.openNote(practice[0])

    let trap = vault.appendingPathComponent("External", isDirectory: true)
    try fm.createSymbolicLink(at: trap, withDestinationURL: root)
    do {
      _ = try VelinBoardLink.practiceNote(in: vault, folder: trap, dark: true)
      preconditionFailure("Followed an external path")
    } catch NoteFileError.outsideVault {}
    precondition(!fm.fileExists(atPath: root.appendingPathComponent("_assets").path))

    // Optionally run with a real archive produced by tests/web/mac_transfer.py.
    if let exportFolder = ProcessInfo.processInfo.environment["TRANSFER_CHECK_DIR"] {
      let zip = URL(fileURLWithPath: exportFolder).appendingPathComponent("Four boards.zip")
      let warnings = await session.importURLs([zip])
      precondition(warnings.isEmpty, warnings.joined(separator: "\n"))
      for _ in 0..<300 where session.isIndexing { try await Task.sleep(for: .milliseconds(10)) }
      guard let page = session.note, !practice.contains(page), page != prior else {
        preconditionFailure("Imported page was not selected")
      }
      let refs = session.text.components(separatedBy: "\n").filter { $0.hasPrefix("[Whiteboard]") }
      precondition(refs.count == 4 && session.text.contains("Under beam"))
      for ref in refs {
        guard let url = VelinBoardLink.resolve(ref, in: vault, beside: page) else { preconditionFailure("Missing ink") }
        _ = try VelinLinked.validatedBytes(at: url)
      }
      print("The browser archive opened through NotesSession with four native Velin boards.")
    }
    print("Chapter timing, public links, captions, palette commands, isolated practice drawings, saved drafts and duplicate names passed.")
  }
}
