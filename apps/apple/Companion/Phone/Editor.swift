import SwiftUI
import UIKit

struct EditorPage: View {
    @AppStorage("aether.mobile.studio") private var studio = StudyStudio.blue
    @AppStorage("aether.mobile.appearance") private var appearance = "Style"
    let url: URL
    let book: Notebook
    let destination: SearchDestination?
    let open: (URL) -> Void
    let remove: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var draft: Draft?
    @State private var unavailable = false
    @State private var tasksVisible = false
    @State private var sharing: PocketNote?
    @State private var recoveredSketch: URL?
    @State private var nextConnection: URL?
    @State private var writingStart: Int?
    @State private var confirmDelete = false
    @State private var textTools = EditTools()

    var body: some View {
        Group {
            if let draft {
                VStack(spacing: 0) {
                    if let error = draft.error {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(error, systemImage: "exclamationmark.triangle")
                                .font(.footnote)
                            HStack {
                                Button("Keep a copy") {
                                    Task {
                                        let copiedRevision = draft.revision
                                        if let url = await book.create(draft.text, copyingSketches: true) {
                                            if draft.discardAfterCopy(of: copiedRevision) { open(url) }
                                            else { book.problem = "A copy was saved. Your newer changes are still here." }
                                        }
                                    }
                                }.disabled(draft.saving)
                                Button("Retry") { Task { await draft.save() } }
                            }.buttonStyle(.bordered)
                        }.padding().frame(maxWidth: .infinity, alignment: .leading)
                            .background(.orange.opacity(0.12))
                    }
                    HStack(spacing: 10) {
                        if book.returnLink?.from == url, let returnURL = book.returnLink?.to,
                           let previous = book.notes.first(where: { $0.id == returnURL }) {
                            Button {
                                book.returnLink = nil
                                open(previous.id)
                            } label: {
                                Label(previous.title, systemImage: "arrow.uturn.backward")
                                    .lineLimit(1).truncationMode(.tail)
                            }
                            .accessibilityIdentifier("editor.return")
                            .accessibilityLabel("Back to " + previous.title)
                        } else if let progress = book.results.tasks[url], !draft.base.isTask || progress.total > 1 {
                            Button {
                                textTools.dismiss()
                                tasksVisible = true
                            } label: {
                                Label("\(progress.completed) of \(progress.total) \(progress.total == 1 ? "task" : "tasks")",
                                      systemImage: progress.finished ? "checkmark.circle.fill" : "checklist")
                                    .fontWeight(.medium).monospacedDigit()
                            }
                            .accessibilityIdentifier("editor.tasks")
                        } else if draft.base.isTask {
                            let checked = draft.text.hasPrefix("- [x] ") || draft.text.hasPrefix("- [X] ")
                            Button {
                                guard let view = textTools.view, let first = NoteSyntax.taskLines(
                                    in: view.textStorage.string, limit: 1
                                ).first, first.row.location == 0 else { return }
                                if view.toggle(first) { Task { await draft.save() } }
                            } label: {
                                Label(checked ? "Completed" : "Complete task",
                                      systemImage: checked ? "checkmark.circle.fill" : "circle")
                            }
                            .accessibilityIdentifier("editor.toggle")
                        } else {
                            Text(draft.base.modified.formatted(date: .abbreviated, time: .shortened))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !textTools.isEditing {
                            Button("Connections", systemImage: "point.3.connected.trianglepath.dotted") {
                                textTools.showLinks()
                            }
                            .labelStyle(.iconOnly).font(.body)
                            .frame(minWidth: 36, minHeight: 32)
                            .accessibilityIdentifier("editor.connections")
                        }
                        if draft.error == nil {
                            StudioSaveLabel(pending: draft.saving || draft.dirty)
                                .id(draft.base.url)
                                .accessibilityIdentifier("editor.status")
                        }
                    }.font(.footnote).padding(.horizontal, 22).padding(.vertical, 10)
                    if let match = textTools.find.selection, !textTools.isEditing {
                        ReadingStrip(search: textTools.find, match: match)
                    }
                    WritingSurface(draft: draft, tools: textTools, start: writingStart, destination: destination)
                        .id(ObjectIdentifier(draft))
                    if !textTools.isEditing, let drawing = draft.latestSketch {
                        SketchStrip(reference: drawing, add: { textTools.newSketch() }, edit: {
                            textTools.editingSketch = drawing
                        }).id(textTools.revision)
                    }
                    if textTools.isEditing, let command = textTools.command {
                        suggestions(command)
                    } else {
                        editingBar
                    }
                }
                .frame(maxWidth: 820)
                .frame(maxWidth: .infinity)
                .background {
                    if appearance == "Style" {
                        (studio == .blue ? studio.canvas : studio.card).ignoresSafeArea()
                    }
                }
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        if textTools.isEditing {
                            Button("Done") {
                                textTools.dismiss()
                                Task { await draft.save() }
                            }.accessibilityIdentifier("editor.done")
                        }
                        Button("Sketch", systemImage: "pencil.tip.crop.circle") {
                            textTools.newSketch()
                        }.accessibilityIdentifier("editor.sketch")
                        if draft.latestSketch != nil {
                            shareButton(draft)
                        } else {
                            ShareLink(item: draft.base.url)
                                .disabled(draft.dirty || draft.saving)
                                .accessibilityIdentifier("editor.share")
                        }
                        Menu {
                            Button("Connections", systemImage: "point.3.connected.trianglepath.dotted") {
                                textTools.showLinks()
                            }.accessibilityIdentifier("editor.menu.connections")
                            Button("Find in note", systemImage: "magnifyingglass") {
                                textTools.find.close()
                                textTools.view?.findInteraction?.presentFindNavigator(showingReplace: false)
                            }.accessibilityIdentifier("editor.find")
                            Button("Tasks in this note", systemImage: "checklist") {
                                textTools.dismiss()
                                tasksVisible = true
                            }
                            Button("Duplicate", systemImage: "plus.square.on.square") {
                                Task { if let url = await book.create(draft.text, copyingSketches: true) { open(url) } }
                            }
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                confirmDelete = true
                            }.accessibilityIdentifier("editor.delete")
                        } label: { Label("Note options", systemImage: "ellipsis.circle") }
                        .accessibilityIdentifier("editor.menu")
                    }
                }
                .sheet(item: $sharing) { note in ShareDrawingNote(note: note) }
                .sheet(isPresented: $textTools.linksVisible, onDismiss: {
                    if let nextConnection {
                        self.nextConnection = nil
                        textTools.finishLinks(resume: false)
                        guard book.notes.contains(where: { $0.id == nextConnection }) else { return }
                        book.returnLink = (from: nextConnection, to: url)
                        open(nextConnection)
                    } else {
                        textTools.finishLinks(resume: true)
                    }
                }) {
                    NoteConnectionsSheet(source: url, draft: draft.text, book: book,
                                         choosing: textTools.linkingFromCommand,
                                         visit: { nextConnection = $0 },
                                         insert: { textTools.pendingLink = $0 })
                }
                .sheet(item: $textTools.editingSketch, onDismiss: {
                    if let recoveredSketch {
                        self.recoveredSketch = nil
                        open(recoveredSketch)
                    }
                }) { reference in
                    SketchEditor(existing: reference, keepBoth: { copy in
                        recoveredSketch = try await book.keepDrawing(copy)
                    }) { _ in
                        textTools.view?.reloadImages(replacing: reference)
                        textTools.revision += 1
                    }
                }
                .sheet(isPresented: $tasksVisible, onDismiss: { textTools.finishTaskPanel() }) {
                    TaskPanel(tools: textTools, draft: draft)
                }
                .sheet(isPresented: $textTools.showSketch, onDismiss: { textTools.finishSketch() }) {
                    SketchEditor { reference in
                        textTools.insertImage(reference)
                        await draft.save()
                    }
                }
                .confirmationDialog("Move this note to Deleted?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Move to Deleted", role: .destructive, action: remove)
                    Button("Cancel", role: .cancel) {}
                }
            } else if unavailable {
                ContentUnavailableView("File unavailable", systemImage: "doc.badge.ellipsis",
                                       description: Text("Check its location in Files, then refresh the list."))
            } else {
                ProgressView("Opening note")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onChange(of: phase) { _, next in
            if next == .active { Task { await load() } }
        }
        .onDisappear {
            if let draft { Task { await draft.save() } }
        }
    }

    private func shareButton(_ draft: Draft) -> some View {
        Button("Share note", systemImage: "square.and.arrow.up") {
            textTools.dismiss()
            sharing = draft.base
        }
        .disabled(draft.dirty || draft.saving)
        .accessibilityIdentifier("editor.share")
    }

    private func load() async {
        let next = await book.draft(url, refresh: true)
        guard !Task.isCancelled else { return }
        if let next {
            if draft == nil {
                if let request = book.writingStart, request.url == url {
                    writingStart = request.position
                    book.writingStart = nil
                }
            }
            draft = next
        }
        unavailable = next == nil
    }

    private func suggestions(_ command: CommandLine) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(command.matches) { entry in
                    Button {
                        textTools.perform(entry, from: command)
                    } label: {
                        Label(entry.label, systemImage: entry.symbol)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .accessibilityIdentifier("editor.command.\(entry.rawValue)")
                }
            }.padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden).padding(.bottom, 14)
        .accessibilityLabel("Writing commands")
    }

    private var editingBar: some View {
        HStack(spacing: 0) {
            Button("Heading", systemImage: "textformat.size.larger") { textTools.prefix("## ") }
            Button("Checklist", systemImage: "checklist") { textTools.prefix("- [ ] ") }
                .accessibilityIdentifier("editor.check")
            Button("List", systemImage: "list.bullet") { textTools.prefix("- ") }
            Button("Bold", systemImage: "bold") { textTools.bold() }
            Button("Quote", systemImage: "text.quote") { textTools.prefix("> ") }
            Menu {
                Button("Link a note", systemImage: "link") { textTools.showLinks() }
                Button("Subheading") { textTools.prefix("### ") }
                Button("Numbered list") { textTools.prefix("1. ") }
                Button("Sketch", systemImage: "pencil.tip.crop.circle") {
                    textTools.newSketch()
                }
                Button("Divider") { textTools.insert("\n\n---\n\n") }
                Button("Today") { textTools.insert(WritingCommand.date.replacement ?? "") }
                Button("Undo") { textTools.view?.undoManager?.undo() }
                Button("Redo") { textTools.view?.undoManager?.redo() }
            } label: { Label("More formatting", systemImage: "plus.circle") }
        }
        .buttonStyle(EditorToolStyle())
        .labelStyle(.iconOnly)
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .frame(maxWidth: 400)
        .modifier(NotebookPalette())
        .padding(.bottom, 14).padding(.horizontal, 12)
    }
}

