import AVKit
import Accessibility
import SwiftUI

/// Shared times with the seven chapter links on the public film.
struct NotebookChapter: Identifiable, Equatable {
  let seconds: Double
  let title, icon: String
  fileprivate let webStep: String
  var id: Double { seconds }
  var time: String { String(format: "0:%02d", Int(seconds)) }

  static let all = [
    Self(seconds: 2.5, title: "Start a class note", icon: "graduationcap", webStep: "quick-class"),
    Self(seconds: 10, title: "Capture the idea", icon: "text.alignleft", webStep: "key-ideas"),
    Self(seconds: 17.5, title: "Add a whiteboard", icon: "pencil.and.scribble", webStep: "whiteboard"),
    Self(seconds: 25, title: "Mark the forces", icon: "arrow.up.and.down.and.arrow.left.and.right", webStep: "forces"),
    Self(seconds: 32.5, title: "Write below the sketch", icon: "text.append", webStep: "writing"),
    Self(seconds: 40, title: "Check a link", icon: "link", webStep: "auto-link"),
    Self(seconds: 47.5, title: "Explore the map", icon: "point.3.connected.trianglepath.dotted", webStep: "vault-map"),
  ]
  static func current(at seconds: Double) -> Self {
    all.last { $0.seconds <= seconds } ?? all[0]
  }
}

/// Only public lesson destinations can be copied. This type receives neither
/// the user's vault nor the contents of a practice note.
enum LessonLink {
  case film, practice, downloads, chapter(NotebookChapter)

  var address: String {
    let site = "https://12kareem2323-png.github.io/aether-omni/"
    switch self {
    case .film: return site + "#tutorial"
    case .practice: return site + "#practice"
    case .downloads: return site + "#video-files"
    case .chapter(let step): return site + "?step=" + step.webStep + "#tutorial"
    }
  }

  @MainActor func copy(to board: NSPasteboard) -> Bool {
    board.clearContents()
    return board.setString(address, forType: .string)
  }
}

/// The bundled WebVTT file contains a single time range and plain text per cue.
struct NotebookCue: Equatable {
  let start, end: Double
  let text: String

  static func parse(_ vtt: String) -> [Self] {
    func seconds(_ value: String) -> Double? {
      let parts = value.split(separator: ":", omittingEmptySubsequences: false)
      guard parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let s = Double(parts[2]),
            (0..<60).contains(m), (0..<60).contains(s), h >= 0 else { return nil }
      return h * 3600 + m * 60 + s
    }
    return vtt.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n").compactMap { block in
      let lines = block.split(separator: "\n")
      guard let header = lines.first, lines.count > 1 else { return nil }
      let time = header.components(separatedBy: " --> ")
      guard time.count == 2, let start = seconds(time[0]), let end = seconds(time[1]),
            end.isFinite, start < end else { return nil }
      return Self(start: start, end: end, text: lines.dropFirst().joined(separator: " "))
    }
  }
}

@MainActor
private final class WalkthroughPlayer: ObservableObject {
  @Published private(set) var chapter = NotebookChapter.all[0]
  @Published private(set) var caption = ""
  @Published private(set) var player: AVPlayer?
  @Published private(set) var isPlaying = false
  @Published private(set) var hasEnded = false
  private var rateObserver: NSKeyValueObservation?
  private var timeObserver: Any?
  private var captions: [NotebookCue] = []

  func start() {
    guard player == nil, let url = Bundle.main.url(forResource: "aether-in-60-seconds", withExtension: "mp4") else { return }
    if let file = Bundle.main.url(forResource: "aether-in-60-seconds", withExtension: "vtt"),
       let vtt = try? String(contentsOf: file, encoding: .utf8) {
      captions = NotebookCue.parse(vtt)
    }
    let movie = AVPlayer(url: url)
    movie.isMuted = true
    player = movie
    rateObserver = movie.observe(\.rate, options: [.new]) { [weak self] _, _ in
      Task { @MainActor in self?.updatePlayback() }
    }
    update(at: 0)
    timeObserver = movie.addPeriodicTimeObserver(
      forInterval: CMTime(seconds: 0.15, preferredTimescale: 600), queue: .main
    ) { [weak self] time in
      MainActor.assumeIsolated { self?.update(at: time.seconds) }
    }
  }

