import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct AetherNotesApp: App {
  @AppStorage("AetherNotes.workspaceTheme") private var theme = WorkspaceTheme.style
  @AppStorage("AetherNotes.reduceMotion") private var calm = false
  @AppStorage("AetherNotes.simpleSurfaces") private var simpleSurfaces = false
  @AppStorage("AetherNotes.keepTopGlass") private var keepTopGlass = true
  @AppStorage("AetherNotes.colourfulTools") private var colours: Bool?
  @StateObject private var session = NotesSession()
  @NSApplicationDelegateAdaptor(NotesAppDelegate.self) private var appDelegate

  var body: some Scene {
    Window("Aether Omni", id: "notes") {
      NotesWorkspace(session: session)
        .modifier(NotebookEntrance(delegate: appDelegate))
        .environment(\.calmNotebook, calm)
        .environment(\.simpleNotebookSurfaces, simpleSurfaces)
        .environment(\.keepTopGlass, keepTopGlass)
        .environment(\.colourfulTools, colours)
        .tint(session.vaultStyle.effectiveAccent)
        .environment(\.noteTheme, session.vaultStyle.theme)
        .preferredColorScheme(theme.scheme(for: session.vaultStyle.theme))
        .onAppear {
          appDelegate.session = session
          session.start()
        }
        .onDisappear { _ = session.save() }
        .frame(minWidth: 620, minHeight: 460)
    }
    .defaultSize(width: 1160, height: 740)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("New Note", systemImage: "square.and.pencil") { session.newNote() }
          .keyboardShortcut("n")
          .disabled(session.vault == nil)
        Button("Quick Add…", systemImage: "square.and.pencil") { session.showingQuickAdd = true }
          .keyboardShortcut("a", modifiers: [.command, .option])
          .disabled(session.catalog.notes.isEmpty)
        Button("Quick Class", systemImage: "graduationcap") { session.quickClass() }
          .keyboardShortcut("n", modifiers: [.command, .shift])
          .disabled(session.vault == nil)
      }
      CommandGroup(replacing: .help) {
        Button("Beam Lab…", systemImage: "ruler") { session.showingBeam = true }
          .disabled(session.vault == nil)
        Button("Aether in 60 Seconds…", systemImage: "play.rectangle") { session.showingWalkthrough = true }
      }
      CommandMenu("Vault Tools") {
        Button("Obsidian plugin directory…", systemImage: "puzzlepiece.extension") { session.showingDirectory = true }
        Button("Linked Folders…", systemImage: "externaldrive.badge.icloud") { session.showingStorage = true }
        Divider()
        ForEach(VaultTool.allCases) { tool in
          Button(tool.label, systemImage: tool.symbol) { session.vaultTool = tool }
            .disabled(session.vault == nil || ((tool == .tables || tool == .claudian) && session.note == nil))
        }
      }
      CommandGroup(after: .newItem) {
        Button("Open Vault…", systemImage: "folder") { session.filePanel = .openVault }
          .disabled(session.isImporting)
        Button("Import Notes and Files…", systemImage: "square.and.arrow.down") { session.filePanel = .importFiles }
          .keyboardShortcut("i", modifiers: [.command, .shift])
          .disabled(session.vault == nil || session.isImporting)
        Divider()
        Button("Quick Open…", systemImage: "magnifyingglass") { session.showFinder(.pages) }
          .keyboardShortcut("o")
          .disabled(session.vault == nil)
        Button("Search Notes and Classes…", systemImage: "text.magnifyingglass") { session.showVaultSearch() }
          .keyboardShortcut("f", modifiers: [.command, .shift])
          .disabled(session.vault == nil)
        Button("Study Tutor…", systemImage: "sparkles") { session.openTutor() }
          .keyboardShortcut("j", modifiers: [.command, .shift])
          .disabled(session.vault == nil)
        Button("Ask ChatGPT…", systemImage: WorkspaceCommand.chatStudy.symbol) { session.showingChatStudy = true }
          .disabled(session.vault == nil)
        Button("Research Browser…", systemImage: "safari") { session.openResearch() }
          .keyboardShortcut("b", modifiers: [.option, .command])
          .disabled(session.vault == nil)
        Button("Command Palette…", systemImage: "command") { session.showFinder(.commands) }
          .keyboardShortcut("k")
          .disabled(session.vault == nil)
      }
      CommandGroup(after: .textEditing) {
        Button("Find in This Note…", systemImage: "magnifyingglass") { session.pageCommands.send(.findHere) }
          .keyboardShortcut("f")
          .disabled(session.note == nil || session.isEditing)
      }
      CommandGroup(after: .saveItem) {
        Button("Recently Deleted…", systemImage: "trash") { session.showingBin = true }
          .disabled(session.vault == nil)
        Divider()
        Button("Mind Map", systemImage: "point.3.connected.trianglepath.dotted") { session.showingMindMap = true }
          .keyboardShortcut("m", modifiers: [.option, .command]).disabled(session.note == nil)
        Button("Class Session", systemImage: "waveform") { session.showingLecture = true }
          .keyboardShortcut("l", modifiers: [.command, .shift]).disabled(session.note == nil)
        Button("Export Web Page…", systemImage: "square.and.arrow.up") { session.previewWebPage() }
          .disabled(session.note == nil)
        Button("Save Note", systemImage: "checkmark") { _ = session.save() }
          .keyboardShortcut("s")
          .disabled(session.note == nil)
        Button(session.isEditing ? "Edit Page" : "Markdown Source") {
          if !session.isEditing || session.save() { session.isEditing.toggle() }
        }
        .keyboardShortcut("e")
        .disabled(session.note == nil)
      }
      CommandGroup(after: .toolbar) {
        Button("Previous Note Tab") { session.cycleTab(-1) }
          .keyboardShortcut(.tab, modifiers: [.control, .shift])
          .disabled(session.note == nil || session.openPages.count < 2)
        Button("Next Note Tab") { session.cycleTab(1) }
          .keyboardShortcut(.tab, modifiers: .control)
          .disabled(session.note == nil || session.openPages.count < 2)
        Button("Reopen Closed Note") { session.reopenTab() }
          .keyboardShortcut("t", modifiers: [.shift, .command])
          .disabled(session.closedPages.isEmpty)
        Divider()
        Button("Go Back") { session.travel(-1) }.keyboardShortcut("[")
          .disabled(session.historyDestination(-1) == nil)
        Button("Go Forward") { session.travel(1) }.keyboardShortcut("]")
          .disabled(session.historyDestination(1) == nil)
        Divider()
        Button(session.inspectorOpen ? "Hide Page Tools" : "Show Page Tools") {
          session.inspectorOpen.toggle()
        }
        .keyboardShortcut("i", modifiers: [.option, .command])
        .disabled(session.note == nil || session.isEditing || session.writingFocus)
        Button(session.writingFocus ? "Exit Writing Focus" : "Enter Writing Focus") {
          session.toggleWritingFocus()
        }
        .keyboardShortcut(.return, modifiers: [.command, .option])
        .disabled(session.note == nil)
      }
    }
    Settings { WorkspaceSettings(session: session).environment(\.calmNotebook, calm) }
  }
}