private struct EditorToolStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(StudioTouch(pressed: configuration.isPressed))
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 46)
            .contentShape(Rectangle())
            .accessibilityShowsLargeContentViewer()
    }
}

@Observable @MainActor
final class EditTools {
    @ObservationIgnored weak var view: SketchTextView?
    let find = ReadingFocus()
    var linksVisible = false
    var pendingLink: String?
    private var linkCommand: CommandLine?
    private var linkCaret: NSRange?
    private var linkSource: String?
    var linkingFromCommand: Bool { linkCommand != nil }
    var editingSketch: SketchRef?
    var command: CommandLine?
    var showSketch = false
    var jumpAfterDismiss: TaskLine?
    private var replacingCommand: CommandLine?
    private var returnToWriting = false
    var revision = 0
    var isEditing = false
    @ObservationIgnored var slashEnabled = true

    func dismiss() { view?.resignFirstResponder() }

    func showLinks(command: CommandLine? = nil) {
        guard let view, view.markedTextRange == nil else { return }
        linkCommand = command
        linkSource = view.textStorage.string
        linkCaret = view.isFirstResponder ? view.selectedRange : nil
        pendingLink = nil
        dismiss()
        linksVisible = true
    }

    func finishLinks(resume: Bool) {
        defer { linkCommand = nil; linkCaret = nil; linkSource = nil; pendingLink = nil }
        guard resume, let view, let source = linkSource,
              source.utf8.elementsEqual(view.textStorage.string.utf8) else { return }
        if let pendingLink {
            let change: TextChange
            if let linkCommand {
                guard linkCommand.stillPresent(in: source) else { return }
                change = TextChange(range: linkCommand.range, content: pendingLink + "\n")
            } else if let linkCaret {
                let location = NSMaxRange(linkCaret)
                guard location <= view.textStorage.length else { return }
                let spacer = location > 0 && !(CharacterSet.whitespacesAndNewlines as NSCharacterSet).characterIsMember(
                    view.textStorage.mutableString.character(at: location - 1))
                change = TextChange(range: NSRange(location: location, length: 0),
                                    content: (spacer ? " " : "") + pendingLink)
            } else {
                change = TextChange(range: NSRange(location: view.textStorage.length, length: 0),
                                    content: (source.isEmpty || source.hasSuffix("\n\n") ? "" : "\n\n") + pendingLink)
            }
            view.change(change, name: "Link a note")
        }
        if linkCaret != nil || linkCommand != nil {
            view.becomeFirstResponder()
            view.scrollRangeToVisible(view.selectedRange)
        }
    }

