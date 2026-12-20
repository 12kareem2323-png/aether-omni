#if os(iOS)
import Foundation
import XCTest
import PencilKit
import UIKit
@testable import Aether

final class NoteExportTests: XCTestCase {
    @MainActor
    func testPortableArchiveWithIndependentInkAndRepeatedImage() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let files = FileManager.default
        defer { try? files.removeItem(at: root) }
        let docs = root.appending(path: "Notes")
        let store = PocketStore(folder: docs, support: root.appending(path: "Private"), role: .phone)
        let a = SketchRef(id: UUID()), b = SketchRef(id: UUID()), other = SketchRef(id: UUID())
        let ink = PKInk(.pen, color: .systemIndigo)
        var points = [PKStrokePoint]()
        for n in 0..<16 {
            let point = CGPoint(x: 30 + n * 10, y: 75 - n * 3)
            points.append(PKStrokePoint(location: point, timeOffset: TimeInterval(n) / 60,
                                        size: .init(width: 4, height: 4), opacity: 1,
                                        force: 0.5, azimuth: 0, altitude: .pi / 2))
        }
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 456))
        let drawing = PKDrawing(strokes: [PKStroke(ink: ink, path: path)])
        let export = try await SketchExport.make(drawing, paper: .grid)
        for ref in [a, b, other] {
            try await store.saveSketch(ref, pixels: export.png, ink: export.ink, expected: nil)
        }
        let assets = docs.appending(path: "_assets")
        try files.removeItem(at: assets.appending(path: "sketch-\(b.id.uuidString).drawing"))
        let source = "# Café / Beam: A → B\n\n\(a.markdown)\n\n\(b.markdown)\n\n\(a.markdown)\n" +
            "\n~~~\n\(other.markdown)\n~~~\n"
        let page = try await store.create(source)
        try await store.create("This is a different note.")
        let prepared = try await NotePackager.shared.make(page, store: store)
        defer { prepared.discard() }
        XCTAssertEqual(prepared.count, 2)
        XCTAssertEqual(prepared.editable, 1)
        XCTAssertEqual(try Data(contentsOf: prepared.markdown), Data(source.utf8))
        XCTAssertEqual(prepared.archive.lastPathComponent, "Aether - Café Beam A → B.zip")
        XCTAssertEqual(prepared.markdown.lastPathComponent, "Note.md")
        let copied = prepared.markdown.deletingLastPathComponent().appending(path: "_assets")
        XCTAssertEqual(try Set(files.contentsOfDirectory(atPath: copied.path)),
                       ["sketch-\(a.id.uuidString).png", "sketch-\(b.id.uuidString).png", "sketch-\(a.id.uuidString).drawing"])
        let original = try Data(contentsOf: copied.appending(path: "sketch-\(a.id.uuidString).drawing"))
        XCTAssertEqual(original, export.ink)
        XCTAssertEqual(try PKDrawing(data: original).strokes.count, 1)
        // A second device may already have a note with the exported UUID.
        // Import must allocate one new identity *per sketch*, not per mention.
        let destination = root.appending(path: "Receiver")
        let receiver = PocketStore(folder: destination, support: root.appending(path: "Support2"), role: .phone)
        try await receiver.saveSketch(a, pixels: export.png, ink: export.ink, expected: nil)
        let restored = try await receiver.importNote(from: prepared.markdown.deletingLastPathComponent())
        let ids = SketchTokens.references(in: restored.text).map(\.1)
        XCTAssertEqual(ids.count, 3)
        let first = try XCTUnwrap(ids.first)
        XCTAssertEqual(first, ids.last)
        XCTAssertEqual(Set(ids).count, 2)
        XCTAssertTrue(Set(ids).isDisjoint(with: [a,b,other]))
        XCTAssertTrue(restored.text.contains("Café / Beam: A → B"))
        XCTAssertTrue(restored.text.contains("~~~\n\(other.markdown)\n~~~"))
        let originalInk = try await receiver.sketchData(first, ink: true)
        let pixels = try await receiver.sketchData(first, ink: false)
        XCTAssertEqual(pixels, export.png)
        XCTAssertEqual(originalInk, export.ink)
        let received = destination.appending(path: "_assets")
        XCTAssertEqual(try files.contentsOfDirectory(atPath: received.path).count, 5)
        try await receiver.saveSketch(first, pixels: export.png, ink: PKDrawing().dataRepresentation(), expected: SketchRevision(ink: originalInk, preview: pixels))
        let otherInk = try await receiver.sketchData(a, ink: true)
        XCTAssertEqual(otherInk, original)
        XCTAssertEqual(try Data(contentsOf: prepared.markdown), Data(source.utf8))
        let after = try Data(contentsOf: copied.appending(path: "sketch-\(a.id.uuidString).drawing"))
        XCTAssertEqual(after, original)
        let bytes = try Data(contentsOf: prepared.archive)
        XCTAssertEqual(Array(bytes.prefix(4)), [80, 75, 3, 4])
        // The attachment is synthetic and permits checking the ZIP with the
        // desktop import pipeline without opening anyone's real notes.
        let sample = XCTAttachment(contentsOfFile: prepared.archive)
        sample.name = "Drawing sample"
        sample.lifetime = .keepAlways
        add(sample)
    }

    @MainActor
    func testImportFolderFailsWithoutPartialCopies() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let selection = root.appending(path: "Selected")
        let package = selection.appending(path: "Note")
        let assets = package.appending(path: "_assets")
        let page = package.appending(path: "Note.md")
        let receiver = root.appending(path: "Received")
        let store = PocketStore(folder: receiver, support: root.appending(path: "Private"), role: .phone)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        let a = SketchRef(id: UUID()), b = SketchRef(id: UUID())
        let text = "# Café\n\(a.markdown)\n\(b.markdown)\n"
        try Data(text.utf8).write(to: page)
        let png = try XCTUnwrap(UIGraphicsImageRenderer(size: .init(width: 4, height: 4))
            .image { $0.fill(CGRect(x: 0, y: 0, width: 4, height: 4)) }.pngData())
        let first = assets.appending(path: "sketch-\(a.id.uuidString).png")
        let second = assets.appending(path: "sketch-\(b.id.uuidString).png")
        try png.write(to: second)
        func reject(_ url: URL, _ scenario: String) async throws {
            do {
                _ = try await store.importNote(from: url)
                XCTFail("Imported \(scenario)")
            } catch {}
            let list = try await store.list()
            XCTAssertTrue(list.isEmpty)
            let local = receiver.appending(path: "_assets")
            if fm.fileExists(atPath: local.path) {
                XCTAssertTrue(try fm.contentsOfDirectory(atPath: local.path).isEmpty)
            }
        }
        try await reject(page, "a loose note that needs its assets")
        try await reject(selection, "incomplete note")
        try fm.createSymbolicLink(at: first, withDestinationURL: second)
        try await reject(selection, "linked file")
        try fm.removeItem(at: first)
        try Data([42]).write(to: first)
        try await reject(selection, "invalid preview")
        try png.write(to: first)
        let extra = package.appending(path: "Other.md")
        try Data("Private".utf8).write(to: extra)
        try await reject(selection, "ambiguous notebook")
        try fm.removeItem(at: extra)
        let realFolder = root.appending(path: "Elsewhere")
        try fm.moveItem(at: assets, to: realFolder)
        try fm.createSymbolicLink(at: assets, withDestinationURL: realFolder)
        try await reject(selection, "linked directory")
        try fm.removeItem(at: assets)
        try fm.moveItem(at: realFolder, to: assets)
        let imported = try await store.importNote(from: selection)
        XCTAssertEqual(SketchTokens.references(in: imported.text).count, 2)
        XCTAssertEqual(try Data(contentsOf: page), Data(text.utf8))
        let plain = root.appending(path: "Class.txt")
        try Data("My homework".utf8).write(to: plain)
        let copy = try await store.importNote(from: plain)
        XCTAssertEqual(copy.text, "My homework")
        XCTAssertNotEqual(copy.url, plain)
    }

    @MainActor
    func testMissingChangedAndEscapingFilesFailClosed() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let files = FileManager.default
        defer { try? files.removeItem(at: root) }
        let docs = root.appending(path: "Notes")
        let store = PocketStore(folder: docs, support: root.appending(path: "Private"), role: .phone)
        let ref = SketchRef(id: UUID())
        let page = try await store.create("Notes\n\n\(ref.markdown)\n")
        do {
            let package = try await store.stageNote(page)
            package.discard()
            XCTFail("Missing PNG was silently dropped.")
        } catch NoteExportError.missing {}
        let outside = root.appending(path: "outside")
        try Data("unrelated".utf8).write(to: outside)
        try files.createSymbolicLink(at: docs.appending(path: "_assets/sketch-\(ref.id.uuidString).png"),
                                     withDestinationURL: outside)
        do {
            let package = try await store.stageNote(page)
            package.discard()
            XCTFail("A symbolic link escaped the notebook.")
        } catch NoteExportError.missing {}
        _ = try await store.update(page, text: "Different content")
        do {
            let package = try await store.stageNote(page)
            package.discard()
            XCTFail("Exported an out-of-date note.")
        } catch PocketError.changed {}
        XCTAssertEqual(NoteExport.stem("..\\//   ."), "Aether note")
        XCTAssertEqual(NoteExport.stem("CON"), "Aether - CON")
        XCTAssertLessThan(NoteExport.stem(String(repeating: "🧑🏽‍🔧", count: 100)).utf8.count, 160)
    }
}
#endif