  func togglePlayback() {
    guard let player else { return }
    if player.rate > 0 {
      player.pause()
    } else {
      if hasEnded { player.seek(to: .zero) }
      player.play()
    }
    updatePlayback()
  }

  private func updatePlayback() {
    guard let player else { return }
    let running = player.rate > 0
    let finished = !running && player.currentTime().seconds >= 59.95
    if isPlaying != running { isPlaying = running }
    if hasEnded != finished { hasEnded = finished }
  }

  func select(_ chapter: NotebookChapter) {
    guard let player else { return }
    let time = CMTime(seconds: chapter.seconds, preferredTimescale: 600)
    update(at: chapter.seconds)
    player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    player.play()
  }

  private func update(at seconds: Double) {
    updatePlayback()
    let next = NotebookChapter.current(at: seconds)
    if chapter != next { chapter = next }
    let text = captions.first { $0.start <= seconds && $0.end > seconds }?.text ?? ""
    if caption != text { caption = text }
  }

  func stop() {
    rateObserver?.invalidate()
    rateObserver = nil
    player?.pause()
    if let timeObserver { player?.removeTimeObserver(timeObserver) }
    timeObserver = nil
    player?.replaceCurrentItem(with: nil)
    player = nil
  }
}

/// Host the AppKit view directly. Some Mac runtimes abort in the generic
/// SwiftUI VideoPlayer bridge when it first mounts inside a sheet.
struct LessonMovieSurface: NSViewRepresentable {
  let player: AVPlayer

  func sizeThatFits(_ proposal: ProposedViewSize, nsView: AVPlayerView, context: Context) -> CGSize? {
    guard let width = proposal.width, width.isFinite else { return nil }
    return CGSize(width: width, height: width * 9 / 16)
  }

  func makeNSView(context: Context) -> AVPlayerView {
    let view = AVPlayerView()
    view.controlsStyle = .floating
    view.videoGravity = .resizeAspect
    view.showsSharingServiceButton = false
    view.showsFullScreenToggleButton = true
    view.player = player
    return view
  }

  func updateNSView(_ view: AVPlayerView, context: Context) {
    if view.player !== player { view.player = player }
  }

  static func dismantleNSView(_ view: AVPlayerView, coordinator: Void) {
    view.player = nil
  }
}

/// The native player reports its control strip as its fitting height before
/// the film loads. Reserve a 16:9 surface independent of that initial size.
struct LessonLayout {
  static let chapters: CGFloat = 226
  static let gap: CGFloat = 15
  static let inset: CGFloat = 22
  let videoWidth: CGFloat
  var videoHeight: CGFloat { videoWidth * 9 / 16 }
  var sheetWidth: CGFloat { videoWidth + Self.chapters + Self.gap + 2 * Self.inset }

  init(screen: CGSize) {
    let byWidth = screen.width - Self.chapters - Self.gap - 2 * Self.inset - 52
    let byHeight = (screen.height - 350) * 16 / 9
    videoWidth = max(290, min(690, byWidth, byHeight)).rounded(.down)
  }
}

struct NotebookWalkthrough: View {
  enum Action { case importNote, practice }
  let look: StudioLook
  let destination: String?
  let canImport: Bool
  let finish: (Action?) -> Void

  @StateObject private var movie = WalkthroughPlayer()
  @State private var linkNotice: String?
  @Environment(\.notebookReduceMotion) private var reduceMotion

  private func copyLink(_ link: LessonLink, _ message: String) {
    let notice = link.copy(to: .general) ? message : "Couldn’t copy the link. Try again."
    linkNotice = notice
    AccessibilityNotification.Announcement(notice).post()
  }

  private var shareMenu: some View {
    Menu {
      Button("Copy tutorial link", systemImage: "link") {
        copyLink(.film, "Tutorial link copied")
      }
      Menu("Copy chapter link", systemImage: "list.number") {
        ForEach(NotebookChapter.all) { step in
          Button("\(step.time)  \(step.title)") {
            copyLink(.chapter(step), "Chapter link copied · \(step.time)")
          }
        }
      }
      Button("Copy practice link", systemImage: "pencil.and.scribble") {
        copyLink(.practice, "Practice link copied")
      }
      Divider()
      if let video = URL(string: LessonLink.film.address) {
        ShareLink(item: video) { Label("Share tutorial link…", systemImage: "square.and.arrow.up") }
      }
      if let files = URL(string: LessonLink.downloads.address) {
        Link(destination: files) { Label("Get video files and captions", systemImage: "arrow.down.circle") }
      }
    } label: {
      Image(systemName: "square.and.arrow.up")
    }
    .fixedSize()
    .accessibilityLabel("Share tutorial")
    .help("Share public links to the tutorial and practice exercise. Your notes stay private.")
  }

