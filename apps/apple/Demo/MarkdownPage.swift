import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MarkdownPage: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @State private var active: Int?
  @State private var draft = ""
  @State private var showBacklinks = false
  @FocusState private var inputFocused: Bool

  var body: some View {
    let blocks = MarkdownBlock.parse(session.text)
    ScrollViewReader { scroll in
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 8) {
          pageHeader
          ForEach(blocks) { block in
            blockRow(block)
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
    .padding(.bottom, 12)
  }

  @ViewBuilder private func blockRow(_ block: MarkdownBlock) -> some View {
    if active == block.id {
      VStack(alignment: .leading, spacing: 4) {
        TextField(
          "Type / for blocks",
          text: Binding(get: { draft }, set: { updateDraft($0) }),
          axis: .vertical
        )
        .textFieldStyle(.plain)
        .font(font(block.source))
        .focused($inputFocused)
        .padding(7)
        .background(Color.accentColor.opacity(0.07), in: RoundedRectangle(cornerRadius: 6))
        .accessibilityLabel("Edit block")
        .onKeyPress(.escape) {
          active = nil
          return .handled
        }
        .onKeyPress(keys: [.return]) { press in
          guard !press.modifiers.contains(.shift) else { return .ignored }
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
        }
      }
    } else if block.source.isEmpty {
      Button {
        active = block.id
      } label: {
        Text("Type / for blocks")
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
      .buttonStyle(.plain)
    } else {
      HStack(alignment: .top, spacing: 7) {
        Button {
          active = block.id
        } label: {
          Image(systemName: "pencil").font(.caption2).frame(width: 14, height: 19)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Edit block")
        .accessibilityLabel("Edit block")
        display(block)
          .frame(maxWidth: .infinity, alignment: .leading)
          .contentShape(Rectangle())
          .onTapGesture(count: 2) { edit(block) }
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
  }

  private var addMenu: some View {
    Menu("Add block", systemImage: "plus") {
      ForEach(BlockKind.allCases) { kind in
        Button(kind.rawValue, systemImage: kind.symbol) { append(kind) }
      }
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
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
    active = block.id
  }

  private func updateDraft(_ value: String, continueOnNextLine: Bool = false) {
    guard let active else { return }
    let source = session.text as NSString
    let range = NSRange(location: active, length: draft.utf16.count)
    guard NSMaxRange(range) <= source.length, source.substring(with: range) == draft else { return }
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
