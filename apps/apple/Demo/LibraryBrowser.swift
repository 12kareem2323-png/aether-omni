import SwiftUI

/// Quantise resize events so the whole collection is not redrawn for
/// every pixel during live resize. The number of cards still follows
/// the available width through the standard adaptive SwiftUI layout.
struct LibrarySize: Equatable {
  let compact: Bool
  let narrow: Bool
  let folderColumns: Int
  init(width: CGFloat = 900, height: CGFloat = 740) {
    narrow = width < 494
    compact = height < 600 || width < 690
    let content = min(1170, width) - (compact ? 32 : 56)
    folderColumns = max(1, Int((content + 11) / (compact ? 166 : 196)))
  }
}

struct LibraryBrowser: View {
  enum Order: String, CaseIterable {
    case updated = "Last edited", title = "Title", links = "Most links", tasks = "Open tasks"
  }
  enum Filter: String, CaseIterable {
    case all = "All", starred = "Starred", connected = "Linked", drawings = "Drawings", remaining = "To do", complete = "Completed"

    func includes(_ page: NoteFile, pins: Set<String>) -> Bool {
      switch self {
      case .all: true
      case .starred: pins.contains(page.url.path)
      case .connected: !page.wikiLinks.isEmpty
      case .drawings: page.hasDrawing
      case .remaining: page.tasks.done < page.tasks.total
      case .complete: page.tasks.total > 0 && page.tasks.done == page.tasks.total
      }
    }
  }
  @ObservedObject var session: NotesSession
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @AppStorage("AetherNotes.showExcerpts") private var showExcerpts = true
  @AppStorage("AetherNotes.libraryCards") private var useCards = true
  @AppStorage("AetherNotes.libraryOrder") private var order = Order.updated
  @AppStorage("AetherNotes.folderArtwork") private var showArtwork = true
  @AppStorage("AetherNotes.homeWidgets") private var widgets = true
  @State private var filter = Filter.all
  @State private var listCache = LibraryListCache()
  @State private var size = LibrarySize()
  @State private var allFolders = false
  // Each folder opens with direct notes, unless it is a container for imports.
  // The library view is keyed by folder, so a choice only affects this view.
  @State private var includeNested: Bool?
  @AppStorage("AetherNotes.libraryFoldersOpen") private var foldersVisible = true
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

  /// Keep the last arrangement while resizing. No app preferences or
  /// observed properties are read inside the per-note sort comparator.
  final class LibraryListCache {
    struct Key: Equatable {
      let revision: UInt64
      let folder: URL?
      let search: String
      let filter: Filter
      let order: Order
      let pins: Set<String>
      let recursive: Bool
    }
    private var key: Key?
    private var pages: [NoteFile] = []

    @MainActor func result(session: NotesSession, filter: Filter, order: Order,
                           recursive: Bool = false) -> [NoteFile] {
      let next = Key(revision: session.catalogRevision, folder: session.folder,
                     search: session.search, filter: filter, order: order,
                     pins: filter == .starred ? session.pins : [], recursive: recursive)
      if next != key {
        let source: [NoteFile]
        if recursive, let folder = next.folder, next.search.isEmpty {
          source = session.libraryIndex.pagesBelow(folder).compactMap { session.indexedNote($0) }
        } else {
          source = session.libraryNotes
        }
        pages = LibraryBrowser.ordered(source, filter: filter, order: order, pins: next.pins)
        key = next
      }
      return pages
    }
  }

