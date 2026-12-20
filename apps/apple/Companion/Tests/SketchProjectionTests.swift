#if os(iOS)
import UIKit
import Testing
@testable import Aether

@MainActor struct SketchProjectionTests {
    @Test func reversibleWithUnicodeAdjacentChaptersAndCodeExamples() throws {
        let figure = SketchRef(id: UUID())
        let second = SketchRef(id: UUID())
        let md = "Café 🧑🏿‍🔬\r\n\r\n\(figure.markdown)\r\n\r\n~~~markdown\n\(second.markdown)\n~~~\n\(second.markdown)\nΩ"
        let display = SketchProjection.decode(md)
        #expect(SketchProjection.entries(in: display).map(\.1) == [figure, second])
        #expect(SketchProjection.encode(display).utf8.elementsEqual(md.utf8))
        let notes = NSMutableAttributedString(attributedString: display)
        notes.append(NSAttributedString(string: "\nRead the diagram."))
        #expect(SketchProjection.encode(notes).utf8.elementsEqual((md + "\nRead the diagram.").utf8))
    }

    @Test func adjacentAndDanglingReferencesStayIntact() {
        let ref = SketchRef(id: UUID())
        let pair = NSMutableAttributedString(attributedString: SketchProjection.attachment(ref))
        pair.append(SketchProjection.attachment(ref))
        pair.append(NSAttributedString(string: "\u{fffc} plain text"))
        #expect(SketchProjection.encode(pair) == ref.markdown + ref.markdown + "\u{fffc} plain text")
        let external = "![Sketch](https://example.org/1.png)\n![Sketch](_assets/sketch-../secret.png)\n" +
            ref.markdown.lowercased() + "\n— \(ref.markdown)"
        let projected = SketchProjection.decode(external)
        #expect(SketchProjection.entries(in: projected).isEmpty)
        #expect(SketchProjection.encode(projected) == external)
    }

    @Test func undoAndRedoPreserveBothSides() throws {
        let view = UndoView(frame: .zero, textContainer: nil)
        #expect(view.textLayoutManager != nil)
        view.reloadImages()
        view.text = "Applied loads\nResult"
        view.selectedRange = NSRange(location: "Applied loads".utf16.count, length: 0)
        let ref = SketchRef(id: UUID())
        let manager = try #require(view.undoManager)
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        view.addDrawing(ref)
        manager.endUndoGrouping()
        let saved = "Applied loads\n\n\(ref.markdown)\n\n\nResult"
        #expect(view.markdown == saved)
        #expect(view.text.contains("\u{fffc}"))
        manager.undo()
        #expect(view.markdown == "Applied loads\nResult")
        manager.redo()
        #expect(view.markdown == saved)
    }
}

private final class UndoView: SketchTextView {
    let undo = UndoManager()
    override var undoManager: UndoManager? { undo }
}
#endif

#if os(iOS)
extension SketchProjectionTests {
    @Test func drawingsAreIndependentAfterDuplicatingThePage() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PocketStore(folder: root.appending(path: "Docs"), support: root.appending(path: "Data"), role: .phone)
        let source = SketchRef(id: UUID())
        let ink = Data("source-ink".utf8), pixels = Data("source-preview".utf8)
        try await store.saveSketch(source, pixels: pixels, ink: ink, expected: nil)
        let code = "~~~\n\(source.markdown)\n~~~\n"
        let original = "A ✏️\n\(source.markdown)\n\n\(code)\(source.markdown)\n"
        let first = try await store.create(original)
        let copy = try await store.duplicate(original)
        let refs = SketchTokens.references(in: copy.text)
        let ref = try #require(refs.first?.1)
        #expect(ref != source && refs.count == 2 && refs.last?.1 == ref)
        #expect(copy.text.contains(code))
        #expect(try await store.sketchData(ref, ink: true) == ink)
        let edit = Data("new-ink".utf8)
        try await store.saveSketch(ref, pixels: edit, ink: edit, expected: SketchRevision(ink: ink, preview: pixels))
        #expect(try await store.sketchData(source, ink: true) == ink)
        #expect(try await store.sketchData(source, ink: false) == pixels)
        #expect(try await store.open(first.id).text == original)
        #expect(try await store.sketchData(ref, ink: true) == edit)
        await #expect(throws: PocketError.self) {
            try await store.saveSketch(ref, pixels: pixels, ink: ink, expected: SketchRevision(ink: ink, preview: pixels))
        }
        #expect(try await store.sketchData(ref, ink: false) == edit)
    }

    @Test func missingPictureDoesNotPublishAnIncompleteCopy() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PocketStore(folder: root.appending(path: "Docs"), support: root.appending(path: "Data"), role: .phone)
        let absent = SketchRef(id: UUID()), ready = SketchRef(id: UUID())
        let value = Data([1, 2, 3])
        try await store.saveSketch(ready, pixels: value, ink: value, expected: nil)
        let source = "Diagram\n\(absent.markdown)\n\(ready.markdown)\n"
        await #expect(throws: (any Error).self) { _ = try await store.duplicate(source) }
        #expect(try await store.list().isEmpty)
        let directory = root.appending(path: "Docs/_assets")
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(files.count == 2)
        #expect(try await store.sketchData(ready, ink: true) == value)
    }
}
#endif

#if os(iOS)
import PencilKit

extension SketchProjectionTests {
    @Test func nativeInkAndPaperPersistWithoutLosingStrokeData() async throws {
        var points: [PKStrokePoint] = []
        for n in 0..<16 {
            let position = CGPoint(x: 70 + n * 7, y: 60 + n * 2)
            let point = PKStrokePoint(location: position, timeOffset: TimeInterval(n) / 60,
                                      size: CGSize(width: 3, height: 3), opacity: 1,
                                      force: 0.5, azimuth: 0, altitude: .pi / 2)
            points.append(point)
        }
        let ink = PKInk(.pen, color: .black)
        let path = PKStrokePath(controlPoints: points, creationDate: Date(timeIntervalSince1970: 1234))
        let drawing = PKDrawing(strokes: [PKStroke(ink: ink, path: path)])
        for paper in SketchPaper.allCases {
            let export = try await SketchExport.make(drawing, paper: paper)
            let reopened = try PKDrawing(data: export.ink)
            #expect(reopened.strokes.count == 1)
            #expect(reopened.strokes[0].path.count == points.count)
            #expect(SketchPaper.fromPreview(export.png) == paper)
            let bitmap = try #require(UIImage(data: export.png)?.cgImage)
            #expect(bitmap.width > 100 && bitmap.width <= 2200)
            #expect(bitmap.height > 30 && bitmap.height <= 2200)
        }
        #expect(SketchPaper.fromPreview(Data([0, 1])) == .plain)
    }
}
#endif