    func insert(_ text: String) {
        guard let view else { return }
        view.becomeFirstResponder()
        view.insertText(text)
    }

    func insertImage(_ reference: SketchRef) {
        view?.addDrawing(reference, replacing: replacingCommand)
        revision += 1
    }

    func newSketch(replacing command: CommandLine? = nil) {
        replacingCommand = command
        returnToWriting = view?.isFirstResponder == true || command != nil
        dismiss()
        showSketch = true
    }

    func finishSketch() {
        replacingCommand = nil
        if returnToWriting, let view, view.window != nil {
            view.becomeFirstResponder()
            view.scrollRangeToVisible(view.selectedRange)
        }
        returnToWriting = false
    }

    func finishTaskPanel() {
        defer { jumpAfterDismiss = nil }
        guard let item = jumpAfterDismiss, let view,
              NoteSyntax.task(in: view.textStorage.string, row: item.row) == item else { return }
        view.becomeFirstResponder()
        view.selectedRange = NSRange(location: NSMaxRange(item.row), length: 0)
        view.scrollRangeToVisible(item.row)
    }

    func updateCommand(in view: UITextView) {
        let current = slashEnabled && view.markedTextRange == nil && view.isFirstResponder ?
            CommandLine(in: view.textStorage.string, at: view.selectedRange) : nil
        if current != command { command = current }
    }

