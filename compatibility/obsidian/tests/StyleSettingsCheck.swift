import AppKit
import Foundation

@main struct StyleSettingsCheck {
  static func luminance(_ rgb: UInt32) -> Double {
    func channel(_ shift: UInt32) -> Double {
      let c = Double((rgb >> shift) & 0xFF) / 255
      return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0) + 0.05
  }

  @MainActor static func main() {
    let suite = "aether.style.test." + UUID().uuidString
    let first = UserDefaults(suiteName: suite)!
    defer { first.removePersistentDomain(forName: suite) }
    let vault = URL(fileURLWithPath: "/fixtures/First"), other = URL(fileURLWithPath: "/fixtures/Second")
    let legacy = Data(#"{"accent":"Indigo","measure":"Narrow","spacing":"Compact"}"#.utf8)
    let migrated = try! JSONDecoder().decode(VaultStyle.self, from: legacy)
    precondition(migrated.theme == nil && migrated.accent == .indigo)
    let all = NoteTheme.allCases
    precondition(all.count == 30 && Set(all.map { $0.design.lightPaper }).count == all.count)
    precondition(Set(all.map { $0.design.darkPaper }).count == all.count)
    precondition(Set(all.map { StudioLook(preset: $0).badge }).count == all.count)
    precondition(Set(all.map { StudioLook(preset: $0).icon("books.vertical") }).count == 6)
    precondition(Set(all.map { $0.design.ruling }).count == NoteTheme.Paper.allCases.count)
    precondition(Set(all.map { $0.design.lightDetail }).count >= 25)
    precondition(Set(all.map { StudioLook(preset: $0).taskOutline }).count == 5)
    precondition(NoteTheme.cycle(from: nil, by: 1) == all.first)
    precondition(NoteTheme.cycle(from: all.first, by: -1) == all.last)
    precondition(NoteTheme.cycle(from: all.last, by: 1) == all.first)
    precondition(NoteTheme.matching("mono grid") == [.blueprint])
    precondition(NoteTheme.matching("stars") == [.observatory])
    for family in NoteTheme.Collection.allCases {
      let members = NoteTheme.matching("", in: family)
      precondition(members.filter { $0.studio == nil }.count == 4, family.rawValue)
      let additions: [NoteTheme] = family == .sky ? [.blueHour] : (family == .play ? [.stickerBook] : [])
      precondition(members.filter { $0.studio != nil } == additions, family.rawValue)
    }
    for preset in all {
      let palette = preset.design
      precondition(luminance(palette.lightPaper) / luminance(palette.lightInk) >= 7)
      precondition(luminance(palette.darkInk) / luminance(palette.darkPaper) >= 7)
      precondition(luminance(palette.lightPaper) / luminance(palette.lightAccent) >= 4.5)
      precondition(luminance(palette.darkAccent) / luminance(palette.darkPaper) >= 4.5)
      precondition(luminance(palette.lightPaper) / luminance(palette.lightDetail) >= 4.5)
      precondition(luminance(palette.darkDetail) / luminance(palette.darkPaper) >= 4.5)
      let look = StudioLook(preset: preset)
      let controls = ["books.vertical", "folder.fill", "doc.text", "checklist", "square.and.pencil",
                      "sparkles", "point.3.connected.trianglepath.dotted", "calendar"]
      for identifier in [look.badge, look.taskOutline, look.taskOutline + ".fill"] + controls.map(look.icon) {
        precondition(NSImage(systemSymbolName: identifier, accessibilityDescription: nil) != nil, identifier)
      }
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
    print("PASS obsidian-style-settings \(all.count) themes, contrast, native symbols, vault-scoped tokens, reload and reset")
  }
}
