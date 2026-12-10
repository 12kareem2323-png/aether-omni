import SwiftUI
import AppKit
import Darwin

@MainActor
private final class LinkedBoardController: ObservableObject {
    let url: URL
    @Published var session: DrawingSession?
    @Published var message: String?
    @Published var unsaved = false
    private var baseline: Data?
    private var watch: DispatchSourceFileSystemObject?
    private var loadTask: Task<Void, Never>?
    private var deferredRefresh = false

    init(url: URL) { self.url = url }

    func start() {
        guard watch == nil else { return }
        let fd = Darwin.open(url.deletingLastPathComponent().path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
        if fd >= 0 {
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                eventMask: [.write, .rename, .delete], queue: .main)
            source.setEventHandler { [weak self] in self?.refresh() }
            source.setCancelHandler { Darwin.close(fd) }
            watch = source
            source.resume()
        }
        refresh()
    }

    func stop() {
        session?.finishActiveInput?()
        loadTask?.cancel(); loadTask = nil
        watch?.cancel(); watch = nil
        if !unsaved { baseline = nil; session = nil }
    }

    func refresh() {
        guard !unsaved else { return }
        if session?.isInputActive == true { deferredRefresh = true; return }
        deferredRefresh = false
        loadTask?.cancel()
        let url = url, compared = baseline
        loadTask = Task {
            do {
                let result = try await Task.detached(priority: .utility) { () -> (Data, Board)? in
                    let data = try LinkedBoardFile.read(url)
                    guard compared != data else { return nil }
                    return (data, try BoardFile.decode(data))
                }.value
                guard !Task.isCancelled, !unsaved else { return }
                guard session?.isInputActive != true else { deferredRefresh = true; return }
                if let (bytes, board) = result {
                    if let current = session, current.board.id != board.id { throw LinkedBoardFailure.changedIdentity }
                    adopt(board, bytes)
                }
                message = nil
            } catch {
                guard !Task.isCancelled else { return }
                message = error.localizedDescription
            }
        }
    }

    func inputEnded() {
        if deferredRefresh { refresh() }
    }

    private func adopt(_ board: Board, _ bytes: Data) {
        baseline = bytes
        if let session {
            // External snapshots must also invalidate undo history based on a stale board.
            if session.board != board { session.adoptLinkedVersion(board) }
        } else {
            let editing = DrawingSession(board: board, storesPreferences: false)
            editing.autoShape = false
            editing.onSave = { [weak self] board in self?.persist(board) }
            session = editing
        }
    }

    func persist(_ board: Board) {
        guard let baseline else { return }
        loadTask?.cancel()
        do {
            let (saved, bytes) = try LinkedBoardFile.save(board, base: baseline, to: url)
            unsaved = false; message = nil
            adopt(saved, bytes)
        } catch {
            unsaved = true
            message = error.localizedDescription
            // A note row can disappear when the user scrolls away. Preserve disputed edits
            // before the view goes away; the original drawing stays in place.
            let path = url.deletingLastPathComponent().appendingPathComponent("Recovered-" + UUID().uuidString + ".engboard")
            do {
                let recovery = try LinkedBoardFile.recovery(board, base: baseline)
                try recovery.write(to: path, options: .withoutOverwriting)
                message = error.localizedDescription + " A copy was saved as " + path.lastPathComponent + "."
            } catch {
                message = (message ?? "") + " Couldn’t save a recovery copy. Use Save Copy."
            }
        }
    }

    func saveCopy() {
        guard let session, let baseline else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Recovered " + url.lastPathComponent
        if panel.runModal() == .OK, let dest = panel.url {
            do {
                try LinkedBoardFile.recovery(session.board, base: baseline).write(to: dest, options: .withoutOverwriting)
                unsaved = false; refresh()
            } catch { message = error.localizedDescription }
        }
    }
}

private struct LinkedBoardView: View {
    @StateObject private var document: LinkedBoardController
    let compact: Bool
    init(url: URL, compact: Bool) {
        _document = StateObject(wrappedValue: LinkedBoardController(url: url))
        self.compact = compact
    }

    var body: some View {
        VStack(spacing: 0) {
            if let session = document.session {
                LinkedCanvas(session: session, compact: compact, disabled: document.message != nil,
                             ended: document.inputEnded)
            } else if document.message == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let message = document.message {
                HStack {
                    Text(message).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                    if document.unsaved {
                        Button("Save Copy", action: document.saveCopy)
                        Button("Retry Save") { if let session = document.session { document.persist(session.board) } }
                    } else { Button("Reload", action: document.refresh) }
                }.padding(8)
            }
        }
        .onAppear(perform: document.start)
        .onDisappear(perform: document.stop)
    }
}

