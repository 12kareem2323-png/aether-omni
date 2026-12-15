import CryptoKit
import SwiftUI

// A local view preference, never a Markdown edit. Keys are relative to the
// chosen vault. Trashing a note detaches its icon until that receipt is restored.
struct PageEmblem: Equatable, Codable, Hashable, Sendable, Identifiable {
  enum Tint: String, CaseIterable, Sendable, Codable {
    case theme = "Theme", teal = "Sea", blue = "Blue", lilac = "Iris", rose = "Rose", orange = "Amber", green = "Fern"
    func color(in look: StudioLook) -> Color {
      switch self {
      case .theme: look.accent
      case .teal: NotebookPalette.color(0x007975, 0x57DFD1)
      case .blue: NotebookPalette.color(0x235CCA, 0x7DAEFF)
      case .lilac: NotebookPalette.color(0x6B40CB, 0xBD9DFF)
      case .rose: NotebookPalette.color(0xB42F69, 0xFF8CBC)
      case .orange: NotebookPalette.color(0xA25009, 0xF7BC69)
      case .green: NotebookPalette.color(0x327038, 0x90D988)
      }
    }
  }
  let value: String
  let emoji: Bool
  var tint: Tint = .theme
  var id: String { (emoji ? "e:" : "s:") + value }

  static func validEmoji(_ text: String) -> Bool {
    guard text.utf8.count <= 96, text.count == 1, let first = text.unicodeScalars.first,
          first.properties.isEmoji else { return false }
    return first.properties.isEmojiPresentation || text.unicodeScalars.contains(where: { $0.value == 0xFE0F || $0.value == 0x20E3 })
  }

  struct Entry: Identifiable, Sendable {
    let icon: PageEmblem
    let name: String
    let keywords: String
    var id: String { icon.id }
    init(_ value: String, _ name: String, _ aliases: String = "", symbol: Bool = false) {
      icon = PageEmblem(value: value, emoji: !symbol)
      self.name = name
      keywords = [name, value, aliases].joined(separator: " ").replacingOccurrences(of: "_", with: " ")
    }
    func matches(_ input: String) -> Bool {
      input.split(whereSeparator: { $0.isWhitespace || $0 == "_" }).allSatisfy {
        keywords.localizedCaseInsensitiveContains(String($0))
      }
    }
  }

  static let favourites = [
    Entry("📚", "Books", "library notes"), Entry("🧠", "Brain", "ideas revision"), Entry("✏️", "Pencil", "draft"),
    Entry("📐", "Set square", "engineering maths design"), Entry("⚙️", "Gear", "mechanics engineering"),
    Entry("⚡️", "Lightning", "energy circuits electricity"), Entry("🪐", "Planet", "saturn physics"),
    Entry("🔬", "Microscope", "biology science"), Entry("🧪", "Test tube", "chemistry science"),
    Entry("🌊", "Wave", "water physics"), Entry("🎧", "Headphones", "recording lecture audio"),
    Entry("📎", "Paperclip", "attachment"), Entry("💡", "Light bulb", "ideas"), Entry("🌱", "Seedling", "growth"),
    Entry("💫", "Dizzy", "stars"), Entry("🛠️", "Tools", "workshop"), Entry("🧮", "Abacus", "maths"),
    Entry("🏛️", "Museum", "history"), Entry("📌", "Pin", "important"), Entry("📝", "Memo", "write"),
    Entry("🗂️", "Dividers", "folders"), Entry("🧩", "Puzzle", "problem"), Entry("💻", "Laptop", "software code"),
    Entry("🎯", "Target", "goals"), Entry("✅", "Tick", "done"), Entry("🧭", "Compass", "direction"),
    Entry("🎨", "Palette", "art"), Entry("🪴", "Plant", "life"), Entry("🍊", "Orange", "citrus"),
    Entry("🌙", "Moon", "night"), Entry("📓", "Notebook", "journal"), Entry("🚀", "Rocket", "space")
  ]
  static let symbols: [Entry] = [
    ("graduationcap.fill", "Learning"), ("book.closed.fill", "Book"), ("pencil.tip", "Draft"),
    ("brain", "Brain"), ("atom", "Physics"), ("function", "Function"), ("sum", "Maths"),
    ("ruler.fill", "Engineering"), ("gearshape.2.fill", "Mechanics"), ("bolt.fill", "Electricity"),
    ("testtube.2", "Laboratory"), ("waveform", "Audio"), ("chart.line.uptrend.xyaxis", "Chart"),
    ("point.3.connected.trianglepath.dotted", "Connections"), ("leaf.fill", "Biology"),
    ("globe.europe.africa.fill", "Geography"), ("paintpalette.fill", "Design"), ("camera.macro", "Flower"),
    ("moon.stars.fill", "Night"), ("mountain.2.fill", "Mountain"), ("cloud.fill", "Cloud"), ("sun.max.fill", "Sun"),
    ("music.note", "Music"), ("puzzlepiece.fill", "Puzzle"), ("folder.fill", "Folder"), ("paperplane.fill", "Send"),
    ("star.fill", "Star"), ("lightbulb.fill", "Idea"), ("archivebox.fill", "Archive"), ("list.bullet.clipboard", "Plan"),
    ("clock.fill", "Time"), ("checkmark.seal.fill", "Finished")
  ].map { Entry($0.0, $0.1, symbol: true) }

