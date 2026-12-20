import CryptoKit
import Foundation
import ImageIO

/// Paper is part of the rendered PNG. Editing the paper alone may leave the
/// PencilKit bytes unchanged. Check both without retaining two large files.
struct SketchRevision: Equatable, Sendable {
    let ink: SHA256.Digest
    let preview: SHA256.Digest?

    init(ink: Data, preview: Data?) {
        self.ink = SHA256.hash(data: ink)
        self.preview = preview.map { SHA256.hash(data: $0) }
    }
}

/// Serialize the two parts of a sketch and Markdown publication on the
/// notebook actor. Callers never need to send UIKit objects across threads.
extension PocketStore {
    private static var maxAssetBytes: Int { 32 * 1024 * 1024 }

    private func sketchLocation(_ ref: SketchRef) throws -> URL {
        let directory = folder.appending(path: "_assets")
        for location in [folder, directory] {
            try FileManager.default.createDirectory(at: location, withIntermediateDirectories: true)
            let info = try location.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard info.isDirectory == true && info.isSymbolicLink != true else { throw PocketError.invalid }
        }
        return directory.appending(path: "sketch-" + ref.id.uuidString)
    }

    func sketchData(_ ref: SketchRef, ink: Bool) throws -> Data {
        let url = try sketchLocation(ref).appendingPathExtension(ink ? "drawing" : "png")
        return try readSketchData(at: url)
    }

    private func readSketchData(at url: URL) throws -> Data {
        let data = try Self.readFile(url, limit: Self.maxAssetBytes).data
        guard !data.isEmpty else { throw PocketError.unreadable }
        return data
    }

    private func optionalPreview(_ url: URL) throws -> Data? {
        do { return try readSketchData(at: url) }
        catch let problem as CocoaError where problem.code == .fileReadNoSuchFile { return nil }
    }

    func openSketch(_ ref: SketchRef) throws -> (ink: Data, preview: Data?, revision: SketchRevision) {
        let location = try sketchLocation(ref)
        let ink = try readSketchData(at: location.appendingPathExtension("drawing"))
        let preview = try optionalPreview(location.appendingPathExtension("png"))
        return (ink, preview, SketchRevision(ink: ink, preview: preview))
    }

    /// Stage each new file on the same volume before publishing its name.
    /// A competing writer that has already claimed the name wins.
    private func publishNew(_ bytes: Data, at url: URL) throws {
        let files = FileManager.default
        let scratch = url.deletingLastPathComponent().appending(path: ".drawing-" + UUID().uuidString)
        try bytes.write(to: scratch, options: .withoutOverwriting)
        defer { try? files.removeItem(at: scratch) }
        do { try files.moveItem(at: scratch, to: url) }
        catch let problem as CocoaError where problem.code == .fileWriteFileExists { throw PocketError.changed }
    }

    func saveSketch(_ ref: SketchRef, pixels: Data, ink: Data, expected: SketchRevision?) throws {
        guard !pixels.isEmpty, !ink.isEmpty, max(pixels.count, ink.count) <= Self.maxAssetBytes
        else { throw PocketError.largeSketch }
        let base = try sketchLocation(ref)
        let target = base.appendingPathExtension("drawing")
        let preview = base.appendingPathExtension("png")
        // Serialize cooperating Files edits across both items. No suspension
        // between checking the revision and committing the replacement.
        var failure: NSError?
        var result: Result<Void, Error>?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(writingItemAt: target, options: .forReplacing,
                               writingItemAt: preview, options: .forReplacing, error: &failure) { a, b in
            result = Result {
                guard a.standardizedFileURL == target.standardizedFileURL,
                      b.standardizedFileURL == preview.standardizedFileURL else { throw PocketError.changed }
                let prior: Data?
                if let expected {
                    guard let old = try? readSketchData(at: a),
                          try SketchRevision(ink: old, preview: optionalPreview(b)) == expected
                    else { throw PocketError.changed }
                    prior = old
                    try ink.write(to: a, options: .atomic)
                } else {
                    guard !FileManager.default.fileExists(atPath: b.path) else { throw PocketError.changed }
                    prior = nil
                    try publishNew(ink, at: a)
                }
                do {
                    if expected?.preview == nil { try publishNew(pixels, at: b) }
                    else { try pixels.write(to: b, options: .atomic) }
                } catch {
                    if (try? readSketchData(at: a)) == ink {
                        if let prior { try prior.write(to: a, options: .atomic) }
                        else { try FileManager.default.removeItem(at: a) }
                    }
                    throw error
                }
            }
        }
        if let failure { throw failure }
        guard let result else { throw PocketError.storage }
        try result.get()
    }