@MainActor
final class NotesAppDelegate: NSObject, NSApplicationDelegate {
  weak var session: NotesSession?
  weak var window: NSWindow?

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard session?.save() != false else { return .terminateCancel }
    QuickDictation.shared.cancel()
    let capture = LectureCapture.shared
    Task {
      if capture.needsShutdown {
        guard await capture.prepareForQuit() else {
          sender.reply(toApplicationShouldTerminate: false)
          return
        }
      }
      closeAfterSaving(sender)
    }
    return .terminateLater
  }
}

// Sidebar widths change at useful breakpoints. A continuously resized
// native List remeasures every visible excerpt and moves the text caret
// even when no new row would fit. Keep the editor as a stable second child.
enum NotebookColumn {
  static func width(at available: CGFloat) -> CGFloat {
    guard available.isFinite, available >= 610 else { return 0 }
    if available < 654 { return 170 }
    return available < 704 ? 194 : 214
  }
}

private struct NotePair<ListPane: View, DetailPane: View>: View {
  let list: ListPane?
  let editor: DetailPane
  var body: some View {
    GeometryReader { area in
      let width = NotebookColumn.width(at: area.size.width)
      HStack(spacing: 0) {
        if let list, width > 0 {
          list.frame(width: width)
          Divider()
        }
        editor.frame(minWidth: 0, maxWidth: .infinity)
      }
    }
  }
}

private struct NotesWorkspace: View {
  @ObservedObject var session: NotesSession
  @AppStorage("AetherNotes.paperRuling") private var showRuling = true
  @AppStorage("AetherNotes.showRecents") private var showRecents = true
  @AppStorage("AetherNotes.showExcerpts") private var showExcerpts = true
  @Environment(\.openSettings) private var openSettings
  @State private var pendingCommand: WorkspaceCommand?
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @State private var afterTour: NotebookWalkthrough.Action?
  @Environment(\.colorScheme) private var colourScheme
  @State private var requestURL = false
  @Environment(\.undoManager) private var documentUndo
  @State private var arranging = false
  @State private var requestFolder = false
  @State private var address = ""
  @State private var folderName = ""
  private var importing: Bool { session.isImporting }
  @Environment(\.scenePhase) private var scenePhase
  @State private var navigationColumns: NavigationSplitViewVisibility = .automatic
  @FocusState private var editorFocused: Bool

