import Foundation

@main struct StyleSettingsCheck {
  static func main() {
    let suite = "aether.style.test." + UUID().uuidString
    let first = UserDefaults(suiteName: suite)!
    defer { first.removePersistentDomain(forName: suite) }
    let vault = URL(fileURLWithPath: "/fixtures/First"), other = URL(fileURLWithPath: "/fixtures/Second")
    let legacy = Data(#"{"accent":"Indigo","measure":"Narrow","spacing":"Compact"}"#.utf8)
    let migrated = try! JSONDecoder().decode(VaultStyle.self, from: legacy)
    precondition(migrated.theme == nil && migrated.accent == .indigo)
    precondition(NoteTheme.allCases.count == 24 && Set(NoteTheme.allCases.map { $0.design.lightPaper }).count == NoteTheme.allCases.count)
    for preset in NoteTheme.allCases {
      var chosen = VaultStyle()
      chosen.choose(preset)
      chosen.save(for: vault, defaults: first)
      precondition(VaultStyle.load(for: vault, defaults: first) == chosen)
      precondition(chosen.theme == preset && chosen.spacing == preset.design.spacing && chosen.measure == preset.design.measure)
    }
    var style = VaultStyle()
    style.accent = .teal; style.measure = .compact; style.spacing = .relaxed
    style.save(for: vault, defaults: first)
    let reopened = VaultStyle.load(for: vault, defaults: UserDefaults(suiteName: suite)!)
    precondition(reopened == style && reopened.measure.points == 530 && reopened.spacing.points == 12)
    precondition(VaultStyle.load(for: other, defaults: first) == VaultStyle())
    VaultStyle().save(for: vault, defaults: first)
    precondition(VaultStyle.load(for: vault, defaults: first) == VaultStyle())
    print("PASS obsidian-style-settings vault-scoped tokens, reload and reset")
  }
}