    func createPractice(_ sample: SketchExport, beam: BeamBalance? = nil, id: UUID = UUID(), sketchID: UUID = UUID()) throws -> PocketNote {
        try createIllustratedPage(sample, id: id, sketchID: sketchID) { ref in
            beam?.markdown(drawing: ref.markdown) ?? BeamPractice.text(for: ref)
        }
    }

    func recoverSketch(_ sample: SketchExport) throws -> PocketNote {
        try createIllustratedPage(sample, id: UUID(), sketchID: UUID()) { ref in
            "# Recovered drawing\n\n\(ref.markdown)\n"
        }
    }

    /// Publish a page only once its independent drawing and PNG both exist.
    private func createIllustratedPage(_ sample: SketchExport, id: UUID, sketchID: UUID,
                                       content: (SketchRef) -> String) throws -> PocketNote {
        let ref = SketchRef(id: sketchID)
        let target = try sketchLocation(ref)
        let note = folder.appending(path: id.uuidString + ".md")
        guard !FileManager.default.fileExists(atPath: note.path) else { throw PocketError.changed }
        try Task.checkCancellation()
        try saveSketch(ref, pixels: sample.png, ink: sample.ink, expected: nil)
        do {
            try Task.checkCancellation()
            return try create(content(ref), id: id)
        } catch {
            if !FileManager.default.fileExists(atPath: note.path) {
                for (ext, data) in [("png", sample.png), ("drawing", sample.ink)] {
                    let url = target.appendingPathExtension(ext)
                    if (try? readSketchData(at: url)) == data { try? FileManager.default.removeItem(at: url) }
                }
            }
            throw error
        }
    }

    /// Preserve repeated references within a copy, while making all copied
    /// drawings independent of the source. Never rewrite a fenced example.
    func duplicate(_ source: String) throws -> PocketNote {
        try copyPage(source, assets: nil)
    }

    private func copyPage(_ source: String, assets: URL?) throws -> PocketNote {
        let tokens = SketchTokens.references(in: source)
        if tokens.isEmpty { return try create(source) }
        if let assets { try requireRealDirectory(assets) }
        var remaining = NotePackageLimits.bytes - source.utf8.count
        var mapping: [SketchRef: SketchRef] = [:]
        var created: [URL] = []
        let result = NSMutableString(string: source)
        do {
            for (range, ref) in tokens.reversed() {
                try Task.checkCancellation()
                let new: SketchRef
                if let copied = mapping[ref] {
                    new = copied
                } else {
                    new = SketchRef(id: UUID())
                    if assets != nil, mapping.count >= NotePackageLimits.drawings { throw NoteImportError.size }
                    let oldURL = try assets?.appending(path: "sketch-" + ref.id.uuidString) ?? sketchLocation(ref)
                    let newURL = try sketchLocation(new)
                    for ext in ["png", "drawing"] {
                        let old = oldURL.appendingPathExtension(ext)
                        let data: Data
                        do { data = try readSketchData(at: old) }
                        catch let error as CocoaError where ext == "drawing" &&
                            [.fileReadNoSuchFile, .fileNoSuchFile].contains(error.code) {
                            continue
                        } catch {
                            if assets != nil { throw NoteImportError.missing }
                            throw error
                        }
                        if assets != nil {
                            guard data.count <= remaining else { throw NoteImportError.size }
                            remaining -= data.count
                            if ext == "png" { try validatePreview(data) }
                        }
                        let dest = newURL.appendingPathExtension(ext)
                        try publishNew(data, at: dest)
                        created.append(dest)
                    }
                    mapping[ref] = new
                }
                result.replaceCharacters(in: range, with: new.markdown)
            }
            try Task.checkCancellation()
            return try create(result as String)
        } catch {
            // Only files created for this unpublished copy can be rolled back.
            for file in created { try? FileManager.default.removeItem(at: file) }
            throw error
        }
    }
}