  private var hideNoteList: Bool { session.writingFocus || (session.inspectorOpen && !session.isEditing) }

  var body: some View {
    NavigationSplitView(columnVisibility: Binding(
      get: { session.writingFocus ? .detailOnly : navigationColumns },
      set: { requested in
        if session.writingFocus {
          guard requested != .detailOnly else { return }
          session.toggleWritingFocus()
        }
        navigationColumns = requested
      }
    )) {
      sidebar.navigationSplitViewColumnWidth(min: 185, ideal: 240, max: 330)
    } detail: {
      if session.note == nil {
        LibraryBrowser(session: session)
          .modifier(PageArrival(folder: true)).id(session.folder ?? session.vault)
          .searchable(text: $session.search, placement: .toolbar, prompt: "Find a note or ask")
          .onSubmit(of: .search) {
            let query = session.search.trimmingCharacters(in: .whitespacesAndNewlines)
            if !query.isEmpty { session.showVaultSearch(query, ask: query.hasSuffix("?")) }
          }
          .dropDestination(for: URL.self) { urls, _ in
            guard !urls.isEmpty, !importing, session.vault != nil else { return false }
            importItems(urls)
            return true
          }
      } else {
        NotePair(list: hideNoteList ? nil : noteList, editor: detail)
          .navigationTitle(session.title)
      }
    }
    .background { AdaptiveWindowGlass().ignoresSafeArea() }
    .containerBackground(.clear, for: .window)
    .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    .navigationSplitViewStyle(.balanced)
    .sheet(isPresented: $session.showingSwitcher, onDismiss: {
      if let command = pendingCommand {
        pendingCommand = nil
        perform(command)
      }
    }) {
      QuickSwitcher(session: session) { command in
        pendingCommand = command
        session.showingSwitcher = false
      }
    }
    .sheet(isPresented: $session.showingVaultSearch, onDismiss: {
      if let request = session.searchHandoff {
        session.searchHandoff = nil
        perform(request)
      } else if session.classReveal != nil { session.showingLecture = true }
    }) { VaultSearchPanel(session: session) }
    .sheet(isPresented: Binding(
      get: { session.researchTab != nil && (session.note == nil || session.isEditing) },
      set: { if !$0 && (session.note == nil || session.isEditing) { session.closeResearch() } }
    )) {
      if let tab = session.researchTab {
        ResearchShelf(tab: tab, close: session.closeResearch,
          notebook: session.semanticSuggestions ? session.semanticNotebook : nil, creatingNote: session.note == nil) { markup in
          session.keepResearch(markup, from: tab, undo: documentUndo)
        }.frame(minWidth: 440, idealWidth: 810, minHeight: 362, idealHeight: 630)
          .environment(\.noteTheme, session.vaultStyle.theme)
          .onExitCommand { session.closeResearch() }
      }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active { session.reviewExternalChanges() }
    }
    .sheet(item: $session.coverTarget) { target in
      CoverChooser(session: session, target: target).environment(\.noteTheme, session.vaultStyle.theme)
    }
    .sheet(item: $session.emblemTarget) { target in
      EmblemPicker(session: session, target: target).environment(\.noteTheme, session.vaultStyle.theme)
    }
    .sheet(isPresented: $session.showingChatStudy) {
      ChatGPTStudySheet(session: session).environment(\.noteTheme, session.vaultStyle.theme)
    }
    .sheet(isPresented: $session.showingDirectory) { PluginDirectory(note: session.note) }
    .sheet(isPresented: $session.showingStorage) { StorageShelf(session: session) }
    .sheet(isPresented: $session.showingQuickAdd) { QuickAddSheet(session: session, history: documentUndo) }
    .sheet(isPresented: $session.showingTasks) { VaultTasks(session: session) }
    .sheet(isPresented: $session.showingBin) { RecentlyDeletedView(session: session) }
    .sheet(item: $session.tutorRequest) { request in
      TutorView(session: session, request: request)
    }
    .sheet(isPresented: $session.showingMindMap, onDismiss: {
      if session.classReveal != nil { session.showingLecture = true }
      else if let next = session.afterMap {
        session.afterMap = nil
        session.tutorRequest = next
      }
    }) {
      if let note = session.note { NoteMindMap(session: session, note: note) }
    }
    .sheet(isPresented: $session.showingLecture, onDismiss: { session.classReveal = nil }) {
      if let note = session.note {
        LecturePanel(text: NoteFiles.body(session.text), noteURL: note, initialSession: session.classReveal?.lecture,
                     session: session, searchMatch: session.classReveal)
      }
    }
    .sheet(item: $session.webExport) { StudyPageSheet(page: $0) }
    .sheet(item: $session.previewNote) { NotePreview(session: session, first: $0) }
    .sheet(item: $session.vaultTool, onDismiss: {
      if let next = session.afterMap {
        session.afterMap = nil
        session.tutorRequest = next
      }
    }) { tool in
      switch tool {
      case .atlas: VaultAtlas(session: session)
      case .copilot: VaultCopilotPanel(session: session)
      case .history: VaultGitHistoryView(session: session)
      case .tables:
        if let note = session.note {
          AdvancedTablesView(session: session, note: note, documentUndo: documentUndo)
        }
      case .calendar: DailyNotesCalendarView(session: session)
      case .taskNotes: TaskNotesView(session: session)
      case .claudian:
        if let note = session.note { ClaudianView(session: session, note: note) }
      case .styleSettings: StyleSettingsView(session: session)
      case .kanban: KanbanView(session: session, undo: documentUndo)
      }
    }
    .sheet(isPresented: $arranging) {
      if let note = session.note {
        ArrangeBlocks(session: session, note: note, documentUndo: documentUndo)
      }
    }
    .toolbar {
      ToolbarItemGroup(placement: .navigation) {
        Button("Back", systemImage: "chevron.backward") { session.travel(-1) }
          .disabled(session.historyDestination(-1) == nil).help("Back (⌘[)")
        Button("Forward", systemImage: "chevron.forward") { session.travel(1) }
          .disabled(session.historyDestination(1) == nil).help("Forward (⌘])")
      }
      ToolbarItemGroup {
        LectureRecordingIndicator(session: session)
        Button("Quick Open", systemImage: "doc.text.magnifyingglass") {
          session.showFinder(.pages)
        }
        .help("Find a page anywhere in this vault (⌘O)")
        .disabled(session.vault == nil)
        Button("New Note", systemImage: "square.and.pencil") { session.newNote() }
          .help("New Note (⌘N)")
          .disabled(session.vault == nil)
        if let note = session.note {
          Button("Mind map", systemImage: "point.3.connected.trianglepath.dotted") { session.showingMindMap = true }
            .help("Compare related notes (⌥⌘M)")
          Button("Class session", systemImage: "waveform") { session.showingLecture = true }
            .help("Record, transcribe or review this class (⇧⌘L)")
          Button {
            session.toggleWritingFocus()
          } label: {
            Label(session.writingFocus ? "Exit Focus" : "Focus",
                  systemImage: session.writingFocus ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
              .labelStyle(.titleAndIcon)
          }
          .help(session.writingFocus ? "Restore navigation (⌥⌘Return)" : "Give this note the full window (⌥⌘Return)")
          if !session.isEditing && !session.writingFocus {
            Button(session.inspectorOpen ? "Hide Page Tools" : "Show Page Tools", systemImage: "sidebar.right") {
              session.inspectorOpen.toggle()
            }.help("Insert, Format, Style and Info (⌥⌘I)")
          }
          Menu("Page actions", systemImage: "ellipsis.circle") {
            SetHomeButton(session: session, page: note)
            ChangeEmblemButton(session: session, url: note)
            Button("Ask ChatGPT…", systemImage: WorkspaceCommand.chatStudy.symbol) { session.showingChatStudy = true }
            Button("Export Web Page…", systemImage: "square.and.arrow.up") { session.previewWebPage() }
            Button("Show Folder Library", systemImage: "folder") { session.showFolder(session.folder) }
            Button(VaultTool.tables.label, systemImage: VaultTool.tables.symbol) { session.vaultTool = .tables }
            if !session.isEditing {
              Button("Arrange blocks", systemImage: "arrow.up.arrow.down") { arranging = true }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            }
            Button(session.pins.contains(note.path) ? "Unstar" : "Star", systemImage: "star") { session.togglePin(note) }
            Button(session.isEditing ? "Show Page" : "Markdown Source", systemImage: "text.alignleft") {
              if !session.isEditing || session.save() { session.isEditing.toggle() }
            }
            Divider()
            TrashNoteButton(session: session, url: note)
          }
        }
      }
    }
    .onChange(of: session.filePanel) { _, panel in
      guard let panel else { return }
      session.filePanel = nil
      switch panel {
      case .openVault: chooseVault()
      case .importFiles: chooseImports()
      }
    }
    .sheet(isPresented: $session.showingBeam) {
      BeamStudio(studio: session.vaultStyle.theme?.studio ?? .blue,
                 calm: UserDefaults.standard.bool(forKey: "AetherNotes.reduceMotion")) { beam in
        session.startForcePractice(dark: colourScheme == .dark, beam: beam)
      }
    }
    .sheet(isPresented: $session.showingWalkthrough, onDismiss: {
      let action = afterTour
      afterTour = nil
      switch action {
      case .practice: session.startForcePractice(dark: colourScheme == .dark)
      case .importNote: session.filePanel = .importFiles
      case nil: break
      }
    }) {
      NotebookWalkthrough(look: session.vaultStyle.look,
        destination: (session.folder ?? session.vault)?.lastPathComponent,
        canImport: !importing) { action in
          afterTour = action
          session.showingWalkthrough = false
        }
    }
    .alert("Import Web Page", isPresented: $requestURL) {
      TextField("https://", text: $address)
      Button("Import") {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
          ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.host != nil
        else {
          session.error = "Enter a complete HTTP or HTTPS address."
          return
        }
        importItems([url])
      }
      Button("Cancel", role: .cancel) {}
    }
    .alert("New Folder", isPresented: $requestFolder) {
      TextField("Folder name", text: $folderName)
      Button("Create") { session.newFolder(folderName) }
      Button("Cancel", role: .cancel) {}
    }
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if let receipt = session.undoDeletion {
        DeletionToast(session: session, row: receipt)
          .id(receipt.id)
          .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
      }
      if let page = session.externalRevision, session.note == page, !session.isDirty {
        HStack(spacing: 9) {
          Label("This note changed in its linked folder.", systemImage: "icloud.and.arrow.down")
          Spacer()
          Button("Reload from disk") { session.refresh() }
          Button("Keep open") { session.externalRevision = nil }
        }.font(.callout).padding(12).workspaceGlass(radius: 14).padding(8)
      }
      if importing {
        ProgressView("Importing…").controlSize(.small).padding(9)
      }
      if let error = session.error {
        HStack(spacing: 12) {
          Label(error, systemImage: "exclamationmark.circle").font(.callout)
          Spacer()
          if session.isDirty {
            Button("Save a Copy") { session.saveCopy() }
            Button("Retry Save") { _ = session.save() }
          } else {
            Button("Dismiss") { session.error = nil }
          }
        }.padding(12).workspaceGlass(radius: 14).padding(8)
      }
    }
  }