    func perform(_ entry: WritingCommand, from line: CommandLine) {
        guard let view, view.markedTextRange == nil, line.matches.contains(entry),
              line.stillPresent(in: view.textStorage.string) else { return }
        command = nil
        if entry == .link {
            showLinks(command: line)
        } else if let text = entry.replacement {
            view.change(TextChange(range: line.range, content: text), name: entry.label)
        } else {
            newSketch(replacing: line)
        }
    }

    func prefix(_ marker: String) {
        guard let view else { return }
        view.becomeFirstResponder()
        let cursor = view.selectedRange
        let value = view.text as NSString
        let paragraph = value.paragraphRange(for: NSRange(location: cursor.location, length: 0))
        let line = value.substring(with: paragraph)
        guard !line.contains("\u{fffc}") else { return }
        let prefix = ["- [ ] ", "- [x] ", "- [X] ", "### ", "## ", "# ", "- ", "1. ", "> "]
            .first { line.hasPrefix($0) } ?? ""
        let replacement = prefix == marker ? "" : marker
        view.selectedRange = NSRange(location: paragraph.location, length: prefix.utf16.count)
        view.insertText(replacement)
        let newStart = paragraph.location + replacement.utf16.count
        let desired = cursor.location - prefix.utf16.count + replacement.utf16.count
        view.selectedRange = NSRange(location: min(view.textStorage.length, max(newStart, desired)), length: 0)
    }

