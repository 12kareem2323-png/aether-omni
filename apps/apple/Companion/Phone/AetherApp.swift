import SwiftUI
import UniformTypeIdentifiers

@main
struct AetherApp: App {
    @AppStorage("aether.mobile.motion") private var motion = true
    var body: some Scene {
        WindowGroup { Library().environment(\.studioMotionEnabled, motion) }
    }
}

private enum Panel: String, Identifiable {
    case capture, review, help, quickClass, beam
    var id: Self { self }
}

struct SearchDestination {
    let id = UUID()
    let url: URL
    let query: String
}

private struct Library: View {
    @FocusState private var searchFocused: Bool
    @State private var jump: SearchDestination?
    @State private var book = Notebook()
    @StudioQuiet private var still
    @State private var bridge = PocketBridge.shared
    @State private var selected: URL?
    @State private var column: NavigationSplitViewColumn = .sidebar
    @State private var panel: Panel?
    @State private var importing = false
    @State private var importingFolder = false
    @State private var didLoad = false
    @State private var preparingPractice = false
    @State private var openedClass: URL?
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.scenePhase) private var phase
    @AppStorage("aether.mobile.appearance") private var appearance = "Style"
    @AppStorage("aether.mobile.studio") private var studio = StudyStudio.blue

    private var scheme: ColorScheme? {
        switch appearance {
        case "Light": .light
        case "Dark": .dark
        case "Style": studio.scheme
        default: nil
        }
    }
    private func changeStyle() {
        studio = studio.opposite
        appearance = "Style"
    }

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            sidebar
                .navigationTitle("Aether")
                .searchable(text: $book.query, prompt: "Search all note text")
                .searchFocused($searchFocused)
                .refreshable { await bridge.start(); await book.refresh() }
                .toolbar { actions }
                .navigationSplitViewColumnWidth(min: 290, ideal: 345, max: 430)
        } detail: {
            if let selected {
                EditorPage(url: selected, book: book, destination: jump?.url == selected ? jump : nil,
                           open: { show($0) }, remove: { remove(selected, toTrash: true) })
                    .id(selected)
            } else {
                Welcome(studio: studio, lab: { panel = .beam }, create: { newNote() }, capture: { panel = .capture }, importFile: { beginImport(folder: false) },
                        practise: startPractice, preparing: preparingPractice)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .preferredColorScheme(scheme)
        .tint(appearance == "Style" ? (studio == .blue ? StudyStudio.rgb(0xabb8ff) : .black) : .accentColor)
        .task {
            await bridge.start()
            #if DEBUG && targetEnvironment(simulator)
            let flags = ProcessInfo.processInfo.arguments
            if !didLoad, flags.contains("-AetherUIFixture"), flags.contains("-AetherSearchFixture"),
               let existing = try? await PocketStore.live.list(), existing.isEmpty {
                let body = "# Field notebook\n\n" +
                    String(repeating: "Review the length of each support before measuring.\n", count: 70) +
                    "\n## Observation ✏️\n\nThe café is the reference point for this reading.\n\n- [ ] Check the new reading near the café\n"
                _ = try? await PocketStore.live.create(body)
                _ = try? await PocketStore.live.create("# Class plan\n\nMaterials for tomorrow.")
            }
            if !didLoad, flags.contains("-AetherUIFixture"), flags.contains("-AetherConnectionFixture"),
               let existing = try? await PocketStore.live.list(), existing.isEmpty {
                _ = try? await PocketStore.live.create("# Revision\n\nThe novel changes narrator midway through the final chapter.")
                _ = try? await PocketStore.live.create("# Lifting a mass\n\nAn object stores more energy in the Earth's gravitational field when it is lifted higher.")
                _ = try? await PocketStore.live.create("# Beam lab\n\nCheck the heights in [[Height]].")
                if let current = try? await PocketStore.live.create("# Height\n\nRaising a load increases its gravitational potential energy even when it is stationary.") {
                    show(current.id)
                }
            }
            #endif
            await book.refresh()
            if !didLoad, size == .regular, selected == nil { selected = book.notes.first?.id }
            didLoad = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            book.releaseCache()
        }
        .onChange(of: selected) { old, next in
            if next != jump?.url { jump = nil }
            if let old, old != next { Task { await book.flush(except: selected) } }
        }
        .onChange(of: book.filter) { _, _ in
            if let selected, book.filter == .deleted || (!book.searching && !book.visible.contains(where: { $0.id == selected })) {
                self.selected = nil
                column = .sidebar
            }
        }
        .onChange(of: bridge.changes) { _, _ in Task { await book.refresh() } }
        .onChange(of: phase) { _, next in
            if next == .active {
                Task { await bridge.start(); await book.refresh() }
            } else {
                Task {
                    if let selected, let active = book.drafts[selected] { await active.save() }
                    await book.flush(except: selected)
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: importingFolder ? [.folder] : [.plainText, UTType(filenameExtension: "md") ?? .text,
                                                                      UTType(filenameExtension: "markdown") ?? .text]) { result in
            do { newNote(importURL: try result.get()) }
            catch let error as CocoaError where error.code == .userCancelled { return }
            catch { book.problem = error.localizedDescription }
        }
        .sheet(item: $panel, onDismiss: {
            if let openedClass { self.openedClass = nil; show(openedClass) }
        }) { sheet in
            switch sheet {
            case .capture:
                QuickCapture(bridge: bridge) { review in
                    panel = nil
                    book.filter = .all
                    book.scope = .everything
                    book.query = ""
                    Task { await book.refresh() }
                    if review { column = .sidebar }
                }
            case .quickClass:
                NewClass { subject in
                    guard let url = await book.newClass(subject) else { return false }
                    openedClass = url
                    return true
                }
            case .beam:
                BeamStudio(studio: studio) { beam in
                    guard let url = await book.newPractice(beam: beam) else { return false }
                    openedClass = url
                    return true
                }.preferredColorScheme(studio.scheme)
            case .review: ReviewInbox(bridge: bridge)
            case .help: ConnectionGuide(bridge: bridge, appearance: $appearance)
            }
        }
        .alert("Aether", isPresented: Binding(get: { book.problem != nil || bridge.warning != nil }, set: {
            if !$0 { book.problem = nil; bridge.warning = nil }
        })) {
            Button("OK", role: .cancel) {}
        } message: { Text(book.problem ?? bridge.warning ?? "") }
    }

    private var sidebar: some View {
        List(selection: $selected) {
            Section {
                HStack(spacing: 7) {
                    Picker("View", selection: $book.filter) {
                        ForEach(Notebook.Filter.allCases) { filter in Text(filter.rawValue).tag(filter) }
                    }
                    .pickerStyle(.segmented).accessibilityIdentifier("library.filter")
                    if book.filter == .all { filters }
                }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
            if book.filter == .all && book.scope != .everything {
                Section {
                    Button {
                        book.scope = .everything
                    } label: {
                        HStack {
                            Label(book.scope.rawValue, systemImage: book.scope.symbol)
                                .contentTransition(still ? .identity : .opacity)
                                .animation(still ? nil : StudioTiming.out(StudioTiming.page), value: book.scope)
                            Spacer()
                            Image(systemName: "xmark.circle.fill")
                        }.font(.subheadline.weight(.medium))
                    }
                    .accessibilityLabel("Clear filter, " + book.scope.rawValue)
                    .accessibilityIdentifier("library.clearScope")
                }
            }
            if book.filter == .all && book.query.isEmpty && book.scope == .everything {
                Section {
                    ClassCard(studio: studio, start: { panel = .quickClass }, lab: { panel = .beam }, change: changeStyle)
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            if !bridge.state.reviews.isEmpty {
                Section {
                    Button { panel = .review } label: {
                        Label("Review drafts", systemImage: "checkmark.seal")
                            .badge(bridge.state.reviews.count)
                    }.accessibilityIdentifier("library.review")
                }
            }
            if book.results.skipped > 0 {
                Label("Some notes could only be searched by preview. Pull to refresh.", systemImage: "exclamationmark.circle")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if book.searching && book.visible.isEmpty {
                HStack { Spacer(); ProgressView("Finding notes…"); Spacer() }.listRowBackground(Color.clear)
            } else if book.visible.isEmpty && didLoad {
                Section {
                    if !book.query.isEmpty {
                        ContentUnavailableView.search(text: book.query)
                    } else if book.scope != .everything {
                        ContentUnavailableView("No matching notes", systemImage: book.scope.symbol,
                                               description: Text("Clear the filter to see your other notes."))
                    } else if book.filter == .deleted {
                        ContentUnavailableView("No deleted notes", systemImage: "trash",
                                               description: Text("Deleted notes stay here until restored."))
                    } else if book.filter == .tasks {
                        ContentUnavailableView {
                            Label("No tasks yet", systemImage: "checklist")
                        } description: { Text("Add a checkbox anywhere in a note or save a quick task.") } actions: {
                            Button("Add task") { panel = .capture }
                        }
                    } else if size == .regular {
                        ContentUnavailableView("No notes yet", systemImage: "tray",
                                               description: Text("Your most recent notes will appear here."))
                    } else {
                        Welcome(studio: studio, lab: { panel = .beam }, create: { newNote() }, capture: { panel = .capture }, importFile: { beginImport(folder: false) },
                        practise: startPractice, preparing: preparingPractice)
                            .listRowInsets(EdgeInsets())
                    }
                }.listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(book.visible) { note in
                        if book.filter == .deleted {
                            VStack(alignment: .leading) {
                                NoteRow(note: note, tasks: book.results.tasks[note.id], match: book.results.matches[note.id])
                                Button("Restore", systemImage: "arrow.uturn.backward") {
                                    remove(note.id, toTrash: false)
                                }.buttonStyle(.bordered).accessibilityIdentifier("library.restore")
                            }
                        } else {
                            Group {
                                if let hit = book.results.matches[note.id] {
                                    Button {
                                        searchFocused = false
                                        jump = SearchDestination(url: note.url, query: hit.query)
                                        show(note.url)
                                    } label: {
                                        NoteRow(note: note, tasks: book.results.tasks[note.id], match: hit)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("library.match")
                                } else {
                                    NavigationLink(value: note.url) {
                                        NoteRow(note: note, tasks: book.results.tasks[note.id], match: nil,
                                                selectedStyle: size == .regular && appearance == "Style" && note.url == selected ? studio : nil)
                                    }
                                }
                            }
                                .swipeActions {
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        remove(note.id, toTrash: true)
                                    }
                                }
                                .contextMenu {
                                    ShareLink(item: note.url) {
                                        Label("Share Markdown only", systemImage: "doc.plaintext")
                                    }
                                    Button("Delete", systemImage: "trash", role: .destructive) {
                                        remove(note.id, toTrash: true)
                                    }
                                }
                        }
                    }
                } header: {
                    if !book.query.isEmpty {
                        Text("\(book.visible.count) matching \(book.visible.count == 1 ? "note" : "notes")")
                    } else if book.filter == .tasks {
                        let count = book.results.tasks.values.reduce(0) { $0 + $1.total - $1.completed }
                        Text("\(count) open · \(book.visible.count) \(book.visible.count == 1 ? "note" : "notes")")
                    } else {
                        Text(book.filter == .deleted ? "Recently deleted" : "Recently edited")
                    }
                }
            }
        }.listStyle(.insetGrouped)
        .scrollContentBackground(appearance == "Style" ? .hidden : .automatic)
        .background { if appearance == "Style" { studio.canvas.ignoresSafeArea() } }
        .listSectionSpacing(14)
        .scrollDismissesKeyboard(.interactively)
    }

    private var filters: some View {
        Menu {
            Picker("Filter notes", selection: $book.scope) {
                ForEach(ContentScope.allCases) { choice in
                    Label(choice.rawValue, systemImage: choice.symbol).tag(choice)
                }
            }.pickerStyle(.inline)
        } label: {
            Image(systemName: book.scope == .everything ?
                  "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                .contentTransition(still ? .identity : .symbolEffect(.replace))
                .animation(still ? nil : StudioTiming.spring, value: book.scope == .everything)
                .font(.title3).frame(width: 44, height: 44).contentShape(Circle())
        }.buttonStyle(.borderless).accessibilityLabel("Filter notes")
            .accessibilityIdentifier("library.scope")
            .accessibilityValue(book.scope.rawValue)
    }

    @ToolbarContentBuilder private var actions: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Button("Quick Class", systemImage: "graduationcap") { panel = .quickClass }
                Button("Beam lab", systemImage: "ruler") { panel = .beam }
                    .accessibilityIdentifier("library.menu.beam")
                Button("Try a practice note", systemImage: "pencil.and.outline", action: startPractice)
                    .accessibilityIdentifier("library.menu.practice").disabled(preparingPractice)
                Button("Import a copy", systemImage: "square.and.arrow.down") { beginImport(folder: false) }
                Button("Import note folder", systemImage: "folder.badge.plus") { beginImport(folder: true) }
                Button("Review drafts", systemImage: "checkmark.seal") { panel = .review }
                    .accessibilityIdentifier("library.menu.review")
                Button("Switch to " + studio.opposite.rawValue, systemImage: studio.opposite.symbol, action: changeStyle)
                    .accessibilityIdentifier("library.menu.studio")
                Button("Watch, Siri & settings", systemImage: "gearshape") { panel = .help }
                    .accessibilityIdentifier("library.settings")
            } label: { Label("Library options", systemImage: "ellipsis.circle") }
            .accessibilityIdentifier("library.menu")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button("Quick task", systemImage: "checklist") { panel = .capture }
                .accessibilityIdentifier("library.capture")
            Button("New note", systemImage: "square.and.pencil") { newNote() }
                .keyboardShortcut("n").accessibilityIdentifier("library.new")
        }
    }

    private func show(_ url: URL) {
        searchFocused = false
        selected = url
        column = .detail
    }

    private func beginImport(folder: Bool) {
        importingFolder = folder
        importing = true
    }

    private func startPractice() {
        guard !preparingPractice else { return }
        preparingPractice = true
        let current = selected
        Task {
            defer { preparingPractice = false }
            if let url = await book.newPractice(), selected == current { show(url) }
        }
    }

    private func newNote(importURL: URL? = nil) {
        Task {
            if let url = await book.create(importURL: importURL) { show(url) }
        }
    }

    private func remove(_ url: URL, toTrash: Bool) {
        Task {
            if await book.move(url, toTrash: toTrash) {
                if selected == url { selected = nil; column = .sidebar }
                if !toTrash { book.filter = .all; book.query = ""; column = .sidebar }
            }
        }
    }
}

private struct NoteRow: View {
    @StudioQuiet private var still
    let note: PocketNote
    let tasks: TaskDigest?
    let match: PageMatch?
    var selectedStyle: StudyStudio? = nil
    // On regular-width tablets the persistent selected row uses the split
    // view tint. Match its foreground instead of dimming text twice.
    private var detail: Color {
        switch selectedStyle {
        case .sticker: StudyStudio.rgb(0xededf3)
        case .blue: StudyStudio.rgb(0x171721)
        case nil: .secondary
        }
    }
    private var hasDrawing: Bool { note.text.contains("![Sketch](_assets/sketch-") }
    private var isClass: Bool { note.text.contains("\n## Key ideas\n") }
    private var icon: String {
        if note.isTask { return note.checked ? "checkmark.circle.fill" : "circle" }
        if isClass { return "graduationcap.fill" }
        if hasDrawing { return "pencil.and.scribble" }
        return tasks == nil ? "doc.text" : "checklist"
    }
    private var tint: Color {
        if selectedStyle != nil { return detail }
        if note.isTask || tasks != nil && !isClass { return .teal }
        if hasDrawing { return .orange }
        return isClass ? .indigo : .blue
    }
    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon).font(.callout.weight(.semibold))
                .contentTransition(still ? .identity : .symbolEffect(.replace))
                .animation(still ? nil : StudioTiming.spring, value: icon)
                .foregroundStyle(tint).frame(width: 34, height: 34)
                .background(tint.opacity(0.11), in: .rect(cornerRadius: 10)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(note.title).font(.headline).lineLimit(2)
                    .foregroundStyle(selectedStyle == nil ? Color.primary : detail)
                    .strikethrough(note.checked && (tasks?.total ?? 1) == 1)
                if let match, !match.inTitle {
                    Text(spotlight(match)).font(.subheadline).lineLimit(3)
                } else if let next = tasks?.next, !note.isTask {
                    Text(next).font(.subheadline).foregroundStyle(detail).lineLimit(2)
                } else if !note.excerpt.isEmpty {
                    Text(note.excerpt).font(.subheadline).foregroundStyle(detail).lineLimit(2)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { metadata }.fixedSize(horizontal: true, vertical: true)
                    VStack(alignment: .leading, spacing: 4) { metadata }
                }.font(.caption).foregroundStyle(detail)
            }
        }.padding(.vertical, 5)
            .accessibilityElement(children: .combine)
            .accessibilityValue(note.isTask ? (note.checked ? "Completed" : "Open task") : "Note")
    }

    private func spotlight(_ match: PageMatch) -> AttributedString {
        var line = AttributedString(match.excerpt)
        if let range = line.range(of: match.query, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) {
            line[range].backgroundColor = .yellow.opacity(0.34)
            line[range].inlinePresentationIntent = .stronglyEmphasized
        }
        return line
    }
    @ViewBuilder private var metadata: some View {
        if let tasks {
            Label("\(tasks.completed)/\(tasks.total)", systemImage: tasks.finished ? "checkmark.circle.fill" : "checklist")
                .labelStyle(.titleAndIcon).monospacedDigit()
                .contentTransition(still ? .identity : .numericText(value: Double(tasks.completed)))
                .animation(still ? nil : StudioTiming.out(StudioTiming.count), value: tasks.completed)
                .accessibilityLabel("\(tasks.completed) of \(tasks.total) tasks done")
        }
        if hasDrawing && (isClass || tasks != nil) {
            Image(systemName: "pencil.and.scribble").accessibilityLabel("Has a sketch")
        }
        Text(note.modified, format: .relative(presentation: .named, unitsStyle: .abbreviated))
    }
}

