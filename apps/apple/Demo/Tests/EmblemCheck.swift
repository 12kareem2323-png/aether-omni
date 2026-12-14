import AppKit

@main struct EmblemCheck {
  @MainActor static func main() throws {
    let fm = FileManager.default
    let root = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString, isDirectory: true)
    let suite = "EmblemCheck-" + UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite); try? fm.removeItem(at: root) }
    let folder = root.appendingPathComponent("Revision", isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = try NoteFiles.create(root, in: folder, name: "Lab", text: "# Lab\n\nA question.\n")
    let original = try Data(contentsOf: url)
    let first = PageEmblem(value: "👨🏽‍🎓", emoji: true)
    let symbol = PageEmblem(value: "gearshape.2.fill", emoji: false, tint: .rose)
    var icons = EmblemLibrary(vault: root, defaults: defaults)
    precondition(PageEmblem.validEmoji(first.value))
    precondition(!PageEmblem.validEmoji("1") && !PageEmblem.validEmoji("🙂🙂"))
    for favourite in PageEmblem.favourites { precondition(PageEmblem.validEmoji(favourite.icon.value), favourite.name) }
    for entry in PageEmblem.symbols {
      precondition(NSImage(systemSymbolName: entry.icon.value, accessibilityDescription: nil) != nil, entry.name)
    }
    let catalogue = PageEmblem.catalog(aliases: ["key":"🔑", "password_key":"🔑", "book":"📚", "planet":"🪐"])
    precondition(Set(catalogue.map(\.id)).count == catalogue.count)
    precondition(catalogue.first(where: { $0.matches("key password") })?.icon.value == "🔑")
    icons.set(first, for: url, defaults: defaults)
    icons.set(symbol, for: folder, defaults: defaults)
    let reopened = EmblemLibrary(vault: root, defaults: defaults)
    precondition(reopened[url] == first && reopened[folder] == symbol)
    let fork = root.appendingPathComponent("Other", isDirectory: true)
    precondition(EmblemLibrary(vault: fork, defaults: defaults).entries.isEmpty)
    let note = try NoteFiles.catalog(root).notes[0]
    let receipt = try VaultBin.store(note, in: root, expected: original, starred: false)
    let stashed = VaultBin.file(receipt, in: root)
    icons.move(url, to: stashed, defaults: defaults)
    precondition(icons[url] == nil && icons[stashed] == first)
    let restored = try VaultBin.restore(receipt, in: root)
    icons.move(stashed, to: restored, defaults: defaults)
    let raw = try Data(contentsOf: restored)
    precondition(raw == original && icons[url] == first)
    icons.set(nil, for: url, defaults: defaults)
    icons.set(symbol, for: root.appendingPathComponent("../unrelated"), defaults: defaults)
    precondition(icons.entries.count == 1 && EmblemLibrary(vault: root, defaults: defaults)[url] == nil)
    print("Icon catalogue, custom emoji, symbol availability, vault isolation, restore and byte-identical Markdown passed.")
  }
}