enum NotePackageLimits {
    static let bytes = 250 * 1024 * 1024
    static let drawings = 2_000
}

enum NoteImportError: LocalizedError {
    case chooseFolder, ambiguous, missing, size
    var errorDescription: String? {
        switch self {
        case .chooseFolder:
            "This note has drawings. Choose Import note folder and select the folder containing both the note and _assets."
        case .ambiguous:
            "Select a folder with one Markdown note. Unzip shared notes in Files first."
        case .missing:
            "A drawing is missing or unreadable. Keep the original _assets folder next to the note."
        case .size:
            "This note has too many drawings or exceeds 250 MB. Split the note and try again."
        }
    }
}

extension PocketStore {
    /// The user grants access to one file or folder through the system picker.
    /// No arbitrary image link in Markdown is interpreted as a file path.
    func importNote(from url: URL) throws -> PocketNote {
        guard url.isFileURL else { throw PocketError.unsupported }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var result: Result<PocketNote, Error>?
        var failure: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &failure) { local in
            result = Result {
                try Task.checkCancellation()
                let info = try local.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard info.isSymbolicLink != true else { throw PocketError.invalid }
                if info.isDirectory == true {
                    let file = try packageMarkdown(in: local)
                    let page = try read(file)
                    return try copyPage(page.text, assets: file.deletingLastPathComponent().appending(path: "_assets"))
                }
                guard ["md", "txt", "markdown"].contains(local.pathExtension.lowercased()) else {
                    throw PocketError.unsupported
                }
                let page = try read(local)
                guard SketchTokens.references(in: page.text, limit: 1).isEmpty else { throw NoteImportError.chooseFolder }
                return try create(page.text)
            }
        }
        if let failure { throw failure }
        guard let result else { throw PocketError.unreadable }
        return try result.get()
    }

    private func requireRealDirectory(_ directory: URL) throws {
        let info = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard info.isDirectory == true && info.isSymbolicLink != true else { throw PocketError.invalid }
    }

    /// Accept the extracted root or the single "Note" directory made by some
    /// ZIP readers. Do not walk an entire user-selected vault.
    private func packageMarkdown(in root: URL) throws -> URL {
        for directory in [root, root.appending(path: "Note", directoryHint: .isDirectory)] {
            do { try requireRealDirectory(directory) } catch { throw NoteImportError.ambiguous }
            var readFailed = false
            guard let items = FileManager.default.enumerator(
                at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                options: [.skipsSubdirectoryDescendants, .skipsHiddenFiles],
                errorHandler: { _, _ in readFailed = true; return false }
            ) else { throw NoteImportError.ambiguous }
            var candidate: URL?
            var scanned = 0
            for case let file as URL in items {
                try Task.checkCancellation()
                scanned += 1
                guard scanned <= 4096 else { throw NoteImportError.ambiguous }
                guard ["md", "markdown"].contains(file.pathExtension.lowercased()) else { continue }
                guard candidate == nil else { throw NoteImportError.ambiguous }
                candidate = file
            }
            guard !readFailed else { throw NoteImportError.ambiguous }
            if let candidate { return candidate }
        }
        throw NoteImportError.ambiguous
    }

    private func validatePreview(_ data: Data) throws {
        guard let image = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(image) as String? == "public.png",
              CGImageSourceGetStatus(image) == .statusComplete,
              let info = CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int,
              (1...8192).contains(width), (1...8192).contains(height), width * height <= 16_777_216
        else { throw NoteImportError.missing }
    }
}
