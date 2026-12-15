import AppKit

@main enum FormatAndCoverCheck {
  @MainActor static func main() throws {
    let words = "Café 👩🏽‍💻 and tea"
    let target = "Café 👩🏽‍💻"
    let task = "\t* [X]  " + words
    let range = (task as NSString).range(of: target)
    let original = FormatEdit(source: task, selection: range)
    precondition(ParagraphStyle.task.applying(to: task, selection: range) == original)
    let bullet = ParagraphStyle.bullet.applying(to: task, selection: range)!
    precondition(bullet.source == "\t- " + words)
    precondition((bullet.source as NSString).substring(with: bullet.selection) == target)
    let updated = ParagraphStyle.subtitle.applying(to: bullet.source, selection: bullet.selection)!
    precondition(updated.source == "\t## " + words)
    precondition((updated.source as NSString).substring(with: updated.selection) == target)
    let numbered = "   14) One"
    precondition(ParagraphStyle.numbered.applying(to: numbered, selection: .init(location: 9, length: 0))?.source == numbered)
    for style in InlineStyle.allCases {
      let change = style.toggling(in: task, selection: range)!
      precondition((change.source as NSString).substring(with: change.selection) == target)
      let next = style.toggling(in: change.source, selection: change.selection)
      precondition(next == original, style.rawValue)
      precondition(style.toggling(in: task, selection: .init(location: 0, length: 0)) == nil)
      precondition(style.toggling(in: task, selection: .init(location: NSNotFound, length: 0)) == nil)
    }
    precondition(InlineStyle.bold.toggling(in: "one two", selection: .init(location: 0, length: 4))?.source == "**one** two")
    precondition(InlineStyle.italic.toggling(in: "**one**", selection: .init(location: 2, length: 3))?.source == "***one***")
    precondition(InlineStyle.bold.toggling(in: "a", selection: .init(location: 0, length: 24)) == nil)
    let all = "***énergie***"
    let span = FormattingSpan(all, selection: .init(location: 3, length: 7))!
    precondition(span.active == [.bold, .italic])
    precondition(InlineStyle.italic.toggling(in: all, selection: span.range)?.source == "**énergie**")
    precondition(InlineStyle.bold.toggling(in: all, selection: span.range)?.source == "*énergie*")
    precondition(FormattingSpan("a**text**", selection: .init(location: 3, length: 4))?.active == [.bold])
    precondition(FormattingSpan("   ", selection: .init(location: 1, length: 0)) == nil)
    precondition(FormattingSpan("**👨‍👩‍👧‍👦**", selection: .init(location: 3, length: 1)) == nil)
    precondition(InlineStyle.italic.toggling(in: "   *hi*  ", selection: .init(location: 0, length: 0))?.source == "   hi  ")
    precondition(InlineStyle.bold.toggling(in: "**one** two", selection: .init(location: 0, length: 8))?.source == "one two")
    let page = PageSnapshot("# Title\n\n" + task)
    let last = page.rows.last!
    precondition(page.row(at: last.id)?.source == task && page.row(at: last.id+1) == nil)

    let id = UUID().uuidString
    let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent(id, isDirectory: true)
    let suite = "CoverCheck-" + id
    let defaults = UserDefaults(suiteName: suite)!
    let folder = root.appendingPathComponent("One", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer {
      try? FileManager.default.removeItem(at: root)
      defaults.removePersistentDomain(forName: suite)
    }
    let note = try NoteFiles.create(root, in: folder, name: "Match", text: task)
    let bytes = try Data(contentsOf: note)
    let destination = root.appendingPathComponent("Two", isDirectory: true)
    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
    let twin = try NoteFiles.create(root, in: destination, name: "Match", text: "# Other title")
    let strange = try NoteFiles.create(root, in: destination, name: "A #1", text: "# Odd title")
    let files = [note, twin, strange].map { NoteFiles.describe($0, modified: Date()) }
    let wiki = WikiLinkIndex(vault: root, notes: files)
    let phrase = LinkPhrase(source: task, selection: range, offset: 15, revision: 6)!
    precondition(phrase.linking(to: files[1], from: note, in: wiki, current: task, revision: 7) == nil)
    precondition(phrase.linking(to: files[1], from: note, in: wiki, current: task + "!", revision: 6) == nil)
    precondition(phrase.linking(to: files[0], from: note, in: wiki, current: task, revision: 6) == nil)
    let link = phrase.linking(to: files[1], from: note, in: wiki, current: task, revision: 6)!
    precondition(link.source == "\t* [X]  [[Two/Match|" + target + "]] and tea")
    precondition((link.source as NSString).substring(from: link.selection.location) == " and tea")
    precondition(phrase.linking(to: files[2], from: note, in: wiki, current: task, revision: 6)?.source.contains(target) == true)
    for protected in ["[[test]]", "[test](url)", "![test](url)", "[a](https://test.com)", "\u{60}test\u{60}", "!test is an embed"] {
      precondition(LinkPhrase(source: protected, selection: (protected as NSString).range(of: "test"),
                              offset: 0, revision: 7) == nil)
    }
    var checklist = files[0]
    checklist.tasks = ChecklistProgress(in: MarkdownBlock.parse("- [x] Read\n- [ ] Make a graph\n- [ ] Submit"))
    precondition(NoteCardExcerpt(note: checklist, preferTask: true).text == "Make a graph")
    precondition(LibraryBrowser.Filter.remaining.includes(checklist, pins: []))
    precondition(!LibraryBrowser.Filter.complete.includes(checklist, pins: []))
    var covers = PageCovers(vault: root, defaults: defaults)
    precondition(covers.art(for: note) == nil)
    covers.set(.fjord, for: folder, defaults: defaults)
    precondition(covers.art(for: note) == .fjord)
    covers.set(.plain, for: note, defaults: defaults)
    precondition(covers.art(for: note) == nil)
    covers.set(nil, for: note, defaults: defaults)
    precondition(covers.art(for: note) == .fjord)
    covers.set(.waves, for: note, defaults: defaults)
    precondition(PageCovers(vault: root, defaults: defaults).art(for: note) == .waves)
    let other = root.deletingLastPathComponent().appendingPathComponent(id+"-2")
    covers.set(.ember, for: other, defaults: defaults)
    precondition(covers[other] == nil)
    precondition(PageCovers(vault: folder, defaults: defaults).art(for: note) == nil)
    precondition(EmblemLibrary(vault: root, defaults: defaults).entries.isEmpty)
    let bin = root.appendingPathComponent(".aether/trash/id/Match.md")
    covers.move(note, to: bin, defaults: defaults)
    precondition(covers[note] == nil && covers[bin] == .waves)
    covers.move(bin, to: note, defaults: defaults)
    precondition(covers[note] == .waves)
    let readBack = try Data(contentsOf: note)
    precondition(bytes == readBack)
    precondition(Set(PageCover.pictures.map(\.title)).count == 8)
    for cover in PageCover.pictures { precondition(cover.palette.count == 7) }
    print("Formatted Unicode text retained selection, markers and checks. Eight covers, inheritance, local save, recovery and byte equality passed.")
  }
}
