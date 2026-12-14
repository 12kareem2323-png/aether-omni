import SwiftUI

struct LibraryFolderBranch: Identifiable {
  let folder: NoteFolder
  let children: [LibraryFolderBranch]?
  var id: URL { folder.url }

  static func tree(_ folders: [NoteFolder], root: URL) -> [Self] {
    let byParent = Dictionary(grouping: folders) { $0.url.deletingLastPathComponent().path }
    func branches(in directory: URL) -> [Self] {
      (byParent[directory.path] ?? []).map { folder in
        let subfolders = branches(in: folder.url)
        return Self(folder: folder, children: subfolders.isEmpty ? nil : subfolders)
      }
    }
    return branches(in: root)
  }
}

struct LibraryBrowser: View {
  enum Order: String, CaseIterable {
    case updated = "Last edited", title = "Title", links = "Most links", tasks = "Open tasks"
  }
  enum Filter: String, CaseIterable {
    case all = "All", starred = "Starred", connected = "Linked", remaining = "To do", complete = "Completed"

    func includes(_ page: NoteFile, pins: Set<String>) -> Bool {
      switch self {
      case .all: true
      case .starred: pins.contains(page.url.path)
      case .connected: !page.wikiLinks.isEmpty
      case .remaining: page.tasks.done < page.tasks.total
      case .complete: page.tasks.total > 0 && page.tasks.done == page.tasks.total
      }
    }
  }
  @ObservedObject var session: NotesSession
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @AppStorage("AetherNotes.showExcerpts") private var showExcerpts = true
  @AppStorage("AetherNotes.libraryCards") private var useCards = true
  @AppStorage("AetherNotes.libraryOrder") private var order = Order.updated
  @AppStorage("AetherNotes.homeWidgets") private var widgets = true
  @State private var filter = Filter.all
  @State private var foldersVisible = true
  private var look: StudioLook { session.vaultStyle.look }
  private var tint: Color { session.vaultStyle.effectiveAccent }

  private var term: String { session.search.trimmingCharacters(in: .whitespacesAndNewlines) }

  @ViewBuilder private var librarySearch: some View {
    Button("Ask my notes", systemImage: look.icon("sparkles")) { session.showVaultSearch(term, ask: true) }
      .buttonStyle(StudioActionStyle(prominent: true, small: true))
      .help("Answer from notes, scripts and recordings on this Mac")
    Button("Search all text", systemImage: "text.magnifyingglass") { session.showVaultSearch(term) }
      .buttonStyle(StudioActionStyle(small: true))
      .help("Look inside all notes and classes in this vault")
    Button("Google", systemImage: "globe") { session.openResearch(.init(engine: .google, query: term)) }
      .buttonStyle(StudioActionStyle(small: true))
      .help("Send only your typed query to Google and open the results in Aether")
    Button("Scholar", systemImage: "graduationcap") { session.openResearch(.init(engine: .scholar, query: term)) }
      .buttonStyle(StudioActionStyle(small: true))
      .help("Send only your typed query to Google Scholar")
  }

  private func ordered(_ notes: [NoteFile]) -> [NoteFile] {
    let filtered = filter == .all ? notes : notes.filter { filter.includes($0, pins: session.pins) }
    return filtered.sorted {
      if order == .tasks {
        let lhs = $0.tasks.total - $0.tasks.done, rhs = $1.tasks.total - $1.tasks.done
        if lhs != rhs { return lhs > rhs }
      }
      if order == .title && $0.title != $1.title { return $0.title.localizedStandardCompare($1.title) == .orderedAscending }
      if order == .links && $0.wikiLinks.count != $1.wikiLinks.count { return $0.wikiLinks.count > $1.wikiLinks.count }
      if $0.modified != $1.modified { return $0.modified > $1.modified }
      return $0.url.path < $1.url.path
    }
  }