  private func perform(_ command: WorkspaceCommand) {
    switch command {
    case .walkthrough: session.showingWalkthrough = true
    case .importFiles: session.filePanel = .importFiles
    case .findHere: session.pageCommands.send(.findHere)
    case .cover:
      if let note = session.note { session.coverTarget = EmblemTarget(id: note, folder: false) }
    case .emblem:
      if let note = session.note { session.emblemTarget = EmblemTarget(id: note, folder: false) }
    case .chatStudy: session.showingChatStudy = true
    case .storage: session.showingStorage = true
    case .web(let engine, let text): session.openResearch(.init(engine: engine, query: text))
    case .tutor(let prompt): session.tutorRequest = TutorRequest(prompt: prompt)
    case .find(let term): session.showVaultSearch(term)
    case .recap:
      if session.save() { session.recapRequest = UUID() }
    case .connect:
      if session.save() { session.connectTopics(manual: true) }
      session.showingMindMap = true
    case .tasks: session.showingTasks = true
    case .themed: session.vaultTool = .styleSettings
    case .applyTheme(let preset):
      var style = session.vaultStyle
      style.choose(preset)
      session.setVaultStyle(style)
    case .newNote: session.newNote()
    case .quickAdd: session.showingQuickAdd = true
    case .goHome: if let home = session.homeNote { session.openLinkedPage(home) }
    case .makeHome: if let page = session.note { session.setHome(page == session.homeNote ? nil : page) }
    case .quickClass: session.quickClass()
    case .recording: session.showingLecture = true
    case .exportPage: session.previewWebPage()
    case .search: session.showVaultSearch()
    case .recentlyDeleted: session.showingBin = true
    case .mindMap: session.showingMindMap = true
    case .allNotes: session.showFolder(nil)
    case .star: if let note = session.note { session.togglePin(note) }
    case .focus: session.toggleWritingFocus()
    case .source:
      if !session.isEditing || session.save() { session.isEditing.toggle() }
    case .pageTools: session.inspectorOpen.toggle()
    case .settings: openSettings()
    case .tool(let tool): session.vaultTool = tool
    }
  }