private struct LinkedCanvas: View {
    @ObservedObject var session: DrawingSession
    let compact: Bool
    let disabled: Bool
    let ended: () -> Void
    @State private var fitted = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Label(session.board.title, systemImage: "pencil.and.outline").lineLimit(1)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 4)
                Button("Undo whiteboard edit", systemImage: "arrow.uturn.backward") { session.undo() }.labelStyle(.iconOnly)
                    .disabled(!session.canUndo)
                Button("Redo whiteboard edit", systemImage: "arrow.uturn.forward") { session.redo() }.labelStyle(.iconOnly)
                    .disabled(!session.canRedo)
            }.labelStyle(.titleAndIcon).padding(.horizontal, 10).padding(.top, 6)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Picker("Board tool", selection: $session.tool) {
                        ForEach(DrawTool.allCases) { tool in Label(tool.rawValue, systemImage: tool.symbol).tag(tool) }
                    }.labelsHidden().fixedSize().help("Drawing and selection tools")
                    Menu {
                        ForEach(PenKind.allCases) { pen in
                            Button(pen.name, systemImage: pen.symbol) { session.tool = .ink; session.pen = pen }
                        }
                    } label: { Label(session.pen.name, systemImage: session.pen.symbol) }
                    .help("Choose a brush").accessibilityLabel("Brush: " + session.pen.name)
                    Menu {
                        let names = ["Graphite", "Blue", "Teal", "Red", "Amber", "Violet"]
                        ForEach(InkColor.palette.indices, id: \.self) { i in
                            Button(names[i]) { session.color = InkColor.palette[i] }
                        }
                    } label: { Image(systemName:"circle.fill").foregroundStyle(session.color.swift) }
                    .accessibilityLabel("Ink colour")
                    Menu {
                        ForEach([2, 5, 9, 16], id: \.self) { width in
                            Button("\(width) pt") {
                                var brush = session.brushSettings
                                let ratio = brush.minWidth / max(0.15, brush.maxWidth)
                                brush.maxWidth = Double(width); brush.minWidth = max(0.15, Double(width) * ratio)
                                session.brushSettings = brush
                            }
                        }
                    } label: { Image(systemName: "lineweight") }.accessibilityLabel("Stroke width")
                    Menu {
                        Picker("Paper", selection: Binding(get: { session.board.background }, set: { paper in
                            guard paper != session.board.background else { return }
                            session.checkpoint(); session.board.background = paper; session.changed()
                        })) {
                            ForEach(BackgroundKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        Toggle("Snap to grid", isOn: $session.snap)
                        Toggle("Recognise shapes", isOn: $session.autoShape)
                        Toggle("Fill shapes", isOn: $session.fillShapes)
                        Divider()
                        Button("Duplicate selection") { session.duplicateSelection() }.disabled(session.selectedIDs.isEmpty)
                    } label: { Image(systemName:"slider.horizontal.3") }.accessibilityLabel("Board options")
                }.menuStyle(.borderlessButton).controlSize(.small).fixedSize().padding(.horizontal, 10).padding(.vertical, 6)
            }.scrollIndicators(.hidden)
            Divider()
            GeometryReader { geometry in
                BoardCanvas(session: session)
                    .accessibilityLabel("Velin drawing canvas")
                    .onAppear {
                        guard !fitted, geometry.size.width > 1, geometry.size.height > 1 else { return }
                        session.zoom = max(0.05, min(geometry.size.width / session.board.width, geometry.size.height / session.board.height))
                        session.cameraOffset = .zero
                        fitted = true
                    }
            }
        }
        .disabled(disabled)
        .onChange(of: session.isInputActive) { _, active in if !active { ended() } }
    }
}

@MainActor
public extension VelinLinked {
    static func editor(at url: URL, compact: Bool) -> some View {
        LinkedBoardView(url: url, compact: compact).id(url)
    }


}

@MainActor
public enum LinkedBoardWindows {
    private final class Controller: NSWindowController, NSWindowDelegate {
        func windowWillClose(_ notification: Notification) {
            if let url = window?.representedURL { LinkedBoardWindows.controllers.removeValue(forKey: url) }
        }
    }
    private static var controllers: [URL: Controller] = [:]
    public static func open(_ url: URL) {
        if let current = controllers[url] { current.showWindow(nil); current.window?.makeKeyAndOrderFront(nil); return }
        let host = NSHostingController(rootView: VelinLinked.editor(at: url, compact: false))
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.setContentSize(NSSize(width: 860, height: 510))
        window.minSize = NSSize(width: 510, height: 320)
        window.title = "Velin · " + url.deletingPathExtension().lastPathComponent
        window.representedURL = url
        window.isReleasedWhenClosed = false
        let controller = Controller(window: window)
        window.delegate = controller
        controllers[url] = controller
        window.center()
        controller.showWindow(nil); window.makeKeyAndOrderFront(nil)
    }
}
