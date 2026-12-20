import AppKit
import SwiftUI

enum StudioTab: String, CaseIterable { case insert = "Insert", format = "Format", style = "Style", info = "Info" }
enum StudioCommand {
  case nesting(Bool), findHere, insert(BlockKind), format(ParagraphStyle), inline(InlineStyle), attach, linkBoard, markup(String)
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
}
enum InlineStyle: String, CaseIterable {
  case bold = "Bold", italic = "Italic", strike = "Strikethrough", code = "Inline code"
  var marker: String { switch self { case .bold: "**"; case .italic: "*"; case .strike: "~~"; case .code: "\u{60}" } }
  var symbol: String { switch self { case .bold: "bold"; case .italic: "italic"; case .strike: "strikethrough"; case .code: "chevron.left.forwardslash.chevron.right" } }
}

enum PageTypeface: String, CaseIterable, Codable, Sendable {
  case vault = "Vault", system = "System", serif = "Serif", mono = "Mono", round = "Round"
  func resolved(in style: VaultStyle) -> Self {
    self == .vault ? style.readingFace : self
  }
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
  case style = "Style", system = "System", light = "Light", dark = "Dark"
  func scheme(for preset: NoteTheme?) -> ColorScheme? {
    switch self {
    case .style: preset?.studio?.scheme
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

struct WritingInspector: View {
  @ObservedObject var session: NotesSession
  let note: URL
  @Binding var typeface: PageTypeface
  @Binding var paper: PagePaper
  @Binding var wide: Bool
  @AppStorage("AetherNotes.workspaceTheme") private var theme = WorkspaceTheme.style
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @Environment(\.undoManager) private var undo
  @SceneStorage("AetherNotes.selectedInspector") private var tab = StudioTab.insert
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
    let look = session.vaultStyle.look
    let block = session.editingLineOffset.flatMap { session.pageSnapshot.row(at: $0) }
    let active = session.hasActiveParagraph ? block : nil
    let style = active.flatMap { ParagraphStyle(marker: WritingLine($0.source).marker) }
    let code = active?.isCode == true
    return VStack(alignment: .leading, spacing: 13) {
      label("Paragraph")
      LazyVGrid(columns: [.init(.flexible(), spacing: 8), .init(.flexible())], spacing: 8) {
        ForEach(ParagraphStyle.allCases, id: \.self) { item in
          let chosen = item == style && !code
          Button {
            session.pageCommands.send(.format(item))
          } label: {
            HStack(spacing: 5) {
              Group {
                switch item {
                case .title: Text("H1")
                case .subtitle: Text("H2")
                case .heading: Text("H3")
                default: Image(systemName: item.symbol)
                }
              }
              .frame(width: 23).foregroundStyle(look.accent)
              .font(.system(size: 12, weight: .semibold, design: .rounded))
              Text(item.rawValue).lineLimit(1).minimumScaleFactor(0.86)
                .font(.system(size: 12, weight: chosen ? .semibold : .medium, design: look.controlDesign))
              Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 32)
            .background(look.accent.opacity(chosen ? 0.18 : 0), in: look.tile(12))
            .overlay { look.tile(12).strokeBorder(chosen ? look.accent.opacity(0.68) : .clear) }
          }.buttonStyle(InsertTileStyle())
            .accessibilityLabel(item.rawValue).accessibilityAddTraits(chosen ? .isSelected : [])
            .help(active == nil ? "Insert a new paragraph" : "Apply \(item.rawValue) to this paragraph")
        }
      }.disabled(code).opacity(code ? 0.5 : 1)
      if let active, !code && WritingLine(active.source).isListItem {
        HStack {
          Button("Outdent", systemImage: "decrease.indent") { session.pageCommands.send(.nesting(false)) }
            .disabled(active.source.first?.isWhitespace != true)
          Button("Indent", systemImage: "increase.indent") { session.pageCommands.send(.nesting(true)) }
        }
        .buttonStyle(StudioActionStyle(small: true))
        .help("Move the list item and its children together")
      }
      HStack {
        label("Text")
        Spacer()
        ToolbarChoices()
      }
      FormatActions(compact: false, active: active == nil || code ? [] : session.activeEmphasis) { session.pageCommands.send(.inline($0)) }
        .disabled(active == nil || code)
      if code {
        Text("Code stays as typed. Click a paragraph outside the code block to style it.")
          .font(.callout).foregroundStyle(.secondary)
      } else if active == nil {
        Text("Choose a style for a new paragraph, or click a line to change it.")
          .font(.callout).foregroundStyle(.secondary)
      } else {
        Text("Select a word or format the whole line. Click the same button again to remove the style.")
          .font(.callout).foregroundStyle(.secondary)
      }
      Divider()
      label("Reading width")
      Toggle("Wide page", isOn: $wide).toggleStyle(.switch).controlSize(.small)
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: style)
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
        Text(session.title).font(.system(.title3, design: typeface.resolved(in: session.vaultStyle).design, weight: .semibold))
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
        EditCoverButton(session: session, note: note)
          .buttonStyle(StudioActionStyle(small: true)).fixedSize()
        Spacer(minLength: 4)
        if let art = session.covers.art(for: note) {
          CoverBand(picture: art).frame(width: 68, height: 31).clipShape(look.tile(9))
            .allowsHitTesting(false)
        }
      }
      Divider()
      label("Notebook theme")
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
          Text(face.rawValue).font(.system(.body, design: face.resolved(in: session.vaultStyle).design)).tag(face)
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
      InspectorMetadata(note: note, revision: session.textRevision,
                        stamp: session.indexedNote(note)?.catalogStamp, text: session.text)
        .id(note)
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

/// Reading file attributes and scanning every word during a view update makes
/// the Info tab particularly costly on a long lecture. Keep the previous count
/// on screen until the writer pauses. A different page gets its own state.
private struct InspectorMetadata: View {
  let note: URL
  let revision: UInt64
  let stamp: CatalogFileStamp?
  let text: String
  @State private var dates: (created: Date?, modified: Date?)?
  @State private var words: Int?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let created = dates?.created {
        LabeledContent("Created", value: created.formatted(date: .abbreviated, time: .omitted))
      }
      if let modified = dates?.modified {
        LabeledContent("Updated", value: modified.formatted(date: .abbreviated, time: .shortened))
      }
      LabeledContent("Words", value: words.map { $0.formatted() } ?? "…")
        .monospacedDigit()
    }
    .task(id: stamp) {
      let file = note
      let result = await Task.detached(priority: .utility) {
        let values = try? file.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return (values?.creationDate, values?.contentModificationDate)
      }.value
      if !Task.isCancelled { dates = result }
    }
    .task(id: revision) {
      if words != nil {
        do { try await Task.sleep(for: .milliseconds(275)) } catch { return }
      }
      let source = text
      let worker = Task.detached(priority: .utility) {
        var count = 0, inside = false
        for character in NoteFiles.body(source) {
          let whitespace = character.isWhitespace
          if !whitespace && !inside {
            if count.isMultiple(of: 512), Task.isCancelled { return 0 }
            count += 1
          }
          inside = !whitespace
        }
        return count
      }
      let count = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
      if !Task.isCancelled { words = count }
    }
  }
}

/// Shared by the inspector and the compact selection controls. Use buttons
/// so that applying a style does not transfer keyboard focus to a popover.
enum ToolbarPreference {
  static let key = "AetherNotes.hiddenFormatActions"
  static func items(_ hidden: String) -> [InlineStyle] {
    let keys = Set(hidden.split(separator: "|").map(String.init))
    let visible = InlineStyle.allCases.filter { !keys.contains($0.rawValue) }
    return visible.isEmpty ? InlineStyle.allCases : visible
  }