  private func sidebarTitle(_ label: String, look: StudioLook) -> some View {
    Text(verbatim: label).font(.system(size: 12, weight: .semibold, design: look.design))
      .foregroundStyle(look.ink.opacity(0.78)).accessibilityAddTraits(.isHeader)
  }

  private var sidebar: some View {
    let selection = Binding<URL?>(
      get: { session.folder ?? session.vault },
      set: { session.showFolder($0 == session.vault ? nil : $0) })
    let pinned = session.pinnedNotes
    let recent = showRecents ? session.recentNotes : []
    let look = session.vaultStyle.look
    return VStack(spacing: 0) {
      List(selection: selection) {
        Section {
          Button { session.showVaultSearch(session.search) } label: {
            ToolLabel("Search", systemImage: "magnifyingglass", tone: .blue).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).help("Find text in notes, scripts and recordings (⇧⌘F)").disabled(session.vault == nil)
          Button { session.showFinder(.commands) } label: {
            ToolLabel("Command Palette", systemImage: "command", tone: .theme).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain)
            .disabled(session.vault == nil)
          Button { session.showingStorage = true } label: {
            ToolLabel("Linked folders", systemImage: session.isLinked ? "checkmark.icloud.fill" : "icloud", tone: .teal)
              .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).help("Choose a Google Drive, OneDrive, iCloud Drive or Dropbox folder")
          if let home = session.homeNote, let item = session.indexedNote(home) {
            Button { session.openLinkedPage(home) } label: {
              ToolLabel("\(item.title)", systemImage: "house.fill", tone: .theme)
                .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help("Home note · " + session.relativePath(item))
              .contextMenu { SetHomeButton(session: session, page: home) }
          }
          if let vault = session.vault {
            ToolLabel("All Notes", systemImage: look.icon("books.vertical"), tone: .theme).tag(vault)
          }
        }
        Section {
          Button { session.openTutor() } label: {
            ToolLabel("Study Tutor", systemImage: look.icon("sparkles"), tone: .orange)
              .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).help("Ask about a topic or try a physics lesson (⇧⌘J)")
          Button { session.showingChatStudy = true } label: {
            ToolLabel("Ask ChatGPT", systemImage: WorkspaceCommand.chatStudy.symbol, tone: .green)
              .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).help("Review up to five notes and ask ChatGPT online")
          Button { session.vaultTool = .atlas } label: {
            ToolLabel("Vault Map", systemImage: look.icon(VaultTool.atlas.symbol), tone: .lilac)
              .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Button { session.showingTasks = true } label: {
            ToolLabel("Tasks", systemImage: look.icon("checklist"), tone: .teal).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Button { session.vaultTool = .calendar } label: {
            ToolLabel("Calendar", systemImage: look.icon(VaultTool.calendar.symbol), tone: .rose).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain)
          Button { session.showingBin = true } label: {
            ToolLabel("Recently Deleted", systemImage: "trash", tone: .theme)
              .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain)
        } header: { sidebarTitle("Tools", look: look) }
        .disabled(session.vault == nil)
        if !pinned.isEmpty {
          Section {
            ForEach(pinned) { page in
              Button {
                session.openLinkedPage(page.url)
              } label: {
                Label { Text(page.title).lineLimit(1) } icon: {
                  EmblemMark(icon: session.emblems[page.url], fallback: "star.fill", look: look)
                }
              }.buttonStyle(.plain)
                .contextMenu { ChangeEmblemButton(session: session, url: page.url) }
            }
          } header: { sidebarTitle("Starred", look: look) }
        }
        if !recent.isEmpty {
          Section {
            ForEach(recent) { page in
              Button { session.openLinkedPage(page.url) } label: {
                Label { Text(page.title) } icon: {
                  EmblemMark(icon: session.emblems[page.url], fallback: page.url == session.note ? "doc.text.fill" : look.icon("doc.text"), look: look)
                }
                  .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
              }.buttonStyle(.plain).help(session.relativePath(page))
                .contextMenu { RecentNoteMenu(session: session, page: page) }
            }
          } header: { sidebarTitle("Recent Notes", look: look) }
        }
        Section {
          if session.vault != nil {
            OutlineGroup(session.libraryIndex.tree, children: \.children) { entry in
              let count = session.libraryIndex.noteCount(in: entry.folder.url)
              Label {
                HStack {
                  Text(entry.folder.title).lineLimit(1)
                  Spacer()
                  Text(String(count.total))
                    .accessibilityLabel(count.description).help(count.description)
                    .font(.caption).foregroundStyle(look.ink.opacity(0.64)).monospacedDigit()
                }
              } icon: {
                EmblemMark(icon: session.emblems[entry.folder.url], fallback: look.icon("folder.fill"), look: look)
                  .foregroundStyle(look.preset == nil ? FolderAccent.color(at: session.libraryIndex.rootPosition[entry.folder.url, default: 0]) : look.contrasting)
              }
              .tag(entry.folder.url)
              .contextMenu { ChangeEmblemButton(session: session, url: entry.folder.url, folder: true) }
            }
          }
        } header: { sidebarTitle("Folders", look: look) }
      }
      .listStyle(.sidebar)
      .labelStyle(StudioNavLabel(look: look))
      .font(.system(size: 13, weight: .medium, design: look.design))
      .scrollContentBackground(.hidden)
      .safeAreaInset(edge: .top, spacing: 1) {
        Button { session.vaultTool = .styleSettings } label: {
          HStack(spacing: 10) {
            WorkspaceBadge(look: look)
            VStack(alignment: .leading, spacing: 2) {
              Text(session.vault?.lastPathComponent ?? "Aether Omni")
                .font(.system(size: 15, weight: .semibold, design: look.design))
                .lineLimit(2).multilineTextAlignment(.leading).minimumScaleFactor(0.88)
                .fixedSize(horizontal: false, vertical: true)
              Text(look.name).font(.caption.weight(.medium)).foregroundStyle(look.ink.opacity(0.67)).lineLimit(1)
            }
            Spacer(minLength: 1)
            Image(systemName: "paintpalette").foregroundStyle(look.accent).font(.callout)
          }.padding(.horizontal, 11).padding(.vertical, 9).contentShape(Rectangle())
        }.buttonStyle(.plain).workspaceGlass(radius: look.radius - 4, tint: look.accent.opacity(0.07), interactive: !reduceMotion)
          .padding(.horizontal, 11).padding(.top, 6).padding(.bottom, 6)
          .accessibilityLabel("Change theme, " + look.name)
          .accessibilityValue(session.vault?.lastPathComponent ?? "Aether Omni")
          .help("Change the theme for " + (session.vault?.lastPathComponent ?? "this vault"))
      }
      HStack {
        Button("Open Vault", systemImage: "folder") { chooseVault() }
        Spacer()
        Menu("Import", systemImage: "square.and.arrow.down") {
          Button("Import Notes and Files…") { session.filePanel = .importFiles }
          Button("Import Web Page…") {
            address = ""
            requestURL = true
          }
        }
        .help("Import into the selected folder")
        .disabled(session.vault == nil || importing)
        .labelStyle(.iconOnly).menuIndicator(.hidden).fixedSize()
        SettingsLink { Label("Workspace Settings", systemImage: "slider.horizontal.3") }
          .labelStyle(.iconOnly).help("Workspace Settings (⌘,)")
        Button("New Folder", systemImage: "folder.badge.plus") {
          folderName = ""
          requestFolder = true
        }
        .labelStyle(.iconOnly)
        .help("Create a folder")
        .disabled(session.vault == nil)
      }
      .buttonStyle(.borderless)
      .padding(.horizontal, 12).padding(.vertical, 9)
      .workspaceGlass(radius: 14)
      .padding(9)
    }
    .navigationTitle(session.vault?.lastPathComponent ?? "Aether Omni")
    .background { WorkspaceBackdrop(frosted: true, windowPane: true).ignoresSafeArea(.container, edges: .vertical) }
  }

  private var noteList: some View {
    let notes = session.visibleNotes
    let selection = Binding<URL?>(
      get: { session.note },
      set: { if let url = $0 { session.openNote(url) } })
    return VStack(spacing: 0) {
      HStack {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
        TextField("Find a note", text: $session.search)
          .textFieldStyle(.plain)
          .accessibilityLabel("Find a note")
        Button("Refresh", systemImage: "arrow.clockwise") { session.refresh() }
          .labelStyle(.iconOnly)
          .help("Refresh notes from disk")
          .buttonStyle(.borderless)
      }
      .padding(.horizontal, 11).padding(.vertical, 8)
      .notebookBar(radius: 11)
      .padding(9)
      List(notes, selection: selection) { note in
        VStack(alignment: .leading, spacing: 4) {
          Text(note.title).font(.headline).lineLimit(1)
          if showExcerpts && !note.summary.isEmpty {
            Text(note.summary).font(.callout).lineLimit(1).foregroundStyle(.secondary)
          }
        }
        .padding(.vertical, 5)
        .tag(note.url)
        .contextMenu {
          Button("Preview note", systemImage: "eye") { session.previewNote = note }
          TrashNoteButton(session: session, url: note.url)
        }
      }
      .listStyle(.inset(alternatesRowBackgrounds: false))
      .scrollContentBackground(.hidden)
      .overlay {
        if notes.isEmpty {
          ContentUnavailableView(
            session.search.isEmpty ? "No notes yet" : "No matching notes", systemImage: "note.text")
        }
      }

    }
    .background { WorkspaceBackdrop(frosted: true, windowPane: true).ignoresSafeArea(.container, edges: .vertical) }
    .dropDestination(for: URL.self) { urls, _ in
      guard !urls.isEmpty, !importing, session.vault != nil else { return false }
      importItems(urls)
      return true
    }
  }

  @ViewBuilder private var detail: some View {
    if let note = session.note {
      VStack(spacing: 0) {
        if session.isEditing {
          HStack {
            Text(session.title).font(.subheadline.weight(.semibold)).lineLimit(1)
            Spacer()
            DocumentStatus(session: session, note: note)
          }
          .padding(.horizontal, 20).padding(.vertical, 10)
          .notebookBar(radius: 14)
          .padding(.horizontal, 10).padding(.vertical, 5)
          TextEditor(text: Binding(get: { session.text }, set: { session.changeText($0) }))
            .font(.system(.body, design: .monospaced))
            .scrollContentBackground(.hidden)
            .foregroundStyle(session.vaultStyle.theme?.ink ?? NotebookPalette.ink)
            .padding(20)
            .background { if showRuling, let theme = session.vaultStyle.theme { PaperRuling(preset: theme) } }
            .accessibilityLabel("Markdown note editor")
            .focused($editorFocused)
            .onAppear { editorFocused = true }
            .id(note)
        } else {
          WritingDesk(session: session, note: note).id(note)
        }
      }
      .background(session.vaultStyle.theme?.paper ?? NotebookPalette.paper)
    } else {
      ContentUnavailableView {
        Label("Open a note", systemImage: "doc.text")
      } description: {
        Text("Choose a page from the list or create a new one.")
      } actions: {
        Button("New Note") { session.newNote() }.disabled(session.vault == nil)
      }
    }
  }

  private func chooseImports() {
    guard !importing, session.vault != nil else { return }
    let panel = NSOpenPanel()
    panel.title = "Import Notes and Files"
    panel.message = "Choose files or an export. For a note saved on the Aether website, choose the ZIP or its whole unzipped folder to keep your drawings editable."
    panel.canChooseDirectories = true
    panel.canChooseFiles = true
    panel.allowsMultipleSelection = true
    panel.prompt = "Import"
    if panel.runModal() == .OK { importItems(panel.urls) }
  }

  private func chooseVault() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.prompt = "Open Vault"
    if panel.runModal() == .OK, let folder = panel.url {
      do {
        let locations = StorageProvider.locations()
        let root = try NotebookTransfer.checkFolder(folder, locations: locations)
        if StorageProvider.source(of: root, in: locations) == .other {
          session.openVault(root)
        } else {
          session.storageCandidate = root
          session.showingStorage = true
        }
      } catch { session.error = error.localizedDescription }
    }
  }

  private func importItems(_ urls: [URL]) {
    guard !urls.isEmpty, !importing else { return }
    session.isImporting = true
    Task {
      let messages = await session.importURLs(urls)
      if !messages.isEmpty { session.error = messages.joined(separator: "\n") }
      session.isImporting = false
    }
  }
}

struct DocumentStatus: View {
  @ObservedObject var session: NotesSession
  let note: URL

  var body: some View {
    SaveIndicator(session: session, note: note)
    Button("Show in Finder", systemImage: "arrow.up.forward.app") {
      NSWorkspace.shared.activateFileViewerSelecting([note])
    }
    .labelStyle(.iconOnly).buttonStyle(.borderless).help("Show note in Finder")
  }
}

/// Reserve the label's natural width so the first keystroke cannot move
/// toolbar buttons or switch ViewThatFits between its wide and compact forms.
struct SaveIndicator: View {
  let session: NotesSession
  let note: URL
  var compact = false
  @Environment(\.notebookReduceMotion) private var reduceMotion

  var body: some View {
    let dirty = session.isDirty
    let failure = dirty ? session.error : nil
    let label = failure != nil ? "Save failed" : dirty ? "Saving…" : "Saved locally"
    let icon = failure != nil ? "exclamationmark.triangle.fill" : dirty ? "pencil.circle" : "checkmark.circle"
    HStack(spacing: 4) {
      Image(systemName: icon).frame(width: 16)
      if !compact {
        Text("Saved locally").hidden()
          .overlay(alignment: .leading) { Text(verbatim: label) }
          .font(.caption).lineLimit(1)
      }
    }
    .font(compact ? .body : .caption)
    .foregroundStyle(failure != nil ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.secondary))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(verbatim: label))
    .help(failure ?? note.path)
    .contentTransition(reduceMotion ? .identity : .opacity)
    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: dirty)
  }
}