private struct Welcome: View {
    let studio: StudyStudio
    let lab: () -> Void
    let create: () -> Void
    let capture: () -> Void
    let importFile: () -> Void
    let practise: () -> Void
    let preparing: Bool
    @Environment(\.horizontalSizeClass) private var size
    var body: some View {
        if size == .regular {
            ScrollView { contents }.defaultScrollAnchor(.center, for: .alignment)
                .background { studio.canvas.ignoresSafeArea() }
                .environment(\.colorScheme, studio.scheme)
        } else {
            contents
        }
    }

    private var contents: some View {
        VStack(spacing: 16) {
            if size == .regular {
                ZStack(alignment: .topLeading) {
                    StudioPanorama(studio: studio)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your notebook")
                            .font(.system(.largeTitle, design: studio.design, weight: studio.weight))
                        Text("Write a note, sketch an idea or bring in a file.")
                            .font(.subheadline).frame(maxWidth: 260, alignment: .leading)
                    }
                    .foregroundStyle(studio.ink).padding(22)
                    .background(studio == .blue ? Color.clear : studio.canvas.opacity(0.94),
                                in: .rect(cornerRadius: studio.radius))
                }
                .frame(height: 220)
                .clipShape(.rect(cornerRadius: studio.radius))
                .overlay {
                    RoundedRectangle(cornerRadius: studio.radius).strokeBorder(studio.outline)
                }
            } else {
            VStack(spacing: 7) {
                Text("Your notebook").font(.system(.title2, design: studio.design, weight: studio.weight))
                Text("Write a note, sketch an idea or bring in a Markdown file from your Mac.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }.multilineTextAlignment(.center)
            }
            Button("New note", systemImage: "square.and.pencil", action: create)
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
                .tint(studio.action).foregroundStyle(.white)
            Button("Quick task", systemImage: "checklist", action: capture)
            Button("Import from Files", systemImage: "folder", action: importFile)
            if size == .regular {
                Button("Explore the beam lab", systemImage: "ruler", action: lab)
                    .accessibilityIdentifier("welcome.beam")
            }
            Button(action: practise) {
                HStack(spacing: 11) {
                    Image(systemName: "pencil.and.outline")
                        .font(.title3).foregroundStyle(.indigo)
                        .frame(width: 36, height: 36)
                        .background(.indigo.opacity(0.12), in: .rect(cornerRadius: 11))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Try a practice note").font(.subheadline.weight(.semibold))
                        Text("Edit a beam diagram and check your answer.")
                            .font(.caption).multilineTextAlignment(.leading).foregroundStyle(.secondary)
                            .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if preparing { ProgressView() }
                    else { Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.secondary) }
                }
                .padding(12).background(.thinMaterial, in: .rect(cornerRadius: 18))
            }
            .buttonStyle(.plain).disabled(preparing)
            .accessibilityIdentifier("welcome.practice")
            .accessibilityHint("Creates a local copy with an editable drawing and two tasks.")
        }.padding(size == .regular ? 20 : 10).frame(maxWidth: size == .regular ? 575 : 384).frame(maxWidth: .infinity)
    }
}