  private static func ordered(_ notes: [NoteFile], filter: Filter, order: Order, pins: Set<String>) -> [NoteFile] {
    let filtered = filter == .all ? notes : notes.filter { filter.includes($0, pins: pins) }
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
    let count = session.folder.map { session.libraryIndex.noteCount(in: $0) }
    let nested = count?.nested ?? 0
    let includeChildren = nested > 0 && (includeNested ?? (count?.direct == 0))
    let notes = listCache.result(session: session, filter: filter, order: order, recursive: includeChildren)
    let folders = session.libraryFolders
    ScrollView {
      LazyVStack(alignment: .leading, spacing: size.compact ? 13 : 22) {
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
        if widgets && session.search.isEmpty {
          HomeShelf(session: session, layout: size)
        }
        if session.search.isEmpty && !folders.isEmpty {
          folderGallery(folders)
          if let count, nested > 0 {
            HStack(spacing: 10) {
              Toggle("Include subfolders", isOn: Binding(
                get: { includeChildren }, set: { includeNested = $0 }
              ))
              .toggleStyle(.switch).controlSize(.small)
              .accessibilityHint(count.description)
              Spacer(minLength: 0)
              Text("\(count.direct) here · \(nested) nested")
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
            }
            .font(.callout.weight(.medium))
          }
        }
        VStack(alignment: .leading, spacing: 14) {
          ViewThatFits(in: .horizontal) {
            HStack {
              heading(notes.count)
              Spacer(minLength: 14)
              StudioTabs(items: Filter.allCases, selected: $filter, title: { $0.rawValue })
                .frame(width: 460).accessibilityElement(children: .contain).accessibilityLabel("Filter notes")
              Spacer(minLength: 14)
              layoutControls
            }
            HStack { heading(notes.count); Spacer(); filterMenu; layoutControls }
            VStack(alignment: .leading, spacing: 12) {
              heading(notes.count)
              HStack { filterMenu; Spacer(minLength: 6); layoutControls }
            }
          }
          if notes.isEmpty {
            if session.isIndexing {
              ProgressView("Opening your notes…").controlSize(.small).padding(24)
            } else if nested > 0 && !includeChildren && filter == .all && session.search.isEmpty {
              ContentUnavailableView {
                Label("Your notes are in subfolders", systemImage: "folder")
              } actions: {
                Button("Show notes in subfolders") { includeNested = true }
              }.frame(maxWidth: .infinity, minHeight: 195)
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
      .animation(reduceMotion ? nil : StudioTiming.out(StudioTiming.page), value: filter)
      .animation(reduceMotion ? nil : StudioTiming.spring, value: session.undoDeletion?.id)
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.21), value: useCards)
      .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: showExcerpts)
      .animation(reduceMotion ? nil : .snappy(duration: 0.26), value: widgets)
      .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: showArtwork)
      .padding(.horizontal, size.compact ? 16 : 28).padding(.vertical, size.compact ? 12 : 22).frame(maxWidth: 1170, alignment: .leading).frame(maxWidth: .infinity)
    }
    .onGeometryChange(for: LibrarySize.self) { LibrarySize(width: $0.size.width, height: $0.size.height) } action: { size = $0 }
    .background { WorkspaceBackdrop(windowPane: true).ignoresSafeArea(.container, edges: .vertical) }
  }

