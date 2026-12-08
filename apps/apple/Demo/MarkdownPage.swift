import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MarkdownPage: View {
  @ObservedObject var session: NotesSession
  let note: URL
  let typeface: PageTypeface
  let wide: Bool
  @State private var active: Int?
  @State private var draft = ""
  @State private var namingTitle: Int?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var selection: TextSelection?
  @State private var hovered: Int?
  @State private var suggestion = 0
  @State private var hideSuggestions = false
  @State private var showBacklinks = false
  @State private var blockMotion: BlockDragAppearance = .idle
  @FocusState private var focusedBlock: Int?

  var body: some View {
    let blocks = MarkdownBlock.parse(session.text)
    let queries = VaultQuery.fences(in: blocks)
    let headings = blocks.filter { !$0.isCode && $0.source.firstMatch(of: /^#{1,6}\s+\S/) != nil }
    let firstEmpty =
      blocks.allSatisfy { $0.source.trimmingCharacters(in: .whitespaces).isEmpty }
      ? blocks.first?.id : nil
    ScrollViewReader { scroll in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: session.vaultStyle.spacing.points) {
          ForEach(blocks) { block in
            if let query = queries[block.id] {
              VaultQueryResults(session: session, query: query)
            }
            blockRow(block, showPrompt: block.id == firstEmpty)
              .modifier(BlockDragRow(offset: block.id, appearance: $blockMotion))
              .anchorPreference(key: NoteRowAnchors.self, value: .bounds) { [block.id: $0] }
              .id(block.id)
          }
          addMenu
          ClassBriefCard(session: session, note: note)
          DisclosureGroup("Backlinks", isExpanded: $showBacklinks) {
            if showBacklinks { backlinks }
          }
          .font(.subheadline.weight(.medium))
          .padding(.top, 24)
        }
        .frame(maxWidth: wide ? .infinity : session.vaultStyle.measure.points, alignment: .leading)
        .padding(.horizontal, 34)
        .padding(.vertical, 34)
        .frame(maxWidth: .infinity)
      }
      .modifier(InlineBlockMoves(session: session, note: note, appearance: $blockMotion))
      .safeAreaInset(edge: .top, spacing: 0) {
        HStack {
          pageHeader
          Spacer(minLength: 12)
          if !headings.isEmpty {
            Menu("Outline", systemImage: "list.bullet.indent") {
              ForEach(headings) { heading in
                Button(
                  String(
                    heading.source.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces))
                ) {
                  withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                    scroll.scrollTo(heading.id, anchor: .top)
                  }
                }
              }
            }
            .menuStyle(.borderlessButton).fixedSize().help("Jump to a heading")
          }
          DocumentStatus(session: session, note: note)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .workspaceGlass(radius: 14)
        .padding(.horizontal, 10).padding(.vertical, 5)
      }
      .font(.system(.body, design: typeface.design))
      .defaultScrollAnchor(.top)
      .onReceive(session.pageCommands) { handle($0) }
      .onAppear {
        if session.firstTypingNote == note, let title = blocks.first {
          session.firstTypingNote = nil
          namingTitle = title.id
          draft = title.source
          active = title.id
        }
      }
      .onDisappear { session.hasActiveParagraph = false }
      .environment(\.openURL, OpenURLAction { url in open(url) })
      .onChange(of: session.anchor, initial: true) { _, anchor in
        guard let anchor else { return }
        if let block = blocks.first(where: {
          $0.anchor?.localizedCaseInsensitiveCompare(anchor) == .orderedSame
        }) {
          scroll.scrollTo(block.id, anchor: .top)
        }
        session.anchor = nil
      }
      .onChange(of: session.arrangementRevision) { _, _ in
        active = nil
        selection = nil
        draft = ""
      }
      .onChange(of: active) { _, id in
        if namingTitle != id { namingTitle = nil }
        session.hasActiveParagraph = id != nil
        if let id {
          scroll.scrollTo(id, anchor: nil)
          focusedBlock = id
        }
      }
    }
  }

  private var pageHeader: some View {
    HStack(spacing: 7) {
      Image(systemName: "doc.text").foregroundStyle(session.vaultStyle.effectiveAccent)
      Text(note.deletingLastPathComponent().lastPathComponent).lineLimit(1)
      Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
      Text(session.title).lineLimit(1)
    }
    .font(.caption.weight(.medium))
    .foregroundStyle(.secondary)
  }

  @ViewBuilder private func blockRow(_ block: MarkdownBlock, showPrompt: Bool) -> some View {
    if active == block.id, namingTitle == block.id {
      TextField("Page title", text: Binding(
        get: { String(draft.dropFirst(2)) },
        set: { updateDraft("# " + $0) }
      ))
      .textFieldStyle(.plain)
      .font(font("# "))
      .focused($focusedBlock, equals: block.id)
      .padding(.leading, 21)
      .accessibilityLabel("Page title")
      .onAppear { focusedBlock = block.id }
      .onSubmit {
        namingTitle = nil
        splitParagraph(block, at: NSRange(location: draft.utf16.count, length: 0))
      }
      .onExitCommand { active = nil }
    } else if active == block.id {
      VStack(alignment: .leading, spacing: 4) {
        TextField(
          "Type / for blocks",
          text: Binding(get: { draft }, set: { updateDraft($0) }),
          selection: $selection, axis: .vertical
        )
        .textFieldStyle(.plain)
        .font(font(block.source))
        .focused($focusedBlock, equals: block.id)
        .onAppear {
          // The previous field is removed when Return splits a paragraph.
          // Request focus after the new native field joins the responder chain.
          let id = block.id
          Task { @MainActor in
            await Task.yield()
            if active == id { focusedBlock = id }
          }
        }
        .padding(.leading, 21)
        .padding(.vertical, 2)
        .accessibilityLabel("Edit block")
        .onKeyPress(.escape) {
          if completion != nil { hideSuggestions = true } else { active = nil }
          return .handled
        }
        .onKeyPress(.downArrow) {
          guard completion != nil && !block.isCode else { return .ignored }
          suggestion += 1
          return .handled
        }
        .onKeyPress(.upArrow) {
          guard completion != nil && !block.isCode else { return .ignored }
          suggestion -= 1
          return .handled
        }
        .onKeyPress(keys: [.return]) { press in
          guard press.modifiers.intersection([.shift, .option, .command, .control]).isEmpty else { return .ignored }
          if completion != nil, !block.isCode {
            session.pickPage.send(.link)
            return .handled
          }
          if !block.isCode, draft.hasPrefix("/"), let kind = slashMatches.first {
            insert(kind, replacingSlash: true)
          } else {
            splitParagraph(block)
          }
          return .handled
        }
        if block.source.hasPrefix("/"), !block.isCode {
          slashPalette
        } else if let completion, !block.isCode {
          PageFinder(
            session: session, query: completion.query, compact: true, selected: $suggestion
          ) { page in
            insertLink(page)
          }
          .padding(6)
          .workspaceGlass(radius: 11)
          .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -3)))
        }
      }
      .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: completion != nil)
    } else if !block.isCode, let vault = session.vault,
      let board = VelinBoardLink.resolve(block.source, in: vault, beside: note) {
      VelinBoardEmbed(url: board).id(board)
    } else if block.source.isEmpty {
      Button {
        edit(block)
      } label: {
        if showPrompt {
          Text("Start writing, or type / for blocks")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
          Color.clear.frame(maxWidth: .infinity).frame(height: 5).contentShape(Rectangle())
        }
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Edit blank line")
    } else {
      HStack(alignment: .top, spacing: 7) {
        Button {
          edit(block)
        } label: {
          Image(systemName: "pencil").font(.caption2).frame(width: 14, height: 19)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Edit block")
        .accessibilityLabel("Edit block")
        .opacity(hovered == block.id ? 1 : 0.25)
        if block.isCode || block.source.contains("](") || block.source.contains("[[")
          || block.source.hasPrefix("- [") {
          display(block).frame(maxWidth: .infinity, alignment: .leading)
        } else {
          display(block)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { edit(block, mouse: NSEvent.mouseLocation) }
        }
      }
      .onHover { inside in
        if inside { hovered = block.id } else if hovered == block.id { hovered = nil }
      }
    }
  }

  @ViewBuilder private func display(_ block: MarkdownBlock) -> some View {
    let line = block.source
    if block.isCode {
      Text(line).font(.system(.callout, design: .monospaced))
        .textSelection(.enabled)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 4))
    } else if let image = localImage(line) {
      Image(nsImage: image.0).resizable().scaledToFit()
        .frame(maxHeight: 350)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .accessibilityLabel(image.1)
    } else if let heading = line.firstMatch(of: /^(#{1,6}) (.*)$/) {
      inline(String(heading.output.2)).font(font(line)).accessibilityAddTraits(.isHeader)
    } else if line.hasPrefix("- [ ] ") || line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") {
      let checked = !line.hasPrefix("- [ ] ")
      HStack(alignment: .firstTextBaseline, spacing: 7) {
        Toggle(String(line.dropFirst(6)), isOn: Binding(
          get: { checked },
          set: { newValue in
            session.replace(block, with: (newValue ? "- [x] " : "- [ ] ") + line.dropFirst(6))
          })
        ).toggleStyle(.checkbox).labelsHidden()
        inline(String(line.dropFirst(6)))
          .strikethrough(checked)
          .foregroundStyle(checked ? AnyShapeStyle(.secondary) : AnyShapeStyle(.foreground))
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
          .onTapGesture { edit(block, mouse: NSEvent.mouseLocation) }
      }
    } else if line.hasPrefix("> ") {
      inline(String(line.dropFirst(2)))
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    } else if line == "***" || line == "---" {
      Divider().padding(.vertical, 7)
    } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
      inline("•  " + line.dropFirst(2))
    } else {
      inline(line)
    }
  }

  private func localImage(_ line: String) -> (NSImage, String)? {
    guard let vault = session.vault,
      let match = line.firstMatch(of: /^!\[([^\]]*)\]\((.+)\)$/)
    else { return nil }
    let raw = String(match.output.2).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
    guard let path = URLComponents(string: raw), path.scheme == nil, path.host == nil,
      let asset = NoteFiles.localAttachment(path.path, beside: note, in: vault),
      (try? asset.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? .max) ?? .max <= 20_000_000,
      let type = UTType(filenameExtension: asset.pathExtension), type.conforms(to: .image),
      let image = NSImage(contentsOf: asset)
    else { return nil }
    let label = String(match.output.1)
    return (image, label.isEmpty ? asset.lastPathComponent : label)
  }

  private func font(_ line: String) -> Font {
    if line.hasPrefix("# ") { return .system(size: 34, weight: .bold, design: typeface.design) }
    if line.hasPrefix("## ") { return .system(.title2, design: typeface.design, weight: .semibold) }
    if line.hasPrefix("###") { return .system(.headline, design: typeface.design) }
    return .system(.body, design: typeface.design)
  }

  private func inline(_ value: String) -> Text {
    let source = WikiLink.preview(value)
    if let styled = try? AttributedString(
      markdown: source, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
    {
      return Text(styled)
    }
    return Text(value)
  }

  private var slashMatches: [BlockKind] {
    let query = draft.dropFirst().trimmingCharacters(in: .whitespaces)
    return BlockKind.allCases.filter {
      query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query)
        || ($0 == .task && "checklist".localizedCaseInsensitiveContains(query))
    }
  }

  private var slashPalette: some View {
    return VStack(alignment: .leading, spacing: 1) {
      ForEach(slashMatches) { kind in
        Button {
          insert(kind, replacingSlash: true)
        } label: {
          Label(kind.rawValue, systemImage: kind.symbol)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
        }
        .buttonStyle(.borderless)
      }
    }
    .padding(6)
    .workspaceGlass(radius: 11)
  }

  private var addMenu: some View {
    Menu("Add block", systemImage: "plus") {
      ForEach(BlockKind.allCases) { kind in
        Button(kind.rawValue, systemImage: kind.symbol) { insert(kind) }
      }
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
    .padding(.horizontal, 9).padding(.vertical, 4)
    .workspaceGlass(radius: 10)
    .padding(.top, 10)
  }

  private var lineEnding: String {
    session.text.first(where: \.isNewline).map { String($0) } ?? "\n"
  }

  private func handle(_ action: StudioCommand) {
    switch action {
    case .insert(let kind): insert(kind)
    case .markup(let value): put(value, editAfter: false)
    case .format(let style):
      guard active != nil else { return }
      updateDraft(style.applying(to: draft))
      setCaret(NSRange(location: draft.utf16.count, length: 0))
    case .inline(let style):
      guard active != nil else { return }
      let original = draft as NSString
      var range = selectedRange
      if range.length == 0 { range = NSRange(location: 0, length: original.length) }
      let selected = original.substring(with: range)
      let marker = style.marker
      let wrapped = selected.hasPrefix(marker) && selected.hasSuffix(marker)
        && selected.count >= 2 * marker.count
      let value = wrapped ? String(selected.dropFirst(marker.count).dropLast(marker.count))
        : marker + selected + marker
      updateDraft(original.replacingCharacters(in: range, with: value))
      setCaret(NSRange(location: range.location + (wrapped ? 0 : marker.utf16.count),
                      length: wrapped ? value.utf16.count : selected.utf16.count))
    case .attach, .linkBoard:
      guard let vault = session.vault else { return }
      let panel = NSOpenPanel()
      panel.canChooseDirectories = false
      if case .linkBoard = action {
        panel.allowedContentTypes = ["engboard", "kadboard", "excalidraw"].compactMap { UTType(filenameExtension: $0) }
        panel.message = "Choose a Velin board or an Excalidraw drawing. External boards are copied into this vault. Excalidraw drawings open as new Velin boards."
      }
      guard panel.runModal() == .OK, let picked = panel.url else { return }
      do {
        let markup: String
        if case .linkBoard = action {
          markup = try VelinBoardLink.importBoard(from: picked, in: vault, beside: note)
        } else {
          markup = try NoteFiles.attach(picked, to: note, in: vault)
        }
        put(markup, editAfter: false)
      } catch { session.error = error.localizedDescription }
    }
  }

  private func insert(_ kind: BlockKind, replacingSlash: Bool = false) {
    var value = kind.markdown.replacingOccurrences(of: "\n", with: lineEnding)
    if kind == .whiteboard {
      guard let vault = session.vault else { return }
      do { value = try VelinBoardLink.create(in: vault, beside: note) }
      catch { session.error = error.localizedDescription; return }
    }
    put(value, editAfter: ![.whiteboard, .table, .code, .divider].contains(kind), replacingSlash: replacingSlash)
  }

  private func put(_ value: String, editAfter: Bool, replacingSlash: Bool = false) {
    let source = session.text as NSString
    let rows = MarkdownBlock.parse(session.text)
    let row = rows.first { $0.id == active }
    let ending = lineEnding
    let range: NSRange
    let prefix: String
    if let row, replacingSlash || row.source.isEmpty {
      range = row.range
      prefix = ""
    } else if let row {
      // Insert outside a whole checklist, code fence, table or wrapped paragraph.
      let group = PageArrangement(source: session.text).summaries().first {
        Int($0.firstLineOffset) <= row.id && row.id <= Int($0.lastLineOffset)
      }
      let last = group.flatMap { group in rows.first { $0.id == Int(group.lastLineOffset) } } ?? row
      range = NSRange(location: NSMaxRange(last.range), length: 0)
      prefix = ending
    } else {
      range = NSRange(location: source.length, length: 0)
      prefix = session.text.isEmpty || session.text.last?.isNewline == true ? "" : ending
    }
    session.changeText(source.replacingCharacters(in: range, with: prefix + value))
    draft = editAfter ? value : ""
    active = editAfter ? range.location + prefix.utf16.count : nil
    if editAfter { setCaret(NSRange(location: value.utf16.count, length: 0)) }
  }

  private var selectedRange: NSRange {
    if let view = NSApp.keyWindow?.firstResponder as? NSTextView, view.string == draft {
      let range = view.selectedRange()
      if range.location != NSNotFound && NSMaxRange(range) <= draft.utf16.count { return range }
    }
    if let selection, case .selection(let range) = selection.indices,
      range.lowerBound >= draft.startIndex, range.upperBound <= draft.endIndex {
      return NSRange(range, in: draft)
    }
    return NSRange(location: draft.utf16.count, length: 0)
  }

  private func splitParagraph(_ block: MarkdownBlock, at caret: NSRange? = nil) {
    let source = session.text as NSString
    let current = NSRange(location: block.id, length: draft.utf16.count)
    guard active == block.id, NSMaxRange(current) <= source.length,
      source.substring(with: current).utf8.elementsEqual(draft.utf8)
    else { return }
    let range = caret ?? selectedRange
    let line = draft as NSString
    let left = line.substring(to: range.location)
    let right = line.substring(from: NSMaxRange(range))
    let next = block.isCode ? "" : WritingContinuation.prefix(for: left)
    if !next.isEmpty, left.trimmingCharacters(in: .whitespaces) == draft.trimmingCharacters(in: .whitespaces),
      left.firstMatch(of: /^\s*(?:[-*+]\s+(?:\[[ xX]\])?|\d+[.)])\s*$/) != nil {
      updateDraft("")
      return
    }
    let ending = block.separator.isEmpty ? lineEnding : block.separator
    // A blank Markdown line separates independent prose blocks in other vault editors too.
    let keepTogether = block.isCode || !next.isEmpty || left.isEmpty
      || left.firstMatch(of: /^\s*(?:#{1,6}\s|>|\|)/) != nil
    let separator = keepTogether ? ending : ending + ending
    // The SwiftUI row captured by the Return key can predate the final keystroke.
    let updated = source.replacingCharacters(in: current, with: left + separator + next + right)
    session.changeText(updated)
    active = block.id + left.utf16.count + separator.utf16.count
    draft = next + right
    setCaret(NSRange(location: next.utf16.count, length: 0))
  }

  private func edit(_ block: MarkdownBlock, mouse: NSPoint? = nil, selected: NSRange? = nil) {
    draft = block.source
    hideSuggestions = false
    active = block.id
    setCaret(selected ?? NSRange(location: block.length, length: 0), mouse: mouse)
  }

  private func setCaret(_ range: NSRange, mouse: NSPoint? = nil) {
    guard let id = active else { return }
    let expectedDraft = draft
    focusedBlock = active
    Task { @MainActor in
      await Task.yield()
      guard active == id, draft == expectedDraft, NSMaxRange(range) <= draft.utf16.count else { return }
      var actual = range
      if let view = NSApp.keyWindow?.firstResponder as? NSTextView, view.string == draft {
        if let mouse, let window = view.window {
          let point = view.convert(window.convertPoint(fromScreen: mouse), from: nil)
          actual = NSRange(location: min(view.characterIndexForInsertion(at: point), draft.utf16.count), length: 0)
        }
        view.setSelectedRange(actual)
      }
      if let selected = Range(actual, in: draft) {
        selection = selected.isEmpty ? TextSelection(insertionPoint: selected.lowerBound) : TextSelection(range: selected)
      }
    }
  }

  private var completion: WikiCompletion? {
    guard active != nil, !hideSuggestions else { return nil }
    let caret: String.Index
    if let selection {
      guard case .selection(let range) = selection.indices, range.isEmpty,
        range.lowerBound >= draft.startIndex, range.lowerBound <= draft.endIndex
      else { return nil }
      caret = range.lowerBound
    } else {
      caret = draft.endIndex
    }
    return WikiCompletion.at(caret, in: draft)
  }

  private func insertLink(_ page: NoteFile) {
    guard let vault = session.vault, let completion else { return }
    let index = WikiLinkIndex(vault: vault, notes: session.catalog.notes)
    let link = WikiCompletion.link(to: page, from: note, in: index)
    let prefix = draft[..<completion.range.lowerBound]
    let value = String(prefix) + link + draft[completion.range.upperBound...]
    let offset = prefix.utf16.count + link.utf16.count
    updateDraft(value)
    selection = TextSelection(insertionPoint: String.Index(utf16Offset: offset, in: value))
    focusedBlock = active
  }

  private func updateDraft(_ value: String, continueOnNextLine: Bool = false) {
    guard let active else { return }
    let source = session.text as NSString
    let range = NSRange(location: active, length: draft.utf16.count)
    guard NSMaxRange(range) <= source.length, source.substring(with: range) == draft else { return }
    hideSuggestions = false
    draft = value
    session.changeText(source.replacingCharacters(in: range, with: value))
    if continueOnNextLine {
      draft = ""
      self.active = range.location + value.utf16.count
    } else if value.contains(where: \.isNewline) {
      self.active = nil
    }
  }

  @ViewBuilder private var backlinks: some View {
    let linked = session.backlinks
    if linked.isEmpty {
      Text("No notes link here yet.").foregroundStyle(.secondary).padding(.top, 5)
    } else {
      ForEach(linked) { page in
        Button(page.title, systemImage: "arrow.up.left") { session.openLinkedPage(page.url) }
          .buttonStyle(.link)
          .padding(.vertical, 3)
      }
    }
  }

  private func open(_ url: URL) -> OpenURLAction.Result {
    if url.scheme == "aether-note",
      let entries = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
      let target = entries.first(where: { $0.name == "target" })?.value
    {
      session.follow(target, anchor: entries.first(where: { $0.name == "anchor" })?.value)
      return .handled
    }
    if ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") {
      return .systemAction
    }
    if url.scheme == nil,
      let relative = URLComponents(url: url, resolvingAgainstBaseURL: false)
    {
      let path = relative.path
      if path.isEmpty || path.lowercased().hasSuffix(".md") {
        let target = path.isEmpty || path.hasPrefix("/") ? path : "./" + path
        session.follow(target, anchor: relative.fragment)
        return .handled
      }
      if let vault = session.vault,
        let asset = NoteFiles.localAttachment(path, beside: note, in: vault)
      {
        NSWorkspace.shared.activateFileViewerSelecting([asset])
        return .handled
      }
    }
    return .discarded
  }
}
