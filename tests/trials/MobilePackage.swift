import Foundation
import ImageIO
import VelinLinked

/// Reopen the synthetic ZIP attached by NoteExportTests on iPhone or iPad
/// through the real Mac import and search engines. No real vault is opened.
@main struct MobilePackage {
    enum Failure: Error { case expectedSample, importOrSearch, unexpectedFiles, image, references }

    static func verifyPractice(vault: URL, page: URL, path: String, text: String) async throws {
        let references = text.components(separatedBy: "\n").compactMap {
            PageImageReference($0, note: page, vault: vault)
        }
        let reader = MobileInkReader.shared
        guard references.count == 1, let reference = references.first,
              let sketch = await reader.find(reference), text.contains("120 N ÷ 2 = 60 N"),
              ChecklistProgress(in: MarkdownBlock.parse(text)).total == 2 else { throw Failure.expectedSample }
        let original = try Data(contentsOf: sketch.strokes)
        let png = try Data(contentsOf: sketch.preview)
        let bytes = try await reader.prepare(sketch)
        let copy = try await reader.persist(bytes, for: sketch)
        guard let url = VelinBoardLink.resolve(copy.token, in: vault, beside: page),
              try VelinLinked.validatedBytes(at: url) == bytes,
              let payload = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              payload["background"] as? String == "Dot grid",
              let elements = payload["elements"] as? [[String: Any]], elements.count == 13,
              elements.allSatisfy({ $0["kind"] as? String == "stroke" }),
              try Data(contentsOf: sketch.strokes) == original,
              try Data(contentsOf: sketch.preview) == png,
              try Data(contentsOf: page) == Data(text.utf8) else { throw Failure.references }
        let worker = VaultSearchWorker()
        _ = try await worker.refresh(vault, rebuild: true)
        let matches = try await worker.search(vault, query: "symmetry")
        guard matches.contains(where: { $0.relativePath == path }) else { throw Failure.importOrSearch }
        print("Beam note passed. One editable copy with 13 strokes on dotted paper, two tasks, indexed text and unchanged source files.")
    }

    static func main() async throws {
        guard CommandLine.arguments.count == 2 else { throw Failure.expectedSample }
        let manager = FileManager.default
        let vault = NoteFiles.canonical(manager.temporaryDirectory)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: vault, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: vault) }
        let receipt = try importDrop(vault: vault.path, folder: "From mobile",
                                     source: CommandLine.arguments[1], lecture: nil,
                                     renderedHtml: nil, recognizedText: nil)
        guard receipt.notes.count == 1, receipt.indexWarning == nil,
              let path = receipt.notes.first else { throw Failure.importOrSearch }
        let page = vault.appendingPathComponent(path)
        let text = try String(contentsOf: page, encoding: .utf8)
        let lines = text.components(separatedBy: "\n")
        if lines.first == "# Balancing a beam" {
            try await verifyPractice(vault: vault, page: page, path: path, text: text)
            return
        }
        guard lines.count == 12, lines[0] == "# Café / Beam: A → B", lines[2] == lines[6],
              lines[2] != lines[4], lines[7].isEmpty, lines[8] == "~~~", lines[10] == "~~~",
              lines[11].isEmpty else { throw Failure.expectedSample }
        guard page.lastPathComponent == "Note.md" else { throw Failure.references }
        let assets = page.deletingLastPathComponent().appendingPathComponent("_assets")
        let names = try manager.contentsOfDirectory(atPath: assets.path)
        guard names.count == 3, names.filter({ $0.hasSuffix(".png") }).count == 2,
              let ink = names.first(where: { $0.hasSuffix(".drawing") }),
              !(try Data(contentsOf: assets.appendingPathComponent(ink))).isEmpty else {
            throw Failure.unexpectedFiles
        }
        for image in names where image.hasSuffix(".png") {
            let link = "![Sketch](_assets/" + image + ")"
            guard [lines[2], lines[4]].contains(link), !lines[9].contains(image) else { throw Failure.references }
            let url = assets.appendingPathComponent(image)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let bitmap = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  bitmap.width > 0, bitmap.height > 0 else { throw Failure.image }
        }
        let inkURL = assets.appendingPathComponent(ink)
        let original = try Data(contentsOf: inkURL)
        let first = try [lines[2], lines[4]].map { line -> PageImageReference in
            guard let ref = PageImageReference(line, note: page, vault: vault) else { throw Failure.references }
            return ref
        }
        let reader = MobileInkReader.shared
        let a = await reader.find(first[0])
        let b = await reader.find(first[1])
        guard (a == nil) != (b == nil), let sketch = a ?? b else { throw Failure.references }
        let board = try await reader.prepare(sketch)
        let copy = try await reader.persist(board, for: sketch)
        guard let resolved = VelinBoardLink.resolve(copy.token, in: vault, beside: page),
              try VelinLinked.validatedBytes(at: resolved) == board,
              let record = try JSONSerialization.jsonObject(with: board) as? [String: Any],
              record["background"] as? String == "Square grid",
              let elements = record["elements"] as? [[String: Any]], elements.count == 1,
              elements.first?["kind"] as? String == "stroke",
              let points = elements.first?["points"] as? [[String: Any]], points.count >= 16,
              let x1 = points.first?["x"] as? Double, let y1 = points.first?["y"] as? Double,
              let x2 = points.last?["x"] as? Double, let y2 = points.last?["y"] as? Double,
              abs(x2 - x1 - 150) < 0.01, abs(y2 - y1 + 45) < 0.01,
              points.first?["rawPressure"] as? Double == 0.5,
              try Data(contentsOf: inkURL) == original,
              try String(contentsOf: page, encoding: .utf8) == text else { throw Failure.references }
        let worker = VaultSearchWorker()
        _ = try await worker.refresh(vault, rebuild: true)
        let matches = try await worker.search(vault, query: "Beam")
        guard matches.contains(where: { $0.relativePath == path }) else { throw Failure.importOrSearch }
        print("Mobile archive passed. One indexed note, two decoded PNGs, one editable Velin stroke with grid, pressure and endpoints, unchanged PencilKit data and a shared reference.")
    }
}
