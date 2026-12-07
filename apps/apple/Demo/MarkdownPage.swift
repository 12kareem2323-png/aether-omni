import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MarkdownPage: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @State private var active: Int?
  @State private var draft = ""
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var selection: TextSelection?
  @State private var hovered: Int?
  @State private var suggestion = 0
  @State private var hideSuggestions = false
  @State private var showBacklinks = false
  @State private var blockMotion: BlockDragAppearance = .idle
  @FocusState private var inputFocused: Bool

  var body: some View {
    let blocks = MarkdownBlock.parse(session.text)
    let headings = blocks.filter { !$0.isCode && $0.source.firstMatch(of: /^#{1,6}\s+\S/) != nil }
    let firstEmpty =
      blocks.allSatisfy { $0.source.trimmingCharacters(in: .whitespaces).isEmpty }
      ? blocks.first?.id : nil
    ScrollViewReader { scroll in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 6) {
          ForEach(blocks) { block in
            blockRow(block, showPrompt: block.id == firstEmpty)
              .modifier(BlockDragRow(offset: block.id, appearance: $blockMotion))
              .anchorPreference(key: NoteRowAnchors.self, value: .bounds) { [block.id: $0] }
              .id(block.id)
          }
          addMenu
          DisclosureGroup("Backlinks", isExpanded: $showBacklinks) {
            if showBacklinks { backlinks }
          }
          .font(.subheadline.weight(.medium))
          .padding(.top, 24)
        }
        .frame(maxWidth: 690, alignment: .leading)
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
      .defaultScrollAnchor(.top)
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
        if let id {
          scroll.scrollTo(id, anchor: nil)
          inputFocused = true
        }
      }
    }
  }

  private var pageHeader: some View {
    HStack(spacing: 7) {
      Image(systemName: "doc.text").foregroundStyle(Color.accentColor)
      Text(note.deletingLastPathComponent().lastPathComponent).lineLimit(1)
      Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
      Text(session.title).lineLimit(1)
    }
    .font(.caption.weight(.medium))
    .foregroundStyle(.secondary)
  }

  @ViewBuilder private func blockRow(_ block: MarkdownBlock, showPrompt: Bool) -> some View {
    if active == block.id {
      VStack(alignment: .leading, spacing: 4) {
        TextField(
          "Type / for blocks",
          text: Binding(get: { draft }, set: { updateDraft($0) }),
          selection: $selection, axis: .vertical
        )
        .textFieldStyle(.plain)
        .font(font(block.source))
        .focused($inputFocused)
        .padding(7)
        .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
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
          guard !press.modifiers.contains(.shift) else { return .ignored }
          if completion != nil, !block.isCode {
            session.pickPage.send(.link)
            return .handled
          }
          if block.source.isEmpty {
            active = nil
          } else {
            let newline =
              block.separator.isEmpty
              ? (session.text.contains("\r\n") ? "\r\n" : "\n") : block.separator
            updateDraft(draft + newline, continueOnNextLine: true)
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
        display(block)
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
          .onTapGesture(count: 2) { edit(block) }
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
      Toggle(
        isOn: Binding(
          get: { checked },
          set: { newValue in
            session.replace(block, with: (newValue ? "- [x] " : "- [ ] ") + line.dropFirst(6))
          })
      ) { inline(String(line.dropFirst(6))) }
      .toggleStyle(.checkbox)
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
    if line.hasPrefix("# ") { return .system(size: 35, weight: .bold) }
    if line.hasPrefix("## ") { return .title2.weight(.semibold) }
    if line.hasPrefix("###") { return .headline }
    return .body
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

  private var slashPalette: some View {
    let query = draft.dropFirst().trimmingCharacters(in: .whitespaces)
    let matches = BlockKind.allCases.filter {
      query.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(query)
    }
    return VStack(alignment: .leading, spacing: 1) {
      ForEach(matches) { kind in
        Button {
          updateDraft(kind.markdown)
          if kind == .divider { active = nil } else { inputFocused = true }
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
        Button(kind.rawValue, systemImage: kind.symbol) { append(kind) }
      }
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
    .padding(.horizontal, 9).padding(.vertical, 4)
    .workspaceGlass(radius: 10)
    .padding(.top, 10)
  }

  private func append(_ kind: BlockKind) {
    let existing = session.text
    let ending =
      existing.last?.isNewline == true || existing.isEmpty
      ? "" : (existing.contains("\r\n") ? "\r\n" : "\n")
    let index = existing.utf16.count + ending.utf16.count
    session.changeText(existing + ending + kind.markdown)
    draft = kind.markdown
    active = kind == .divider ? nil : index
  }

  private func edit(_ block: MarkdownBlock) {
    draft = block.source
    hideSuggestions = false
    selection = nil
    active = block.id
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
    inputFocused = true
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
