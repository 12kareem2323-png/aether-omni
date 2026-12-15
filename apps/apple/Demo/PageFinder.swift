import SwiftUI

/// Both the quick switcher and the inline link picker rank the same vault snapshot.
private struct PageSearchKey: Equatable {
  let revision: UInt64
  let query: String
}

struct PageFinder: View {
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @Namespace private var selectionHighlight
  @ObservedObject var session: NotesSession
  let query: String
  let compact: Bool
  @Binding var selected: Int
  var excluding: URL? = nil
  let activate: (NoteFile) -> Void
  @State private var found: [NoteFile] = []
  @State private var displayedKey: PageSearchKey?
  private var key: PageSearchKey { .init(revision: session.catalogRevision, query: query) }

  var body: some View {
    let matches = displayedKey == key ? found : []
    VStack(alignment: .leading, spacing: 2) {
      if matches.isEmpty {
        Text(displayedKey == key ? "No matching pages" : "Finding pages…")
          .font(.callout).foregroundStyle(.secondary).padding(10)
      }
      ForEach(Array(matches.enumerated()), id: \.element.id) { offset, page in
        Button {
          activate(page)
        } label: {
          HStack(spacing: 11) {
            EmblemMark(icon: session.emblems[page.url], fallback: session.vaultStyle.look.icon("doc.text"),
                       look: session.vaultStyle.look)
              .frame(width: 22).foregroundStyle(session.vaultStyle.effectiveAccent)
            VStack(alignment: .leading, spacing: 2) {
              Text(page.title).font(.body.weight(.medium)).lineLimit(1)
              Text(session.relativePath(page))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 6)
            if offset == selected {
              Image(systemName: "return").font(.caption).foregroundStyle(.secondary)
            }
          }
          .padding(.horizontal, 10).padding(.vertical, 5)
          .background {
            if offset == selected {
              RoundedRectangle(cornerRadius: 8)
                .fill(Color.accentColor.opacity(0.16))
                .matchedGeometryEffect(id: "selectedPage", in: selectionHighlight)
                .allowsHitTesting(false)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: selected)
    .task(id: key) {
      let request = key
      let limit: UInt32 = compact ? 4 : 7
      let results = await session.matchPages(query, limit: limit + (excluding == nil ? 0 : 1))
      guard !Task.isCancelled, request == key else { return }
      found = Array(results.lazy.filter { $0.url != excluding }.prefix(Int(limit)))
      displayedKey = request
      selected = 0
    }
    .onChange(of: selected) { _, value in
      selected = min(max(0, value), max(0, matches.count - 1))
    }
    .onReceive(session.pickPage) { picker in
      guard picker == (excluding != nil ? .phrase : compact ? .link : .switcher), matches.indices.contains(selected) else {
        return
      }
      activate(matches[selected])
    }
  }
}

struct QuickSwitcher: View {
  @ObservedObject var session: NotesSession
  @Environment(\.dismiss) private var dismiss
  let run: (WorkspaceCommand) -> Void
  @State private var tab: FinderTab
  @State private var query = ""
  @State private var selected = 0
  @FocusState private var focused: Bool

  init(session: NotesSession, run: @escaping (WorkspaceCommand) -> Void) {
    self.session = session
    self.run = run
    _tab = State(initialValue: session.finderTab)
  }

  @Environment(\.notebookReduceMotion) private var reduced
  @Namespace private var focus
  private var look: StudioLook { session.vaultStyle.look }
  private var commands: [WorkspaceCommand] { WorkspaceCommand.ranked(query, in: session) }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        StudioTabs(items: FinderTab.allCases, selected: $tab, title: { $0.rawValue })
          .frame(width: 182)
        Spacer()
        Button("Close", systemImage: "xmark.circle.fill") { dismiss() }
          .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
      }
      HStack(spacing: 10) {
        Image(systemName: tab == .pages ? "magnifyingglass" : "command").foregroundStyle(look.accent)
        TextField(tab == .pages ? "Find a note by title or folder" : "Find an action or ask a question", text: $query)
          .textFieldStyle(.plain).font(.title3).focused($focused)
          .onSubmit {
            if tab == .pages { session.pickPage.send(.switcher) }
            else if commands.indices.contains(selected) { run(commands[selected]) }
          }
          .onKeyPress(.upArrow) { selected = max(0, selected - 1); return .handled }
          .onKeyPress(.downArrow) {
            selected = tab == .commands ? min(selected + 1, max(0, commands.count - 1)) : selected + 1
            return .handled
          }
      }.padding(13).modifier(StudioSurface(radius: 17, tint: look.accent))
      if tab == .pages {
        PageFinder(session: session, query: query, compact: false, selected: $selected) { page in
          session.openLinkedPage(page.url)
          dismiss()
        }
      } else {
        commandList
      }
      Spacer(minLength: 0)
      HStack {
        Text("↑ ↓   Move     ↩   Open")
        Spacer()
        Text(tab == .pages ? "Search contents   ⇧⌘F" : "Try “theme koi” or “What is GPE?”")
      }.font(.caption).foregroundStyle(.secondary)
    }
    .padding(17).frame(width: 526, height: 465, alignment: .topLeading)
    .background { WorkspaceBackdrop() }
    .onAppear { focused = true }
    .onChange(of: tab) { _, _ in query = ""; selected = 0; focused = true }
    .onChange(of: query) { _, _ in selected = 0 }
    .onExitCommand { dismiss() }
  }

  private var commandList: some View {
    let matches = commands
    return ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 2) {
          if matches.isEmpty { Text("No matching commands").foregroundStyle(.secondary).padding(8) }
          ForEach(Array(matches.enumerated()), id: \.element) { i, command in
            Button { run(command) } label: {
              HStack(spacing: 10) {
                if case .applyTheme(let theme) = command {
                  let proposed = StudioLook(preset: theme)
                  Image(systemName: proposed.badge).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(proposed.accent).frame(width: 30, height: 28)
                    .background(proposed.paper, in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(proposed.accent.opacity(0.32)) }
                } else {
                  Image(systemName: look.icon(command.symbol))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(i == selected ? look.accent : look.ink.opacity(0.76))
                    .frame(width: 28, height: 28)
                    .background(look.accent.opacity(i == selected ? 0.15 : 0.07), in: RoundedRectangle(cornerRadius: 9))
                }
                Text(command.label(in: session)).lineLimit(1)
                  .font(.system(size: 13, weight: i == selected ? .semibold : .regular, design: look.design))
                Spacer(minLength: 2)
                if case .applyTheme(let preset) = command {
                  if look.preset == preset { Image(systemName: "checkmark").foregroundStyle(look.accent) }
                  HStack(spacing: 4) {
                    ForEach([preset.paper, preset.accent, preset.ink], id: \.self) { tint in
                      Circle().fill(tint).frame(width: 13, height: 13)
                        .overlay { Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 0.6) }
                    }
                  }.accessibilityHidden(true)
                }
                if let key = command.shortcut {
                  Text(key).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).fixedSize()
                }
                Image(systemName: "return").foregroundStyle(look.accent).opacity(i == selected ? 1 : 0)
              }.padding(.horizontal, 9).padding(.vertical, 5)
                .background {
                  if i == selected {
                    RoundedRectangle(cornerRadius: 13).fill(look.accent.opacity(0.14))
                      .matchedGeometryEffect(id: "active", in: focus)
                  }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).id(i)
              .accessibilityAddTraits(i == selected ? .isSelected : [])
              .onHover { if $0 { selected = i } }
          }
        }.animation(reduced ? nil : .snappy(duration: 0.16), value: selected)
      }.onChange(of: selected) { _, index in proxy.scrollTo(index) }
        .onChange(of: query) { proxy.scrollTo(0, anchor: .top) }
    }
  }
}

struct PageArrival: ViewModifier {
  var folder = false
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @State private var arrived = false

  func body(content: Content) -> some View {
    content
      .opacity(arrived || reduceMotion ? 1 : 0.78)
      .offset(x: folder && !arrived && !reduceMotion ? 12 : 0,
              y: !folder && !arrived && !reduceMotion ? 6 : 0)
      .onAppear { withAnimation(reduceMotion ? nil : .spring(duration: 0.27, bounce: 0.08)) { arrived = true } }
  }
}