    func bold() {
        guard let view else { return }
        view.becomeFirstResponder()
        let range = view.selectedRange
        guard SketchProjection.entries(in: view.textStorage.attributedSubstring(from: range)).isEmpty else { return }
        let str = (view.text as NSString).substring(with: range)
        view.insertText("**" + str + "**")
        view.selectedRange = NSRange(location: range.location + 2, length: range.length)
    }
}

/// UIKit retains native selection, dictation, spelling, keyboard Undo and IME.
/// Repaint only the first paragraph or the paragraph under the caret as needed.
private struct WritingSurface: UIViewRepresentable {
    @AppStorage("aether.mobile.studio") private var studio = StudyStudio.blue
    let draft: Draft
    let tools: EditTools
    let start: Int?
    let destination: SearchDestination?
    @Environment(\.dynamicTypeSize) private var scale

    private var preferences = WritingPreferences()

    func makeCoordinator() -> Coordinator { Coordinator(draft, tools) }

    private func configure(_ view: SketchTextView, coordinator: Coordinator) {
        let correction: UITextAutocorrectionType = preferences.correct ? .yes : .no
        let spelling: UITextSpellCheckingType = preferences.spelling ? .yes : .no
        let prediction: UITextInlinePredictionType = preferences.predict ? .yes : .no
        if view.autocorrectionType != correction || view.spellCheckingType != spelling ||
           view.inlinePredictionType != prediction {
            view.autocorrectionType = correction
            view.spellCheckingType = spelling
            view.inlinePredictionType = prediction
            if view.isFirstResponder { view.reloadInputViews() }
        }
        tools.slashEnabled = preferences.slash
        coordinator.continueLists = preferences.lists
    }

    func makeUIView(context: Context) -> SketchTextView {
        // UIKit’s factory skips Swift subclass storage on some SDKs. The
        // designated initializer uses TextKit 2 on all supported releases.
        let view = SketchTextView(frame: .zero, textContainer: nil)
        view.backgroundColor = .clear
        view.keyboardDismissMode = .interactive
        view.alwaysBounceVertical = true
        view.textContainerInset = UIEdgeInsets(top: 6, left: 17, bottom: 55, right: 17)
        view.accessibilityIdentifier = "editor.text"
        view.accessibilityLabel = "Note text"
        view.adjustsFontForContentSizeCategory = true
        configure(view, coordinator: context.coordinator)
        view.isFindInteractionEnabled = true
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.attributedText = SketchProjection.decode(draft.text)
        view.reloadImages()
        view.onMutation = { [weak coordinator = context.coordinator] surface in
            coordinator?.commit(surface, all: true)
        }
        view.delegate = context.coordinator
        tools.view = view
        context.coordinator.scale = scale
        context.coordinator.studio = studio
        context.coordinator.restyle(view, all: true)
        let projected = view.textStorage.string
        if let destination {
            context.coordinator.reveal(destination, in: view)
        } else if projected.isEmpty || start != nil {
            let target = NSRange(location: min(start ?? 0, view.textStorage.length), length: 0)
            view.selectedRange = target
            Task { @MainActor [weak view] in
                try? await Task.sleep(for: .milliseconds(185))
                guard let view, view.window != nil, !view.isFirstResponder, view.selectedRange == target,
                      view.textStorage.string == projected else { return }
                view.becomeFirstResponder()
                view.scrollRangeToVisible(target)
            }
        }
        return view
    }

