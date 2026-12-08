import Foundation

struct VaultStyle: Codable, Equatable, Sendable {
  enum Accent: String, Codable, CaseIterable { case system = "System", indigo = "Indigo", teal = "Teal", orange = "Orange", rose = "Rose" }
  enum Measure: String, Codable, CaseIterable {
    case compact = "Narrow", normal = "Standard", generous = "Broad"
    var points: CGFloat { switch self { case .compact: 530; case .normal: 690; case .generous: 860 } }
  }
  enum Spacing: String, Codable, CaseIterable {
    case compact = "Compact", normal = "Standard", relaxed = "Relaxed"
    var points: CGFloat { switch self { case .compact: 3; case .normal: 6; case .relaxed: 12 } }
  }
  var accent: Accent = .system
  var measure: Measure = .normal
  var spacing: Spacing = .normal
  var theme: NoteTheme?

  mutating func choose(_ preset: NoteTheme) {
    theme = preset
    accent = .system
    measure = preset.design.measure
    spacing = preset.design.spacing
  }

  private static func key(_ vault: URL) -> String { "AetherNotes.vaultStyle." + vault.standardizedFileURL.path }
  init() {}
  static func load(for vault: URL, defaults: UserDefaults = .standard) -> Self {
    guard let data = defaults.data(forKey: key(vault)),
          let style = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
    return style
  }
  func save(for vault: URL, defaults: UserDefaults = .standard) {
    if self == Self() { defaults.removeObject(forKey: Self.key(vault)) }
    else if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key(vault)) }
  }
}
