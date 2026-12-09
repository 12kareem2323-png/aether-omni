import SwiftUI

/// Both the quick switcher and the inline link picker rank the same vault snapshot.
private struct PageSearchKey: Equatable {
  let revision: UInt64
  let query: String
}

struct PageFinder: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var selectionHighlight
  @ObservedObject var session: NotesSession
  let query: String
  let compact: Bool
  @Binding var selected: Int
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
            Image(systemName: "doc.text").foregroundStyle(Color.accentColor)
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
      let results = await session.matchPages(query, limit: compact ? 4 : 7)
      guard !Task.isCancelled, request == key else { return }
      found = results
      displayedKey = request
      selected = 0
    }
    .onChange(of: selected) { _, value in
      selected = min(max(0, value), max(0, matches.count - 1))
    }
    .onReceive(session.pickPage) { picker in
      guard picker == (compact ? .link : .switcher), matches.indices.contains(selected) else {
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

  private var commands: [WorkspaceCommand] {
    let terms = query.split(whereSeparator: \.isWhitespace).map(String.init)
    return WorkspaceCommand.available(in: session).filter { command in
      let text = command.label(in: session) + " " + command.searchTerms
      return terms.allSatisfy { text.localizedCaseInsensitiveContains($0) }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Picker("Find", selection: $tab) {
          ForEach(FinderTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden().frame(width: 190)
        Spacer()
        Button("Close", systemImage: "xmark.circle.fill") { dismiss() }
          .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
      }
      HStack(spacing: 10) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField(tab == .pages ? "Find a note by title or folder" : "Find a command", text: $query)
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
      }.padding(11).workspaceGlass(radius: 10)
      if tab == .pages {
        PageFinder(session: session, query: query, compact: false, selected: $selected) { page in
          session.openLinkedPage(page.url)
          dismiss()
        }
      } else {
        commandList
      }
      Spacer(minLength: 0)
    }
    .padding(16).frame(width: 500, height: 435, alignment: .topLeading)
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
                Image(systemName: command.symbol).foregroundStyle(session.vaultStyle.effectiveAccent).frame(width: 21)
                Text(command.label(in: session))
                Spacer()
                if i == selected { Image(systemName: "return").foregroundStyle(.secondary) }
              }.padding(8).contentShape(Rectangle())
                .background(i == selected ? session.vaultStyle.effectiveAccent.opacity(0.15) : .clear,
                            in: RoundedRectangle(cornerRadius: 7))
            }.buttonStyle(.plain).id(i)
          }
        }
      }.onChange(of: selected) { _, index in proxy.scrollTo(index) }
    }
  }
}

struct PageArrival: ViewModifier {
  var folder = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var arrived = false

  func body(content: Content) -> some View {
    content
      .opacity(arrived || reduceMotion ? 1 : 0.65)
      .offset(x: folder && !arrived && !reduceMotion ? 12 : 0,
              y: !folder && !arrived && !reduceMotion ? 6 : 0)
      .onAppear { withAnimation(reduceMotion ? nil : .smooth(duration: 0.23)) { arrived = true } }
  }
}
