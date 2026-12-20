import AppKit
import SwiftUI
import VelinLinked

enum VelinBoardLink {
    private static let prefix = "[Whiteboard](<"

    /// Cheap syntax check for the library. Only opening a drawing resolves
    /// its path and verifies containment in the vault.
    static func drawingPath(_ line: String) -> String? {
        guard line.utf8.contains(91) else { return nil }
        let token = line.trimmingCharacters(in: .whitespaces)
        guard token.hasPrefix(prefix), token.hasSuffix(">)") else { return nil }
        let encoded = String(token.dropFirst(prefix.count).dropLast(2))
        guard let path = encoded.removingPercentEncoding, !path.isEmpty,
              !path.contains("\\"), !path.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
              !path.hasPrefix("/"),
              ["kadboard", "engboard"].contains((path as NSString).pathExtension.lowercased())
        else { return nil }
        return path
    }

    static func resolve(_ line: String, in vault: URL, beside note: URL) -> URL? {
        guard let path = drawingPath(line),
              let file = NoteFiles.localAttachment(path, beside: note, in: vault),
              ["kadboard", "engboard"].contains(file.pathExtension.lowercased()) else { return nil }
        return file
    }

    static func create(in vault: URL, beside note: URL, title: String? = nil, theme: NoteTheme? = nil,
                       dark: Bool = false) throws -> String {
        let file = try newFile(in: vault, beside: note)
        let paper: VelinLinked.Paper
        if theme == .blueprint { paper = .blueprint }
        else if dark { paper = .dark }
        else {
            switch theme?.design.ruling {
            case .plain: paper = .blank
            case .ruled, .margin, .staff: paper = .lines
            case .dots, .crosses, .stars: paper = .dots
            case .isometric: paper = .isometric
            case .grid, nil: paper = .grid
            }
        }
        let name = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let label = name.isEmpty ? note.deletingPathExtension().lastPathComponent : String(name.prefix(100))
        try VelinLinked.create(at: file, title: label + " · Whiteboard", paper: paper)
        return token(file, beside: note)
    }

    /// Build the sketch first so the new note can never refer to a missing board.
    /// Its sibling name is only an anchor for relative paths, never an overwrite target.
    static func practiceNote(in vault: URL, folder: URL, dark: Bool, beam: BeamBalance? = nil) throws -> URL {
        try NoteFiles.validate(folder, in: vault)
        let title = beam?.title ?? "Balanced forces — Practice"
        let anchor = folder.appendingPathComponent(title + ".md")
        let file = try newFile(in: vault, beside: anchor)
        if let beam {
            try VelinLinked.createBeam(at: file, title: title, step: beam.step, dark: dark)
        } else {
            try VelinLinked.create(at: file, title: title, paper: dark ? .dark : .blank, showingForces: true)
        }
        let stamp = CatalogFileStamp(file)
        let source = beam?.markdown(drawing: token(file, beside: anchor)) ?? """
        # \(title)

        A trolley is already moving. The forces on it balance, so its acceleration is zero.

        Mark the equal and opposite forces on the same trolley.

        \(token(file, beside: anchor))

        ## What happens next?

        Explain how the trolley moves and why.

        - [ ] Compare your explanation with Newton’s first law.

        """
        do {
            return try NoteFiles.create(vault, in: folder, name: title, text: source)
        } catch {
            if let stamp, (try? NoteFiles.validate(file, in: vault)) != nil, CatalogFileStamp(file) == stamp {
                try? FileManager.default.removeItem(at: file)
            }
            throw error
        }
    }

    static func importBoard(from source: URL, in vault: URL, beside note: URL) throws -> String {
        let resolved = source.standardizedFileURL
        if resolved.pathExtension.lowercased() == "excalidraw" {
            let scene = try VelinLinked.readExcalidraw(at: resolved)
            let target = try newFile(in: vault, beside: note)
            let archive = target.deletingPathExtension().appendingPathExtension("excalidraw")
            try scene.original.write(to: archive, options: .withoutOverwriting)
            do { try scene.board.write(to: target, options: .withoutOverwriting) }
            catch { try? FileManager.default.removeItem(at: archive); throw error }
            let original = "[Original Excalidraw drawing](<" + relativePath(archive, beside: note) + ">)"
            return token(target, beside: note) + "\n\n" + scene.report + " " + original
        }
        let data = try VelinLinked.validatedBytes(at: resolved)
        let root = vault.standardizedFileURL.resolvingSymlinksInPath().path
        if resolved.path.hasPrefix(root + "/") { return token(resolved, beside: note) }
        let target = try newFile(in: vault, beside: note)
        try data.write(to: target, options: .withoutOverwriting)
        return token(target, beside: note)
    }