  static func catalog(aliases: [String: String]) -> [Entry] {
    let grouped = Dictionary(grouping: aliases.keys.sorted(), by: { aliases[$0] ?? "" })
    var seen = Set(favourites.map(\.icon.value))
    var items = favourites.map { entry in
      Entry(entry.icon.value, entry.name, entry.keywords + " " + (grouped[entry.icon.value] ?? []).joined(separator: " "))
    }
    for name in aliases.keys.sorted() {
      guard let emoji = aliases[name], validEmoji(emoji), seen.insert(emoji).inserted else { continue }
      items.append(Entry(emoji, name.replacingOccurrences(of: "_", with: " "), (grouped[emoji] ?? []).joined(separator: " ")))
    }
    return items
  }

  static func loadEmoji() -> [Entry] {
    guard let file = Bundle.main.url(forResource: "emoji-aliases", withExtension: "json", subdirectory: "Obsidian"),
          let raw = try? Data(contentsOf: file),
          let pairs = try? JSONDecoder().decode([String: String].self, from: raw) else { return favourites }
    return catalog(aliases: pairs)
  }
}

struct EmblemTarget: Identifiable, Equatable {
  let id: URL
  let folder: Bool
}

protocol LocalDecoration: Sendable, Codable, Equatable {
  static var storageKey: String { get }
  var isValid: Bool { get }
}

extension PageEmblem: LocalDecoration {
  static let storageKey = "icons"
  var isValid: Bool { emoji ? Self.validEmoji(value) : Self.symbols.contains { $0.icon.value == value } }
}

typealias EmblemLibrary = DecorationLibrary<PageEmblem>

/// Key by the local vault and relative path. This remains usable in read-only
/// notebooks and keeps both the notebook and provider folder free of UI files.
struct DecorationLibrary<Value: LocalDecoration>: Sendable {
  private(set) var entries: [String: Value] = [:]
  private let root: String
  private let key: String
  init(vault: URL? = nil, defaults: UserDefaults = .standard) {
    // Standardise lexically, including while the page is in Recently Deleted.
    // File-based standardisation can change /private/var to /var only while a
    // path exists, so its key would change during a move.
    root = (vault?.standardized.path ?? "") + "/"
    let digest = SHA256.hash(data: Data(root.utf8)).map { String(format: "%02x", $0) }.joined()
    key = "AetherNotes." + Value.storageKey + ".v1." + digest
    if vault != nil, let raw = defaults.data(forKey: key),
       let decoded = try? JSONDecoder().decode([String: Value].self, from: raw) {
      entries = decoded.filter { $0.value.isValid }
    }
  }
  private func relative(_ url: URL) -> String? {
    guard root != "/" else { return nil }
    let path = url.standardized.path
    guard path.hasPrefix(root), path.count > root.count else { return nil }
    return String(path.dropFirst(root.count))
  }
  subscript(url: URL) -> Value? { relative(url).flatMap { entries[$0] } }
  mutating func set(_ icon: Value?, for url: URL, defaults: UserDefaults = .standard) {
    guard let path = relative(url), entries[path] != icon, icon?.isValid != false else { return }
    entries[path] = icon
    persist(defaults)
  }
  mutating func move(_ source: URL, to destination: URL, defaults: UserDefaults = .standard) {
    guard let url = relative(source), let next = relative(destination), let icon = entries[url] else { return }
    entries.removeValue(forKey: url)
    entries[next] = icon
    persist(defaults)
  }
  private func persist(_ defaults: UserDefaults) {
    if entries.isEmpty { defaults.removeObject(forKey: key) }
    else if let data = try? JSONEncoder().encode(entries) { defaults.set(data, forKey: key) }
  }
}

struct EmblemMark: View {
  let icon: PageEmblem?
  let fallback: String
  let look: StudioLook
  @Environment(\.notebookReduceMotion) private var reduced
  var body: some View {
    Group {
      if let icon {
        if icon.emoji { Text(verbatim: icon.value) }
        else { Image(systemName: icon.value).symbolRenderingMode(.hierarchical).foregroundStyle(icon.tint.color(in: look)) }
      } else { Image(systemName: fallback).symbolRenderingMode(.hierarchical) }
    }.id(icon?.id ?? fallback)
      .transition(reduced ? .identity : .scale(scale: 0.55).combined(with: .opacity))
      .animation(reduced ? nil : .spring(duration: 0.32, bounce: 0.28), value: icon)
      .accessibilityHidden(true)
  }
}

struct ChangeEmblemButton: View {
  @ObservedObject var session: NotesSession
  let url: URL
  var folder = false
  var body: some View {
    Button(folder ? "Change folder icon…" : "Change note icon…", systemImage: "face.smiling") {
      session.emblemTarget = EmblemTarget(id: url, folder: folder)
    }
    Button(folder ? "Folder cover…" : "Page cover…", systemImage: "photo.on.rectangle") {
      session.coverTarget = EmblemTarget(id: url, folder: folder)
    }
  }
}