  static func changing(_ hidden: String, action: InlineStyle, show: Bool) -> String {
    var actions = Set(items(hidden))
    if show { actions.insert(action) }
    else if actions.count > 1 { actions.remove(action) }
    return InlineStyle.allCases.filter { !actions.contains($0) }.map(\.rawValue).joined(separator: "|")
  }
}

private struct ToolbarChoices: View {
  @AppStorage(ToolbarPreference.key) private var hidden = ""
  var body: some View {
    Menu {
      Section("When text is selected") {
        ForEach(InlineStyle.allCases, id: \.self) { style in
          Toggle(style.rawValue, isOn: Binding(get: {
            ToolbarPreference.items(hidden).contains(style)
          }, set: { visible in
            hidden = ToolbarPreference.changing(hidden, action: style, show: visible)
          }))
          .disabled(ToolbarPreference.items(hidden) == [style])
        }
      }
      Button("Show all tools") { hidden = "" }
    } label: { Label("Customise selection toolbar", systemImage: "slider.horizontal.3").labelStyle(.iconOnly) }
      .help("Choose the formatting buttons shown over the page")
      .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
  }
}

struct FormatActions: View {
  @AppStorage(ToolbarPreference.key) private var hidden = ""
  var compact: Bool
  var active: Set<InlineStyle> = []
  let apply: (InlineStyle) -> Void
  @Environment(\.noteTheme) private var theme

  var body: some View {
    let look = StudioLook(preset: theme)
    HStack(spacing: compact ? 3 : 7) {
      ForEach(compact ? ToolbarPreference.items(hidden) : InlineStyle.allCases, id: \.self) { style in
        Button { apply(style) } label: {
          let chosen = active.contains(style)
          Image(systemName: style.symbol)
            .font(.system(size: compact ? 12 : 14, weight: .medium))
            .frame(minWidth: 24, maxWidth: compact ? 26 : .infinity, minHeight: compact ? 19 : 26)
            .foregroundStyle(chosen ? look.accent : look.ink).contentShape(Rectangle())
            .background(look.accent.opacity(chosen ? 0.20 : 0), in: look.tile(10))
        }
        .buttonStyle(InsertTileStyle()).accessibilityLabel(style.rawValue)
        .accessibilityIdentifier((compact ? "selection." : "inspector.") + style.symbol)
        .accessibilityAddTraits(active.contains(style) ? .isSelected : [])
        .help(style == .bold ? "Bold (⌘B)" : style == .italic ? "Italic (⌘I)" : style.rawValue)
      }
    }
  }
}

struct InsertTileStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { Cell(configuration: configuration) }
  private struct Cell: View {
    let configuration: ButtonStyle.Configuration
    @Environment(\.notebookReduceMotion) private var reduced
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
        .scaleEffect(reduced ? 1 : configuration.isPressed ? StudioTiming.pressScale : over ? 1.025 : 1)
        .animation(reduced ? nil : (configuration.isPressed ? StudioTiming.out(StudioTiming.press) : StudioTiming.spring), value: configuration.isPressed)
        .animation(reduced ? nil : StudioTiming.spring, value: over)
    }
  }
}
