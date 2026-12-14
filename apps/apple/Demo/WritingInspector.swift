import AppKit
import SwiftUI

enum StudioTab: String, CaseIterable { case insert = "Insert", format = "Format", style = "Style", info = "Info" }
enum StudioCommand {
  case insert(BlockKind), format(ParagraphStyle), inline(InlineStyle), attach, linkBoard, markup(String)
}
enum ParagraphStyle: String, CaseIterable {
  case title = "Title", subtitle = "Subtitle", heading = "Heading", body = "Body", quote = "Quote"
  case bullet = "Bullets", task = "Checklist", numbered = "Numbers"
  var prefix: String {
    switch self {
    case .title: "# "; case .subtitle: "## "; case .heading: "### "; case .body: ""
    case .quote: "> "; case .bullet: "- "; case .task: "- [ ] "; case .numbered: "1. "
    }
  }
  func applying(to text: String) -> String {
    let marker = text.firstMatch(of: /^(?:#{1,6}\s+|[-*+]\s+\[[xX ]\]\s+|[-*+]\s+|\d+[.)]\s+|>\s?)/)
    return prefix + (marker.map { String(text[$0.range.upperBound...]) } ?? text)
  }
}
enum InlineStyle: String, CaseIterable {
  case bold = "Bold", italic = "Italic", strike = "Strikethrough", code = "Inline code"
  var marker: String { switch self { case .bold: "**"; case .italic: "*"; case .strike: "~~"; case .code: "\u{60}" } }
  var symbol: String { switch self { case .bold: "bold"; case .italic: "italic"; case .strike: "strikethrough"; case .code: "chevron.left.forwardslash.chevron.right" } }
}

enum PageTypeface: String, CaseIterable {
  case vault = "Vault", system = "System", serif = "Serif", mono = "Mono", round = "Round"
  func resolved(in theme: NoteTheme?) -> Self { self == .vault ? theme?.typeface ?? .system : self }
  var design: Font.Design {
    switch self { case .vault, .system: .default; case .serif: .serif; case .mono: .monospaced; case .round: .rounded }
  }
}
enum PagePaper: String, CaseIterable {
  case automatic = "System", warm = "Paper", midnight = "Ink"
  func appearance(dark: Bool, theme: NoteTheme? = nil) -> (paper: Color, ink: Color) {
    switch self {
    case .automatic: (theme?.paper ?? NotebookPalette.paper, theme?.ink ?? NotebookPalette.ink)
    case .warm: dark ? (Color(red: 0.16, green: 0.14, blue: 0.12), Color(red: 0.96, green: 0.89, blue: 0.78))
      : (Color(red: 0.98, green: 0.96, blue: 0.91), Color(red: 0.21, green: 0.17, blue: 0.13))
    case .midnight: (Color(red: 0.09, green: 0.12, blue: 0.17), Color(red: 0.90, green: 0.93, blue: 0.96))
    }
  }
}

enum WorkspaceTheme: String, CaseIterable {
  case system = "System", light = "Light", dark = "Dark"
  var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

struct WritingInspector: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @Binding var typeface: PageTypeface
  @Binding var paper: PagePaper
  @Binding var wide: Bool
  @AppStorage("AetherNotes.workspaceTheme") private var theme = WorkspaceTheme.system
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.undoManager) private var undo
  @State private var tab = StudioTab.insert
  @State private var filter = ""
  @Environment(\.colorScheme) private var scheme
  private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      StudioTabs(items: StudioTab.allCases, selected: $tab, title: { $0.rawValue })
        .padding(.horizontal, 10).padding(.vertical, 12)
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          switch tab {
          case .insert: insertTools
          case .format: formatTools
          case .style: styleTools
          case .info: infoTools
          }
        }.id(tab).transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 3)))
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
      }
      Divider()
      HStack {
        Button("Ask tutor", systemImage: session.vaultStyle.look.icon("sparkles")) { session.openTutor() }
          .help("Ask about this note or try a worked example (⇧⌘J)")
        Spacer()
        Button("Class session", systemImage: "waveform") { session.showingLecture = true }
          .help("Record a class or combine a transcript with this note")
      }.buttonStyle(.borderless).padding(14)
    }
    .modifier(StudioSurface(radius: session.vaultStyle.look.radius))
  }

  private var insertTools: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack(spacing: 7) {
        Image(systemName: "magnifyingglass").font(.callout).foregroundStyle(.secondary)
        TextField("Find a block", text: $filter).textFieldStyle(.plain)
        if !filter.isEmpty {
          Button("Clear", systemImage: "xmark.circle.fill") { filter = "" }
            .buttonStyle(.plain).labelStyle(.iconOnly)
        }
      }.padding(.vertical, 8).padding(.horizontal, 11)
        .background(.primary.opacity(0.065), in: Capsule())
      let groups: [(String, [BlockKind])] = [
        ("Writing", [.text, .heading, .task, .bullet, .numbered, .quote]),
        ("Study", [.definition, .example, .recall, .diagram, .illustration, .browser]),
        ("Drawing & media", [.whiteboard]), ("Structure", [.table, .code, .divider])
      ]
      ForEach(groups, id: \.0) { name, kinds in
        let matches = kinds.filter { filter.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(filter) }
        if !matches.isEmpty || (name == "Drawing & media" && showAttachments) {
          label(name)
          LazyVGrid(columns: columns, spacing: 8) {
            ForEach(matches) { kind in
              tile(kind.rawValue, symbol: kind.symbol, tint: kind.tint) { session.pageCommands.send(.insert(kind)) }
            }
            if name == "Drawing & media" && showAttachments {
              tile("File", symbol: "paperclip", tint: .blue) { session.pageCommands.send(.attach) }
            }
          }
        }
      }
      if filter.isEmpty || ["link", "import", "Velin board", "Excalidraw"].contains(where: { $0.localizedCaseInsensitiveContains(filter) }) {
        Button("Link or import a board…", systemImage: "link") { session.pageCommands.send(.linkBoard) }
          .buttonStyle(.link)
      }
    }
  }

  private var showAttachments: Bool {
    filter.isEmpty || ["File", "Image"].contains { $0.localizedCaseInsensitiveContains(filter) }
  }

  private var formatTools: some View {
    VStack(alignment: .leading, spacing: 14) {
      label("Paragraph")
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 85))], spacing: 7) {
        ForEach(ParagraphStyle.allCases, id: \.self) { style in
          Button(style.rawValue) { session.pageCommands.send(.format(style)) }
            .frame(maxWidth: .infinity, minHeight: 30).buttonStyle(.bordered).lineLimit(1)
        }
      }
      label("Text")
      HStack {
        ForEach(InlineStyle.allCases, id: \.self) { style in
          Button(style.rawValue, systemImage: style.symbol) { session.pageCommands.send(.inline(style)) }
            .labelStyle(.iconOnly).help(style.rawValue)
        }
      }
      .disabled(!session.hasActiveParagraph)
      if !session.hasActiveParagraph { Text("Choose a style to start a paragraph.").font(.callout).foregroundStyle(.secondary) }
    }
  }

  private var styleTools: some View {
    VStack(alignment: .leading, spacing: 15) {
      let colors = paper.appearance(dark: scheme == .dark, theme: session.vaultStyle.theme)
      VStack(alignment: .leading, spacing: 7) {
        Text(session.vaultStyle.theme?.emblem ?? "📓").font(.title2)
        Text(session.title).font(.system(.title3, design: typeface.resolved(in: session.vaultStyle.theme).design, weight: .semibold)).lineLimit(2)
        ForEach([0.82, 0.58, 0.70], id: \.self) { w in
          Capsule().fill(colors.ink.opacity(0.15)).frame(width: 155 * w, height: 3)
        }
      }
      .padding(15).frame(maxWidth: .infinity, alignment: .leading)
      .foregroundStyle(colors.ink).background(colors.paper, in: RoundedRectangle(cornerRadius: 10))
      .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
      label("Workspace appearance")
      Button("Vault Style Settings…", systemImage: "paintpalette") { session.vaultTool = .styleSettings }
      StudioTabs(items: WorkspaceTheme.allCases, selected: $theme, title: { $0.rawValue })
        .accessibilityElement(children: .contain).accessibilityLabel("Workspace appearance")
      label("Page colour")
      StudioTabs(items: PagePaper.allCases, selected: $paper, title: { $0.rawValue })
        .accessibilityElement(children: .contain).accessibilityLabel("Page colour")
      label("Typeface")
      Picker("Typeface", selection: $typeface) {
        ForEach(PageTypeface.allCases, id: \.self) { face in
          Text(face.rawValue).font(.system(.body, design: face.resolved(in: session.vaultStyle.theme).design)).tag(face)
        }
      }.pickerStyle(.menu).labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
      Toggle("Wide page", isOn: $wide)
      Text("Appearance for this page on this Mac.").font(.caption).foregroundStyle(.secondary)
    }
  }

  private var infoTools: some View {
    VStack(alignment: .leading, spacing: 12) {
      label("Page info")
      LabeledContent("File", value: note.lastPathComponent)
      if let vault = session.vault {
        let parts = note.deletingLastPathComponent().pathComponents.dropFirst(vault.pathComponents.count)
        LabeledContent("Folder", value: parts.isEmpty ? vault.lastPathComponent : parts.joined(separator: "/"))
      }
      if let dates = try? note.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey]) {
        if let created = dates.creationDate { LabeledContent("Created", value: created.formatted(date: .abbreviated, time: .omitted)) }
        if let updated = dates.contentModificationDate { LabeledContent("Updated", value: updated.formatted(date: .abbreviated, time: .shortened)) }
      }
      LabeledContent("Words", value: String(NoteFiles.body(session.text).split(whereSeparator: \.isWhitespace).count))
      Button("Show in Finder", systemImage: "folder") { NSWorkspace.shared.activateFileViewerSelecting([note]) }
      Divider()
      KnowledgeMap(session: session, note: note)
      Divider()
      VaultExtensions(session: session, note: note)
      Divider()
      PluginStudyTools(markdown: session.text, note: note,
        insertMarkdown: { session.pageCommands.send(.markup($0)) }, jumpToHeading: { session.anchor = $0 },
        replaceBody: { expected, replacement in
          session.applyArrangement(note: note, expected: expected, replacement: replacement, undo: undo, actionName: "Edit Page")
        })
    }
  }

  private func label(_ title: String) -> some View {
    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
  }

  private func tile(_ title: String, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
    let look = session.vaultStyle.look
    let secondary = ["To-do", "Checklist", "Numbered", "Bullet list", "Whiteboard", "Example", "Diagram", "Quote", "Recall", "Table"]
    let tint = look.preset == nil ? tint : secondary.contains(title) ? look.contrasting : session.vaultStyle.effectiveAccent
    return Button(action: action) {
      VStack(spacing: 5) {
        WritingSymbol(symbol: session.vaultStyle.look.icon(symbol),
                      tint: tint, size: 30)
        Text(title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.85)
      }.frame(maxWidth: .infinity, minHeight: 58)
        .contentShape(RoundedRectangle(cornerRadius: 14))
    }.buttonStyle(InsertTileStyle()).accessibilityLabel(title)
  }
}

private struct InsertTileStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { Cell(configuration: configuration) }
  private struct Cell: View {
    let configuration: ButtonStyle.Configuration
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.noteTheme) private var theme
    @State private var over = false
    var body: some View {
      let look = StudioLook(preset: theme)
      let shape = RoundedRectangle(cornerRadius: look.radius * 0.64, style: .continuous)
      configuration.label
        .padding(.vertical, 4)
        .foregroundStyle(look.ink)
        .background(look.paper.opacity(0.35), in: shape)
        .background(look.accent.opacity(over ? 0.19 : 0.025), in: shape)
        .overlay { shape.strokeBorder(look.accent.opacity(over ? 0.43 : 0.10)).allowsHitTesting(false) }
        .onHover { over = $0 }
        .scaleEffect(reduced ? 1 : configuration.isPressed ? 0.955 : over ? 1.032 : 1)
        .animation(reduced ? nil : .spring(duration: 0.21, bounce: 0.20), value: configuration.isPressed)
        .animation(reduced ? nil : .spring(duration: 0.21, bounce: 0.20), value: over)
    }
  }
}