  private func folderGallery(_ folders: [NoteFolder]) -> some View {
    let limit = size.folderColumns
    let visible = allFolders ? folders[...] : folders.prefix(limit)
    return VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 8) {
        Button { foldersVisible.toggle() } label: {
          HStack(spacing: 5) {
            Image(systemName: "chevron.right")
              .font(.caption.bold()).rotationEffect(.degrees(foldersVisible ? 90 : 0))
            Text(session.folder == nil ? "Folders" : "Subfolders").font(.headline)
            Text(String(folders.count)).foregroundStyle(.secondary).font(.caption.monospacedDigit())
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
          .accessibilityValue(foldersVisible ? "Expanded" : "Collapsed")
        Spacer()
        if foldersVisible && folders.count > limit {
          Button(allFolders ? "Show fewer" : "See all \(folders.count)") { allFolders.toggle() }
            .buttonStyle(.plain).font(.callout.weight(.medium)).foregroundStyle(tint)
            .help("Choose how many folders appear above your notes")
        }
      }
      if foldersVisible {
        LazyVGrid(columns: Array(repeating: .init(.flexible(), spacing: 11), count: min(limit, folders.count)), spacing: 10) {
          ForEach(visible) { folder in folderButton(folder) }
        }
        .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: -4)))
      }
    }
    .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: foldersVisible)
    .animation(reduceMotion ? nil : .snappy(duration: 0.28), value: allFolders)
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
      .font(size.compact ? .title2 : .title).foregroundStyle(tint)
      .frame(width: size.compact ? 40 : 50, height: size.compact ? 40 : 50)
      .background(tint.opacity(0.12).gradient, in: look.tile(15))
      VStack(alignment: .leading, spacing: 2) {
        Text(session.folder?.lastPathComponent ?? "All Notes")
          .font(.system(size: size.compact ? 23 : 29, weight: .bold, design: session.vaultStyle.theme?.typeface.design ?? .default))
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

  private var filterMenu: some View {
      Menu {
        Picker("Show", selection: $filter) {
          ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.inline)
      } label: { Label(filter.rawValue, systemImage: filter == .all ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") }
        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Filter notes")
  }

  private var layoutControls: some View {
    HStack(spacing: 10) {
      Menu {
        Picker("Sort notes by", selection: $order) {
          ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.inline)
        Divider()
        Toggle("Show previews", isOn: $showExcerpts)
        Toggle("Folder artwork", isOn: $showArtwork)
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
    let count = session.libraryIndex.noteCount(in: folder.url)
    let tint = FolderAccent.color(at: session.libraryIndex.rootPosition[folder.url, default: 0])
    let chosen = session.covers[folder.url]
    let picture = chosen ?? PageCover.folderThumbnail(folder.title, theme: session.vaultStyle.theme)
    let draw = showArtwork && picture != .plain
    return Button {
      session.showFolder(folder.url)
    } label: {
      VStack(spacing: 0) {
        if draw {
          CoverBand(picture: picture)
            .frame(height: size.compact ? 32 : 54)
        }
        HStack(spacing: 9) {
          EmblemMark(icon: session.emblems[folder.url], fallback: look.icon("folder.fill"), look: look)
            .foregroundStyle(session.vaultStyle.theme == nil ? tint : look.accent)
            .symbolRenderingMode(.hierarchical)
            .frame(width: draw ? 26 : 33, height: draw ? 26 : 33)
            .background(tint.opacity(0.14), in: look.tile(10))
          Text(folder.title).font(.system(size: 13, weight: .semibold, design: look.design))
            .lineLimit(1).minimumScaleFactor(0.88).truncationMode(.middle)
          Spacer(minLength: 0)
          Text(String(count.total)).font(.caption.monospacedDigit())
            .foregroundStyle(.secondary).accessibilityLabel(count.description)
        }
        .padding(.horizontal, 11).padding(.vertical, size.compact ? 5 : draw ? 8 : 11)
      }
      .clipShape(look.tile(look.radius - 3))
      .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
    }
    .buttonStyle(LibraryCardStyle(tint: tint.opacity(0.09))).help("\(folder.title) — \(count.description)")
    .contextMenu { ChangeEmblemButton(session: session, url: folder.url, folder: true) }
  }

  private func noteButton(_ note: NoteFile) -> some View {
    let cover = session.covers.art(for: note.url)
    let starred = session.pins.contains(note.url.path)
    let excerpt = NoteCardExcerpt(note: note, preferTask: filter == .remaining || order == .tasks)
    let illustrated = useCards && cover != nil
    return Button {
      session.openNote(note.url)
    } label: {
      if useCards {
        VStack(alignment: .leading, spacing: 0) {
          if let cover {
            CoverBand(picture: cover).frame(height: showExcerpts && !size.compact ? 58 : 44)
          }
          VStack(alignment: .leading, spacing: 9) {
          HStack(spacing: 6) {
            EmblemMark(icon: session.emblems[note.url], fallback: look.icon("doc.text"), look: look)
              .font(.system(size: session.emblems[note.url] == nil ? 13 : 16, weight: .medium))
              .frame(width: 25, height: 25).background(tint.opacity(0.10), in: look.tile(9))
            Text(note.url.deletingLastPathComponent().lastPathComponent).lineLimit(1).truncationMode(.middle)
          }.font(.caption.weight(.medium)).foregroundStyle(tint).padding(.trailing, illustrated ? 0 : 57)
          Text(note.title).font(.system(size: 17, weight: .semibold, design: look.design)).foregroundStyle(look.ink)
            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
          if showExcerpts {
            excerpt.view(look: look, lines: illustrated ? (size.compact ? 1 : 2) : (size.compact ? 2 : 3))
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
          .padding(.horizontal, 15).padding(.vertical, illustrated ? 9 : 14)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(height: showExcerpts ? (size.compact ? 194 : 226) : 172, alignment: .topLeading)
        .clipShape(look.tile(look.radius - 3))
        .multilineTextAlignment(.leading)
      } else {
        HStack {
          EmblemMark(icon: session.emblems[note.url], fallback: look.icon("doc.text"), look: look)
            .foregroundStyle(session.vaultStyle.effectiveAccent)
          VStack(alignment: .leading, spacing: 2) {
            Text(note.title).font(.subheadline.weight(.medium)).lineLimit(1)
            if showExcerpts { excerpt.view(look: look, lines: 1, compact: true) }
          }
          Spacer()
          NoteProgress(progress: note.tasks, tint: tint)
          ViewThatFits(in: .horizontal) {
            Text(note.modified.formatted(date: .abbreviated, time: .omitted)).fixedSize()
            Text(note.modified, format: .dateTime.day().month()).fixedSize()
          }.font(.caption).foregroundStyle(.secondary)
        }
        .padding(10).padding(.trailing, 64)
      }
    }
    .buttonStyle(LibraryCardStyle(tint: tint))
    .overlay(alignment: useCards ? .topTrailing : .trailing) {
      LibraryNoteActions(cards: useCards, starred: starred, title: note.title,
                         preview: { session.previewNote = note }, star: { session.togglePin(note.url) })
    }
    .contextMenu {
      Button("Preview note", systemImage: "eye") { session.previewNote = note }
      SetHomeButton(session: session, page: note.url)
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

struct NoteCardExcerpt {
  let text: String
  let symbol: String?
  let quiet: Bool

  init(note: NoteFile, preferTask: Bool = false) {
    let summary = note.summary.trimmingCharacters(in: .whitespacesAndNewlines)
    let taskFirst = summary.firstMatch(of: /^[-+*]\s+\[[xX ]\]\s+/) != nil
    if let task = note.tasks.nextTask, preferTask || taskFirst || summary.isEmpty {
      text = task
      symbol = "circle"
      quiet = false
    } else if taskFirst && note.tasks.done == note.tasks.total && note.tasks.total > 0 {
      text = "All tasks complete"
      symbol = "checkmark.circle.fill"
      quiet = false
    } else if !summary.isEmpty {
      text = String(summary.prefix(260))
      symbol = nil
      quiet = false
    } else if !note.classPassages.isEmpty {
      text = "Class notes available"
      symbol = "waveform"
      quiet = false
    } else {
      text = note.tasks.total == 0 ? "Open to write" : "Checklist"
      symbol = note.tasks.total == 0 ? "pencil.line" : "checklist"
      quiet = true
    }
  }

  func view(look: StudioLook, lines: Int, compact: Bool = false) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      if let symbol {
        Image(systemName: symbol)
          .font(.caption)
          .foregroundStyle(quiet ? look.ink.opacity(0.6) : look.accent).accessibilityHidden(true)
      }
      Text(verbatim: text)
        .font(.system(size: compact ? 11 : 13, design: look.design))
        .foregroundStyle(look.ink.opacity(quiet ? 0.60 : 0.76)).lineSpacing(2)
        .lineLimit(lines).fixedSize(horizontal: false, vertical: true)
    }
  }
}

/// Keep the card itself a single open target. The two buttons are siblings,
/// so opening a preview or starring a note never also opens its editor.
private struct LibraryNoteActions: View {
  let cards: Bool
  let starred: Bool
  let title: String
  let preview: () -> Void
  let star: () -> Void
  @Environment(\.notebookReduceMotion) private var reduced

  var body: some View {
    HStack(spacing: 4) {
      tool(starred ? "star.fill" : "star", name: starred ? "Unstar" : "Star", action: star)
        .foregroundStyle(starred ? .orange : Color.primary)
        .overlay { StudioSpark(selected: starred) }
        .accessibilityAddTraits(starred ? .isSelected : [])
      tool("eye", name: "Preview", action: preview)
    }
    .padding(cards ? 9 : 5)
    .animation(reduced ? nil : StudioTiming.spring, value: starred)
  }

  private func tool(_ symbol: String, name: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 12, weight: .medium))
        .frame(width: 27, height: 27)
        .background(.regularMaterial, in: Circle())
        .overlay { Circle().strokeBorder(.separator.opacity(0.55)) }
        .contentShape(Circle())
    }.buttonStyle(.plain).accessibilityLabel("\(name) \(title)").help("\(name) \(title)")
  }
}

private struct NoteProgress: View {
  let progress: ChecklistProgress
  let tint: Color
  @Environment(\.notebookReduceMotion) private var reduceMotion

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
      .animation(reduceMotion ? nil : StudioTiming.out(StudioTiming.count), value: progress.done)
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
    @Environment(\.notebookReduceMotion) private var reduceMotion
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
        .animation(reduceMotion ? nil : StudioTiming.out(StudioTiming.press), value: hovered)
        .animation(reduceMotion ? nil : (configuration.isPressed ? StudioTiming.out(StudioTiming.press) : StudioTiming.spring), value: configuration.isPressed)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { hovered = $0 }
    }
  }
}

enum FolderAccent {
  static func color(at index: Int) -> Color {
    let shades: [Color] = [.gray, .indigo, .teal, .orange, .purple, .pink, .blue]
    return shades[index % shades.count]
  }
}
