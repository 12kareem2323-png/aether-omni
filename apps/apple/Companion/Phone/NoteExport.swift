import Foundation
import SwiftUI

/// A one-note handoff. Only canonical, standalone Aether sketches in prose
/// can contribute files. Do not enumerate the notebook, follow a Markdown
/// path, or include delivery state, drafts, other pages or unrelated drawings.
struct NoteExport: Sendable {
    fileprivate let folder: URL
    let markdown: URL
    let archive: URL
    let count: Int
    let editable: Int

    static func stem(_ title: String) -> String {
        let forbidden = CharacterSet.controlCharacters
            .union(.illegalCharacters)
            .union(CharacterSet(charactersIn: "/\\:*?\"<>|\u{202E}\u{202D}"))
        let compact = title.components(separatedBy: forbidden)
            .joined(separator: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var name = ""
        for character in compact.prefix(68) {
            if name.utf8.count + character.utf8.count > 144 { break }
            name.append(character)
        }
        let result = name.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        // Prefix also protects reserved device names such as CON on Windows.
        return result.isEmpty ? "Aether note" : "Aether - " + result
    }

    func discard() {
        // Delete only the unique workspace created for this particular export.
        try? FileManager.default.removeItem(at: folder)
    }
}

enum NoteExportError: LocalizedError {
    case size, missing, archive
    var errorDescription: String? {
        switch self {
        case .size: "This note is too large to package. Split it into shorter notes and try again."
        case .missing: "One of the drawings is missing or unreadable. Check the _assets folder in Files."
        case .archive: "Aether couldn’t prepare the ZIP. Check available storage and try again."
        }
    }
}

extension PocketStore {
    /// Stream one asset at a time into a fresh, private staging folder. The
    /// note and ink are captured together on the actor. Compression runs later.
    func stageNote(_ snapshot: PocketNote) throws -> NoteExport {
        let live = try open(snapshot.url)
        guard !snapshot.needsFullRead, live.text.utf8.elementsEqual(snapshot.text.utf8) else {
            throw PocketError.changed
        }
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appending(path: "aether-share-" + UUID().uuidString, directoryHint: .isDirectory)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            let contents = folder.appending(path: "Note", directoryHint: .isDirectory)
            try manager.createDirectory(at: contents, withIntermediateDirectories: false)
            let name = NoteExport.stem(live.title)
            // Foundation's upload snapshot may omit the UTF-8 flag in its
            // ZIP headers. Keep the title on the archive and inside the note.
            // Legacy ZIP readers must still agree on the internal path.
            let internalName = name.utf8.allSatisfy { $0 < 128 } ? name : "Note"
            let file = contents.appending(path: internalName + ".md")
            let archive = folder.appending(path: name + ".zip")
            let assets = contents.appending(path: "_assets", directoryHint: .isDirectory)
            let text = Data(live.text.utf8)
            try text.write(to: file, options: .withoutOverwriting)
            var remaining = NotePackageLimits.bytes - text.count
            var included = Set<SketchRef>()
            var editable = 0
            for (_, reference) in SketchTokens.references(in: live.text) {
                try Task.checkCancellation()
                guard included.insert(reference).inserted else { continue }
                guard included.count <= NotePackageLimits.drawings else { throw NoteExportError.size }
                if included.count == 1 {
                    try manager.createDirectory(at: assets, withIntermediateDirectories: false)
                }
                for ink in [false, true] {
                    let data: Data
                    do { data = try sketchData(reference, ink: ink) }
                    catch let error as CocoaError where ink && [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code) {
                        // Older notes may only have a PNG. Never substitute ink
                        // from another drawing when a sidecar is absent.
                        continue
                    } catch { throw NoteExportError.missing }
                    guard data.count <= remaining else { throw NoteExportError.size }
                    remaining -= data.count
                    let filename = "sketch-" + reference.id.uuidString + (ink ? ".drawing" : ".png")
                    try data.write(to: assets.appending(path: filename), options: .withoutOverwriting)
                    if ink { editable += 1 }
                }
            }
            return NoteExport(folder: folder, markdown: file, archive: archive,
                              count: included.count, editable: editable)
        } catch {
            try? manager.removeItem(at: folder)
            throw error
        }
    }
}

actor NotePackager {
    static let shared = NotePackager()

    func make(_ note: PocketNote, store: PocketStore = .live) async throws -> NoteExport {
        let staged = try await store.stageNote(note)
        do {
            try Task.checkCancellation()
            var failure: NSError?
            var copied = false
            let directory = staged.markdown.deletingLastPathComponent()
            let coordinator = NSFileCoordinator(filePresenter: nil)
            coordinator.coordinate(readingItemAt: directory, options: .forUploading, error: &failure) { zipped in
                // The system snapshot expires as soon as this closure returns.
                do {
                    try FileManager.default.copyItem(at: zipped, to: staged.archive)
                    copied = true
                } catch { copied = false }
            }
            guard failure == nil, copied else { throw NoteExportError.archive }
            let info = try staged.archive.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard info.isRegularFile == true, let size = info.fileSize, size > 0 else { throw NoteExportError.archive }
            guard size <= 256 * 1024 * 1024 else { throw NoteExportError.size }
            try Task.checkCancellation()
            return staged
        } catch {
            staged.discard()
            throw error
        }
    }
}

struct ShareDrawingNote: View {
    let note: PocketNote
    @Environment(\.dismiss) private var dismiss
    @State private var ready: NoteExport?
    @State private var failure: String?
    @State private var attempt = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Image(systemName: "doc.zipper")
                        .font(.largeTitle.weight(.medium)).foregroundStyle(.indigo)
                        .frame(width: 66, height: 66)
                        .background(.indigo.opacity(0.12), in: .rect(cornerRadius: 19))
                        .accessibilityHidden(true)
                    Text(note.title).font(.title3.bold()).multilineTextAlignment(.center).lineLimit(3)
                    if let ready {
                        let sketches = ready.count == 1 ? "1 drawing" : "\(ready.count) drawings"
                        Text("Markdown · \(sketches) · \(ready.editable) editable")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .accessibilityIdentifier("export.summary")
                        ShareLink(item: ready.archive) {
                            Label("Share with drawings", systemImage: "square.and.arrow.up")
                                .fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                        .accessibilityIdentifier("export.package")
                        Text("Unzip on your Mac to read the note. Keep the _assets folder beside it. Editable drawings include the original PencilKit strokes.")
                            .foregroundStyle(.secondary).font(.footnote).multilineTextAlignment(.center)
                    } else if let failure {
                        Text(failure).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Try again") { attempt += 1 }
                    } else {
                        ProgressView("Preparing drawings")
                    }
                    ShareLink(item: ready?.markdown ?? note.url) {
                        Label("Share Markdown only", systemImage: "doc.plaintext")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("export.text")
                }
                .frame(maxWidth: 420).padding(.horizontal, 26).padding(.vertical, 12)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Share note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("export.done")
                }
            }
        }
        .presentationDetents([.height(465), .large])
        .presentationDragIndicator(.visible)
        .task(id: attempt) {
            guard ready == nil else { return }
            failure = nil
            do {
                let item = try await NotePackager.shared.make(note)
                guard !Task.isCancelled else { item.discard(); return }
                ready = item
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
        }
        .onDisappear {
            if let ready {
                self.ready = nil
                Task.detached(priority: .utility) { ready.discard() }
            }
        }
    }
}