    static func saveCopy(_ data: Data, in vault: URL, beside note: URL) throws -> MobileInkReader.Copy {
        let url = try newFile(in: vault, beside: note)
        try data.write(to: url, options: .withoutOverwriting)
        guard let stamp = CatalogFileStamp(url) else { throw NoteFileError.changed }
        return .init(file: url, stamp: stamp, token: token(url, beside: note))
    }

    private static func newFile(in vault: URL, beside note: URL) throws -> URL {
        let root = vault.resolvingSymlinksInPath().standardizedFileURL
        let parent = note.deletingLastPathComponent().standardizedFileURL
        guard parent.path == parent.resolvingSymlinksInPath().path,
              parent.path == root.path || parent.path.hasPrefix(root.path + "/") else { throw NoteFileError.outsideVault }
        let assets = parent.appendingPathComponent("_assets", isDirectory: true)
        let boards = assets.appendingPathComponent("Whiteboards", isDirectory: true)
        for directory in [assets, boards] {
            guard directory.path == directory.resolvingSymlinksInPath().path,
                  (try? directory.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
                throw NoteFileError.outsideVault
            }
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                let existing = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard existing.isDirectory == true, existing.isSymbolicLink != true,
                      directory.path == directory.resolvingSymlinksInPath().path else { throw NoteFileError.outsideVault }
            }
        }
        return boards.appendingPathComponent(UUID().uuidString + ".engboard")
    }

    private static func token(_ file: URL, beside note: URL) -> String {
        prefix + relativePath(file, beside: note) + ">)"
    }

    private static func relativePath(_ file: URL, beside note: URL) -> String {
        let from = note.deletingLastPathComponent().standardizedFileURL.pathComponents
        let to = file.standardizedFileURL.pathComponents
        let common = zip(from, to).prefix { $0 == $1 }.count
        let pieces = Array(repeating: "..", count: from.count - common) + to.dropFirst(common)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return pieces.map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0 }.joined(separator: "/")
    }
}

struct VelinBoardEmbed: View {
    let url: URL
    @State private var openError: String?
    @State private var expanded = false
    @Environment(\.noteTheme) private var theme
    @Environment(\.notebookReduceMotion) private var reduced

    var body: some View {
        let look = StudioLook(preset: theme)
        VStack(alignment: .trailing, spacing: 0) {
            VelinLinked.editor(at: url, compact: true)
                .frame(height: expanded ? 554 : 338).clipped()
            Divider()
            if let openError { Text(openError).font(.caption).foregroundStyle(.red).padding(.horizontal) }
            HStack {
                Button(expanded ? "Compact board" : "Expand board",
                       systemImage: expanded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                    withAnimation(reduced ? nil : .smooth(duration: 0.31)) { expanded.toggle() }
                }.buttonStyle(.borderless).font(.caption).fixedSize()
                Spacer(minLength: 4)
                ViewThatFits(in: .horizontal) {
                    Text("⌥ Scroll to pan  ·  Pinch to zoom").font(.caption).fixedSize().foregroundStyle(.secondary)
                    Color.clear.frame(width: 0, height: 0)
                }
                Spacer(minLength: 4)
                Button("Open in Velin", systemImage: "arrow.up.right.square") {
                    let companion = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Velin Linked Boards.app")
                    let configuration = NSWorkspace.OpenConfiguration()
                    NSWorkspace.shared.open([url], withApplicationAt: companion, configuration: configuration) { _, error in
                        Task { @MainActor in openError = error?.localizedDescription }
                    }
                }.buttonStyle(.borderless).font(.caption).fixedSize()
            }.padding(.vertical, 6).padding(.horizontal, 10)
        }
        .background(look.paper, in: look.tile(19))
        .clipShape(look.tile(19))
        .overlay { look.tile(19).strokeBorder(look.accent.opacity(0.24)).allowsHitTesting(false) }
        .shadow(color: theme?.studio == nil ? look.accent.opacity(0.07) : .clear, radius: 8, y: 3)
    }
}
