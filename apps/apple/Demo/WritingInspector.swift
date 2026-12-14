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
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      StudioTabs(items: StudioTab.allCases, selected: $tab, title: { $0.rawValue })
        .padding(.horizontal, 10).padding(.vertical, 12)
      Group {
        if tab == .insert {
          InsertShelf(drag: session.insertDrag, accent: session.vaultStyle.effectiveAccent) {
            session.pageCommands.send(.insert($0))
          }
        } else {
          ScrollView {
            VStack(alignment: .leading, spacing: 20) {
              switch tab {
              case .format: formatTools
              case .style: styleTools
              case .info: infoTools
              case .insert: EmptyView()
              }
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
      .id(tab).transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 5)))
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

  private func stepTheme(_ step: Int) {
    var style = session.vaultStyle
    style.choose(NoteTheme.cycle(from: style.theme, by: step))
    session.setVaultStyle(style)
  }

  private var styleTools: some View {
    let look = session.vaultStyle.look
    return VStack(alignment: .leading, spacing: 14) {
      let colors = paper.appearance(dark: scheme == .dark, theme: session.vaultStyle.theme)
      VStack(alignment: .leading, spacing: 7) {
        Button {
          session.emblemTarget = EmblemTarget(id: note, folder: false)
        } label: {
          HStack(spacing: 7) {
            if let emblem = session.emblems[note] {
              EmblemMark(icon: emblem, fallback: "doc.text", look: look).font(.title2)
            } else { Text(session.vaultStyle.theme?.emblem ?? "📓").font(.title2) }
            Text("Change icon").font(.caption.weight(.medium)).opacity(0.8)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Change note icon")
        Text(session.title).font(.system(.title3, design: typeface.resolved(in: session.vaultStyle.theme).design, weight: .semibold))
          .lineLimit(2).padding(.trailing, 50)
      }
      .padding(15).frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
      .foregroundStyle(colors.ink)
      .background(alignment: .trailing) {
        ThemeIllustration(look: look).frame(width: 94, height: 70)
          .mask(LinearGradient(colors: [.clear, .white, .white], startPoint: .leading, endPoint: .trailing))
      }
      .background(colors.paper).clipShape(look.tile(18))
      .overlay { look.tile(18).strokeBorder(look.accent.opacity(0.25)) }
      .id(look.name).transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.97)))
      HStack {
        Button("Previous theme", systemImage: "chevron.left") { stepTheme(-1) }
          .labelStyle(.iconOnly).help("Previous theme")
        Spacer(minLength: 0)
        Button(look.name, systemImage: "paintpalette") { session.vaultTool = .styleSettings }
          .lineLimit(1).minimumScaleFactor(0.84).accessibilityLabel("Browse all themes").help("Browse all themes")
        Spacer(minLength: 0)
        Button("Next theme", systemImage: "chevron.right") { stepTheme(1) }
          .labelStyle(.iconOnly).help("Next theme")
      }.buttonStyle(StudioActionStyle(small: true))
      label("Workspace appearance")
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
      Text("Page colour, typeface and width apply to this page. The theme applies to the vault.").font(.caption).foregroundStyle(.secondary)
    }.animation(reduceMotion ? nil : .easeOut(duration: 0.19), value: look.name)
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

}

struct InsertTileStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { Cell(configuration: configuration) }
  private struct Cell: View {
    let configuration: ButtonStyle.Configuration
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.noteTheme) private var theme
    @State private var over = false
    var body: some View {
      let look = StudioLook(preset: theme)
      let shape = look.tile(15)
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