    func updateUIView(_ view: SketchTextView, context: Context) {
        let coordinator = context.coordinator
        guard view.markedTextRange == nil else { return }
        configure(view, coordinator: coordinator)
        let appearanceChanged = coordinator.scale != scale || coordinator.studio != studio
        coordinator.scale = scale
        coordinator.studio = studio
        if coordinator.renderedRevision != draft.revision {
            let old = view.selectedRange
            coordinator.renderedRevision = draft.revision
            tools.find.close()
            view.undoManager?.removeAllActions(withTarget: view)
            view.attributedText = SketchProjection.decode(draft.text)
            view.reloadImages()
            view.selectedRange = NSRange(location: min(old.location, view.textStorage.length), length: 0)
            coordinator.restyle(view, all: true)
        } else if appearanceChanged {
            coordinator.restyle(view, all: true)
        }
        if let destination { coordinator.reveal(destination, in: view) }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        let draft: Draft
        let tools: EditTools
        var renderedRevision: UInt64
        var scale: DynamicTypeSize?
        var studio = StudyStudio.blue
        private var changedRange = NSRange()
        init(_ draft: Draft, _ tools: EditTools) { self.draft = draft; self.tools = tools; self.renderedRevision = draft.revision }

        var continueLists = true
        private var lastDestination: UUID?

        func reveal(_ destination: SearchDestination, in view: SketchTextView) {
            guard lastDestination != destination.id else { return }
            lastDestination = destination.id
            if view.isFirstResponder { view.resignFirstResponder() }
            tools.find.start(destination.query, in: view)
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            tools.find.stopPositioning()
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            tools.isEditing = true
            tools.find.close()
            tools.updateCommand(in: textView)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            if textView.isFirstResponder { tools.updateCommand(in: textView) }
        }
        func textViewDidEndEditing(_ textView: UITextView) {
            tools.isEditing = false
            tools.command = nil
            if let view = textView as? SketchTextView, renderedRevision == draft.revision,
               !draft.text.utf8.elementsEqual(view.markdown.utf8) {
                commit(view, all: false)
            }
            Task { await draft.save() }
        }

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if text == "\n", range.length == 0, textView.markedTextRange == nil,
               let surface = textView as? SketchTextView {
                let source = surface.textStorage.string
                if tools.slashEnabled, let line = CommandLine(in: source, at: range), let exact = line.exact {
                    tools.perform(exact, from: line)
                    return false
                }
                if continueLists, let change = WritingRules.nextListItem(in: source, at: range) {
                    surface.change(change, name: "Continue list")
                    return false
                }
            }
            changedRange = NSRange(location: range.location, length: text.utf16.count)
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            guard textView.markedTextRange == nil else { return }
            guard let surface = textView as? SketchTextView else { return }
            commit(surface, all: false)
        }

        func commit(_ view: SketchTextView, all: Bool) {
            tools.find.close()
            draft.edit(view.markdown)
            renderedRevision = draft.revision
            restyle(view, all: all)
            tools.updateCommand(in: view)
        }

        func textView(_ textView: UITextView, primaryActionFor textItem: UITextItem,
                      defaultAction: UIAction) -> UIAction? {
            let at = textItem.range.location
            guard at < textView.textStorage.length,
                  let token = textView.textStorage.attribute(SketchProjection.token, at: at, effectiveRange: nil) as? String,
                  let draw = SketchRef.last(in: token) else { return defaultAction }
            return UIAction(title: "Edit sketch") { [weak tools] _ in
                tools?.dismiss()
                tools?.editingSketch = draw
            }
        }

        func restyle(_ view: UITextView, all: Bool) {
            NoteAppearance.paint(view, changed: changedRange, entire: all, studio: studio)
        }
    }
}

/// One native background per compact tool strip. Keep paper and content
/// opaque so the ink always has the same contrast as the exported image.
struct NotebookPalette: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    @ViewBuilder func body(content: Content) -> some View {
        if opaque || contrast == .increased {
            content.background(Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
                .overlay(Capsule().stroke(.secondary, lineWidth: 1))
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.regularMaterial, in: Capsule())
                .overlay(Capsule().stroke(.quaternary, lineWidth: 0.7))
        }
    }
}

/// Search stays separate from editing. Offsets belong to the displayed text
/// (an inline drawing takes one position) and can never be written to disk.
@MainActor @Observable final class ReadingFocus {
    private(set) var selection: ReadingMatch?
    @ObservationIgnored private weak var view: SketchTextView?
    @ObservationIgnored private var locate: Task<Void, Never>?
    @ObservationIgnored private var position: Task<Void, Never>?

    func close() {
        guard view != nil || locate != nil || selection != nil else { return }
        locate?.cancel()
        locate = nil
        stopPositioning()
        clearMark()
        selection = nil
        view = nil
    }