  var body: some View {
    let notes = ordered(session.libraryNotes)
    let folders = session.libraryFolders
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 22) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 14) { title; Spacer(); newNote }.fixedSize(horizontal: false, vertical: true)
          HStack(spacing: 10) { title; Spacer(minLength: 0); compactActions }
          VStack(alignment: .leading, spacing: 12) { title; compactActions }
        }.padding(.top, 4)
        if session.vault != nil, !term.isEmpty {
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) { librarySearch }
            VStack(alignment: .leading, spacing: 8) { librarySearch }
          }
          .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -5)))
        }
        if widgets && session.search.isEmpty && filter == .all {
          HomeShelf(session: session)
        }
        if session.search.isEmpty && !folders.isEmpty && filter == .all {
          DisclosureGroup(isExpanded: $foldersVisible) {
            if folders.count <= 3 {
              ViewThatFits(in: .horizontal) {
                HStack(spacing: 11) {
                  ForEach(folders) { folder in folderButton(folder).frame(minWidth: 160) }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 10)], spacing: 9) {
                  ForEach(folders) { folder in folderButton(folder) }
                }
              }.padding(.top, 8)
            } else {
              LazyVGrid(columns: [GridItem(.adaptive(minimum: 174), spacing: 12)], spacing: 10) {
                ForEach(folders) { folder in folderButton(folder) }
              }.padding(.top, 8)
            }
          } label: {
            Text(session.folder == nil ? "Folders" : "Subfolders").font(.headline)
              .accessibilityAddTraits(.isHeader)
          }
        }
        VStack(alignment: .leading, spacing: 14) {
          ViewThatFits(in: .horizontal) {
            HStack { heading(notes.count); Spacer(); layoutControls }
            VStack(alignment: .leading, spacing: 12) { heading(notes.count); layoutControls }
          }
          if notes.isEmpty {
            if session.isIndexing {
              ProgressView("Opening your notes…").controlSize(.small).padding(24)
            } else {
              ContentUnavailableView {
                Label(!session.search.isEmpty ? "No titles or previews match" : filter == .all ? "No notes here yet" : "No \(filter.rawValue.lowercased()) notes",
                      systemImage: filter == .starred ? "star" : "doc.text.magnifyingglass")
              } actions: {
                if filter != .all || !session.search.isEmpty {
                  Button("Show all notes") { filter = .all; session.search = "" }
                } else { Button("Create your first note") { session.newNote() } }
              }.frame(maxWidth: .infinity, minHeight: 195)
            }
          } else if useCards {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 219), spacing: 14)], spacing: 14) {
              ForEach(notes) { note in noteButton(note) }
            }
          } else {
            LazyVStack(spacing: 7) { ForEach(notes) { note in noteButton(note) } }
          }
        }
      }
      .animation(reduceMotion ? nil : .spring(duration: 0.32, bounce: 0.18), value: filter)
      .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: session.undoDeletion?.id)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.21), value: useCards)
      .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: showExcerpts)
      .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: widgets)
      .padding(.horizontal, 28).padding(.vertical, 22).frame(maxWidth: 1170, alignment: .leading).frame(maxWidth: .infinity)
    }
    .background { WorkspaceBackdrop().ignoresSafeArea() }
  }

  private var title: some View {
    HStack(spacing: 13) {
      Group {
        if let folder = session.folder, let emblem = session.emblems[folder] {
          EmblemMark(icon: emblem, fallback: look.icon("folder.fill"), look: look)
        } else if session.folder == nil && session.vaultStyle.theme == nil {
          Image(systemName: look.icon("books.vertical")).symbolRenderingMode(.hierarchical)
        } else if let emblem = session.vaultStyle.theme?.emblem { Text(emblem) }
        else { Image(systemName: session.folder == nil ? "books.vertical.fill" : "folder.fill").symbolRenderingMode(.hierarchical) }
      }
      .font(.title).foregroundStyle(tint).frame(width: 50, height: 50)
      .background(tint.opacity(0.12).gradient, in: look.tile(15))
      VStack(alignment: .leading, spacing: 2) {
        Text(session.folder?.lastPathComponent ?? "All Notes")
          .font(.system(size: 29, weight: .bold, design: session.vaultStyle.theme?.typeface.design ?? .default))
          .accessibilityAddTraits(.isHeader).lineLimit(2)
        HStack(spacing: 6) {
          if session.isIndexing { ProgressView().controlSize(.mini) }
          Text(session.vault?.lastPathComponent ?? "Library").lineLimit(1).truncationMode(.middle)
          if session.isIndexing { Text("· Updating…") }
        }.font(.callout).foregroundStyle(.secondary)
      }
    }
  }

  private var compactActions: some View {
    HStack(spacing: 8) {
      Button("Themes", systemImage: "paintpalette.fill") { session.vaultTool = .styleSettings }
        .labelStyle(.iconOnly).buttonStyle(StudioActionStyle(small: true))
        .help("Choose a theme for this vault")
      Button("New Note", systemImage: look.icon("square.and.pencil")) { session.newNote() }
        .buttonStyle(StudioActionStyle(prominent: true))
    }.fixedSize()
  }

  private var newNote: some View {
    HStack(spacing: 12) {
      Button {
        session.vaultTool = .styleSettings
      } label: {
        Label(look.name, systemImage: "paintpalette.fill").lineLimit(1)
      }.buttonStyle(StudioActionStyle())
        .accessibilityLabel("Themes").help("Choose a theme for this vault")
      Button("New Note", systemImage: look.icon("square.and.pencil")) { session.newNote() }
        .buttonStyle(StudioActionStyle(prominent: true))
    }.fixedSize()
  }

  private func heading(_ count: Int) -> some View {
    HStack(spacing: 7) {
      Text(session.search.isEmpty ? "Notes" : "Results").font(.headline).accessibilityAddTraits(.isHeader)
      Text(String(count)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        .padding(.horizontal, 6).padding(.vertical, 2).background(.secondary.opacity(0.10), in: Capsule())
    }.fixedSize()
  }

  private var layoutControls: some View {
    HStack(spacing: 9) {
      Menu {
        Picker("Show", selection: $filter) {
          ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.inline)
      } label: { Label(filter.rawValue, systemImage: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") }
        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Filter notes")
      Menu {
        Picker("Sort notes by", selection: $order) {
          ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.inline)
        Divider()
        Toggle("Show previews", isOn: $showExcerpts)
        Toggle("Show widgets", isOn: $widgets)
      } label: {
        Label("Sort by \(order.rawValue)", systemImage: "arrow.up.arrow.down").labelStyle(.iconOnly)
      }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Sort by \(order.rawValue)")
      StudioTabs(items: [true, false], selected: $useCards, title: { $0 ? "Cards" : "List" },
                 symbol: { $0 ? "square.grid.2x2" : "list.bullet" })
        .frame(width: 84).accessibilityElement(children: .contain).accessibilityLabel("Library layout")
    }.fixedSize()
  }

  private func folderButton(_ folder: NoteFolder) -> some View {
    let count = session.folderCounts[folder.url.path, default: 0]
    let tint = FolderAccent.color(for: folder, in: session.catalog.folders)
    return Button {
      session.showFolder(folder.url)
    } label: {
      HStack(alignment: .center, spacing: 10) {
        EmblemMark(icon: session.emblems[folder.url], fallback: look.icon("folder.fill"), look: look)
          .foregroundStyle(session.vaultStyle.theme == nil ? tint : look.accent)
          .symbolRenderingMode(.hierarchical)
          .frame(width: 33, height: 33)
          .background(tint.opacity(0.14), in: look.tile(10))
        Text(folder.title).font(.subheadline.weight(.semibold))
          .lineLimit(1).minimumScaleFactor(0.88).truncationMode(.middle)
        Spacer(minLength: 0)
        Text(String(count)).font(.caption.monospacedDigit())
          .foregroundStyle(.secondary).accessibilityLabel(count == 1 ? "1 note" : "\(count) notes")
      }
      .padding(11)
      .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
    }
    .buttonStyle(LibraryCardStyle(tint: tint.opacity(0.09))).help(folder.title)
    .contextMenu { ChangeEmblemButton(session: session, url: folder.url, folder: true) }
  }

  private func noteButton(_ note: NoteFile) -> some View {
    Button {
      session.openNote(note.url)
    } label: {
      if useCards {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 6) {
            EmblemMark(icon: session.emblems[note.url], fallback: look.icon("doc.text"), look: look)
              .font(.system(size: session.emblems[note.url] == nil ? 13 : 16, weight: .medium))
              .frame(width: 25, height: 25).background(tint.opacity(0.10), in: look.tile(9))
            Text(note.url.deletingLastPathComponent().lastPathComponent).lineLimit(1).truncationMode(.middle)
            if session.pins.contains(note.url.path) {
              Image(systemName: "star.fill").foregroundStyle(.orange).accessibilityLabel("Starred")
            }
          }.font(.caption.weight(.medium)).foregroundStyle(tint).padding(.trailing, 23)
          Text(note.title).font(.system(size: 17, weight: .semibold, design: look.design)).foregroundStyle(look.ink)
            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
          if showExcerpts && !note.summary.isEmpty {
            Text(note.summary).font(.system(size: 13, design: look.design)).foregroundStyle(look.ink.opacity(0.74)).lineSpacing(2)
              .lineLimit(3).fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 0)
          HStack {
            ViewThatFits(in: .horizontal) {
              Text(note.modified, format: .dateTime.day().month().year()).fixedSize()
              Text(note.modified, format: .dateTime.day().month()).fixedSize()
            }
            Spacer(minLength: 2)
            NoteProgress(progress: note.tasks, tint: tint)
            if !note.wikiLinks.isEmpty {
              Label("\(note.wikiLinks.count)", systemImage: "link")
                .accessibilityLabel(note.wikiLinks.count == 1 ? "1 link" : "\(note.wikiLinks.count) links")
            }
          }.font(.caption).foregroundStyle(look.ink.opacity(0.66))
        }
        .padding(17)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: showExcerpts ? 212 : 144, alignment: .topLeading)
        .multilineTextAlignment(.leading)
      } else {
        HStack {
          EmblemMark(icon: session.emblems[note.url], fallback: session.pins.contains(note.url.path) ? "star.fill" : look.icon("doc.text"), look: look)
            .foregroundStyle(session.vaultStyle.effectiveAccent)
          VStack(alignment: .leading, spacing: 2) {
            Text(note.title).font(.subheadline.weight(.medium)).lineLimit(1)
            if showExcerpts && !note.summary.isEmpty {
              Text(note.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
          }
          Spacer()
          NoteProgress(progress: note.tasks, tint: tint)
          Text(note.modified.formatted(date: .abbreviated, time: .omitted))
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(10).padding(.trailing, 34)
      }
    }
    .buttonStyle(LibraryCardStyle(tint: tint))
    .overlay(alignment: useCards ? .topTrailing : .trailing) {
      Button { session.previewNote = note } label: {
        Image(systemName: "eye").font(.system(size: 12, weight: .medium))
          .foregroundStyle(.primary).frame(width: 27, height: 27)
          .background(.regularMaterial, in: Circle())
          .overlay { Circle().strokeBorder(.separator.opacity(0.55)) }
      }.buttonStyle(.plain).padding(useCards ? 8 : 5)
        .accessibilityLabel("Preview \(note.title)").help("Preview \(note.title)")
    }
    .contextMenu {
      Button("Preview note", systemImage: "eye") { session.previewNote = note }
      ChangeEmblemButton(session: session, url: note.url)
      Button(
        session.pins.contains(note.url.path) ? "Unstar Document" : "Star Document",
        systemImage: "star"
      ) {
        session.togglePin(note.url)
      }
      Divider()
      TrashNoteButton(session: session, url: note.url)
    }
    .transition(reduceMotion ? .identity : .scale(scale: 0.88).combined(with: .opacity))
  }
}

private struct NoteProgress: View {
  let progress: ChecklistProgress
  let tint: Color
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    if progress.total > 0 {
      HStack(spacing: 5) {
        if progress.done == progress.total {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(tint)
        } else {
          ZStack {
            Circle().stroke(tint.opacity(0.23), lineWidth: 2)
            Circle().trim(from: 0, to: progress.fraction)
              .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
              .rotationEffect(.degrees(-90))
          }.frame(width: 11, height: 11)
        }
        Text("\(progress.done)/\(progress.total)").monospacedDigit()
          .contentTransition(reduceMotion ? .identity : .numericText(value: Double(progress.done)))
      }.font(.caption).fixedSize()
      .animation(reduceMotion ? nil : .smooth(duration: 0.24), value: progress.done)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(progress.done) of \(progress.total) tasks complete")
      .help("\(progress.done) of \(progress.total) tasks complete")
    }
  }
}

private struct LibraryCardStyle: ButtonStyle {
  var tint: Color?
  func makeBody(configuration: Configuration) -> some View {
    CardSurface(configuration: configuration, tint: tint)
  }

  private struct CardSurface: View {
    let configuration: ButtonStyle.Configuration
    let tint: Color?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    @Environment(\.noteTheme) private var theme

    var body: some View {
      let look = StudioLook(preset: theme)
      configuration.label
        .modifier(StudioSurface(radius: look.radius - 3, tint: tint))
        .overlay {
          look.tile(look.radius - 3)
            .strokeBorder(hovered ? look.accent.opacity(0.55) : .clear)
            .allowsHitTesting(false)
        }
        .scaleEffect(configuration.isPressed && !reduceMotion ? 0.982 : 1)
        .offset(y: hovered && !configuration.isPressed && !reduceMotion ? -2 : 0)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.26), value: configuration.isPressed)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovered = $0 }
    }
  }
}

enum FolderAccent {
  static func color(for folder: NoteFolder, in folders: [NoteFolder]) -> Color {
    let roots = folders.filter { $0.depth == 0 }
    let index =
      roots.firstIndex { root in
        root.url.path == folder.url.path || folder.url.path.hasPrefix(root.url.path + "/")
      } ?? 0
    let shades: [Color] = [.gray, .indigo, .teal, .orange, .purple, .pink, .blue]
    return shades[index % shades.count]
  }
}