  var body: some View {
    let screen = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.size
      ?? CGSize(width: 1024, height: 740)
    let layout = LessonLayout(screen: screen)
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 12) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text("Aether in 60 seconds").font(.system(size: 21, weight: .semibold, design: look.design))
          Text(linkNotice ?? "Watch offline or choose a chapter.")
            .font(.callout).foregroundStyle(linkNotice == nil ? look.ink.opacity(0.75) : look.accent)
            .task(id: linkNotice) {
              guard linkNotice != nil else { return }
              try? await Task.sleep(for: .seconds(3))
              if !Task.isCancelled { linkNotice = nil }
            }
        }
        Spacer()
        shareMenu
        Button {
          movie.togglePlayback()
        } label: {
          Label(movie.isPlaying ? "Pause" : movie.hasEnded ? "Replay" : "Play",
            systemImage: movie.isPlaying ? "pause.fill" : movie.hasEnded ? "arrow.counterclockwise" : "play.fill")
            .frame(minWidth: 66)
        }
        .disabled(movie.player == nil)
        .keyboardShortcut(.space, modifiers: [])
        .help("Play or pause the lesson (Space)")
        Button("Done") { finish(nil) }.keyboardShortcut(.cancelAction)
      }
      HStack(alignment: .center, spacing: LessonLayout.gap) {
        VStack(alignment: .leading, spacing: 9) {
          Group {
            if let player = movie.player {
              LessonMovieSurface(player: player)
                .accessibilityLabel("Balanced forces, from Quick Class to the vault map")
            } else {
              ContentUnavailableView("Video unavailable", systemImage: "film", description: Text("You can still try the lesson below."))
            }
          }
          .frame(width: layout.videoWidth, height: layout.videoHeight)
          .background(.black).clipShape(look.tile(13))
          Text(movie.caption.isEmpty ? "Try the diagram in your own note." : movie.caption)
            .font(.callout).lineLimit(3, reservesSpace: true).fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("Caption. " + movie.caption)
        }.frame(width: layout.videoWidth, alignment: .leading)
        VStack(spacing: 5) {
          ForEach(NotebookChapter.all) { step in
            let selected = movie.chapter == step
            Button {
              movie.select(step)
            } label: {
              HStack(spacing: 8) {
                Image(systemName: step.icon).frame(width: 16).foregroundStyle(look.accent)
                Text(step.title).font(.callout.weight(selected ? .semibold : .regular))
                Spacer(minLength: 4)
                Text(step.time).monospacedDigit().font(.caption).foregroundStyle(.secondary)
              }.padding(.vertical, 10).padding(.horizontal, 10)
                .background(look.accent.opacity(selected ? 0.15 : 0), in: look.tile(11))
                .contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(movie.player == nil)
              .accessibilityAddTraits(selected ? .isSelected : [])
              .accessibilityLabel("Play " + step.title + " at " + step.time)
              .contextMenu {
                Button("Copy chapter link", systemImage: "link") {
                  copyLink(.chapter(step), "Chapter link copied · \(step.time)")
                }
              }
          }
        }.frame(width: LessonLayout.chapters)
          .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: movie.chapter)
      }
      Divider()
      HStack(alignment: .center, spacing: 14) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Try the force diagram").font(.headline)
          if let destination {
            Text("Create a new note in “\(destination)” or import a ZIP saved on the website.")
              .font(.callout).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
          } else {
            Text("Open a vault to save a practice note.").font(.callout)
          }
        }
        Spacer(minLength: 0)
        Button("Import ZIP…") { finish(.importNote) }.disabled(!canImport || destination == nil)
          .help("Choose the ZIP or the full unzipped folder from Save for Mac")
        Button("Create practice note") { finish(.practice) }.buttonStyle(.borderedProminent)
          .disabled(destination == nil)
      }
    }
    .padding(LessonLayout.inset)
    .frame(width: layout.sheetWidth, alignment: .leading)
    .foregroundStyle(look.ink).background(look.paper).tint(look.accent)
    .onAppear { movie.start() }
    .onDisappear { movie.stop() }
  }
}