    private func clearMark() {
        guard let view, let selection, NSMaxRange(selection.range) <= view.textStorage.length else { return }
        view.textStorage.removeAttribute(.backgroundColor, range: selection.range)
        view.typingAttributes.removeValue(forKey: .backgroundColor)
    }

    func start(_ query: String, in textView: SketchTextView) {
        close()
        view = textView
        let text = textView.textStorage.string
        find { ReadingMatch.first(query, in: text) }
    }

    func step(backwards: Bool) {
        guard let selection, let view else { return }
        let text = view.textStorage.string
        find { selection.moving(backwards: backwards, in: text) }
    }

    private func find(_ scan: @escaping @Sendable () -> ReadingMatch?) {
        locate?.cancel()
        stopPositioning()
        locate = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated, operation: scan)
            let found = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
            guard !Task.isCancelled, let self, let view, !view.isFirstResponder else { return }
            self.locate = nil
            guard let found, NSMaxRange(found.range) <= view.textStorage.length else { self.close(); return }
            self.clearMark()
            self.selection = found
            view.selectedRange = NSRange(location: found.range.location, length: 0)
            view.textStorage.addAttribute(.backgroundColor, value: UIColor.systemYellow.withAlphaComponent(0.48),
                                          range: found.range)
            self.recenter()
        }
    }

    func stopPositioning() {
        position?.cancel()
        position = nil
    }

    func recenter() {
        stopPositioning()
        guard let match = selection else { return }
        position = Task { [weak self] in
            // TextKit estimates the scroll height before the first layout and
            // again when the search keyboard retreats. Respect a user's scroll.
            for delay in [0, 70, 300, 380] {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
                guard let self, let view, self.selection == match,
                      view.selectedRange == NSRange(location: match.range.location, length: 0),
                      !view.isFirstResponder, !view.isTracking, !view.isDragging, !view.isDecelerating else { return }
                guard view.window != nil, view.bounds.height > 0 else { continue }
                view.layoutIfNeeded()
                guard let position = view.position(from: view.beginningOfDocument, offset: match.range.location)
                else { return }
                let rect = view.caretRect(for: position)
                let insets = view.adjustedContentInset
                let available = view.bounds.height - insets.top - insets.bottom
                guard !rect.isNull, !rect.isInfinite, rect.height > 0, available > 0 else {
                    view.scrollRangeToVisible(match.range)
                    continue
                }
                let top = -insets.top
                let bottom = max(top, view.contentSize.height - view.bounds.height + insets.bottom)
                let target = min(bottom, max(top, rect.midY - available * 0.36 - insets.top))
                if abs(view.contentOffset.y - target) > 1 {
                    view.setContentOffset(CGPoint(x: view.contentOffset.x, y: target), animated: false)
                }
            }
        }
    }
}

private struct ReadingStrip: View {
    let search: ReadingFocus
    let match: ReadingMatch

    var body: some View {
        HStack(spacing: 4) {
            Button(action: search.recenter) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.footnote.weight(.medium))
                    Text(verbatim: match.query).lineLimit(1).truncationMode(.middle)
                    if let count = match.counter {
                        Text(verbatim: count).monospacedDigit().font(.footnote)
                            .foregroundStyle(.secondary).fixedSize()
                    }
                }.frame(minHeight: 44)
            }.accessibilityLabel("Show match for \(match.query)")
                .accessibilityValue(match.counter ?? "Many matches").accessibilityIdentifier("matches.current")
            Spacer(minLength: 0)
            if match.multiple {
                Button { search.step(backwards: true) } label: {
                    Image(systemName: "chevron.up").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Previous match").accessibilityIdentifier("matches.previous")
                Button { search.step(backwards: false) } label: {
                    Image(systemName: "chevron.down").frame(width: 44, height: 44).contentShape(Rectangle())
                }.accessibilityLabel("Next match").accessibilityIdentifier("matches.next")
            }
            Button(action: search.close) {
                Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Close search highlights").accessibilityIdentifier("matches.close")
        }
        .buttonStyle(.plain).font(.subheadline).padding(.leading, 14).padding(.trailing, 4)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 14).padding(.bottom, 4)
    }
}
