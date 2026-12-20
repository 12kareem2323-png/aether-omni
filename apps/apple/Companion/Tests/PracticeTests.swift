#if os(iOS)
import Foundation
import PencilKit
import XCTest
@testable import Aether

final class PracticeTests: XCTestCase {
    @MainActor func testPracticeCameraAndArchive() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = root.appending(path: "Notes")
        let store = PocketStore(folder: directory, support: root.appending(path: "Storage"), role: .phone)
        let drawing = BeamPractice.drawing()
        let image = try await SketchExport.make(drawing, paper: .dots)
        let original = try await store.createPractice(image)
        let copy = try await store.createPractice(image)
        let a = try XCTUnwrap(SketchRef.last(in: original.text))
        let b = try XCTUnwrap(SketchRef.last(in: copy.text))
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(TaskDigest(original.text).total, 2)
        let paper = try await store.sketchData(a, ink: false)
        XCTAssertEqual(SketchPaper.fromPreview(paper), .dots)
        let loaded = try await store.sketchData(a, ink: true)
        XCTAssertEqual(loaded, image.ink)
        let strokes = try PKDrawing(data: loaded)
        XCTAssertEqual(strokes.strokes.count, 13)
        let view = SketchViewport(frame: .init(x: 0, y: 0, width: 305, height: 425))
        view.canvas.drawing = strokes
        let originalInk = view.canvas.drawing.dataRepresentation()
        for size in [CGSize(width: 305, height: 425), CGSize(width: 700, height: 218),
                     CGSize(width: 940, height: 540)] {
            view.frame.size = size
            view.canvas.zoomScale = 2
            view.fit()
            view.layoutIfNeeded()
            let scale = view.canvas.zoomScale, offset = view.canvas.contentOffset
            let ink = strokes.bounds.applying(.init(scaleX: scale, y: scale))
                .offsetBy(dx: -offset.x, dy: -offset.y)
            XCTAssertTrue(view.bounds.insetBy(dx: 10, dy: 10).contains(ink), "\(view.bounds), \(ink)")
            XCTAssertEqual(view.canvas.drawing.dataRepresentation(), originalInk)
        }
        let prepared = try await NotePackager.shared.make(original, store: store)
        defer { prepared.discard() }
        XCTAssertEqual(prepared.editable, 1)
        let attachment = XCTAttachment(contentsOfFile: prepared.archive)
        attachment.name = "Beam exercise"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor func testExistingNoteAndAssetsSurvivePracticeCollision() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let docs = root.appending(path: "Notes")
        let store = PocketStore(folder: docs, support: root.appending(path: "Storage"), role: .phone)
        let sample = try await SketchExport.make(BeamPractice.drawing(), paper: .grid)
        let id = UUID()
        let page = try await store.create("Keep this page", id: id)
        do {
            _ = try await store.createPractice(sample, id: id)
            XCTFail("Overwrote a note")
        } catch PocketError.changed {}
        XCTAssertEqual(try String(contentsOf: page.url, encoding: .utf8), "Keep this page")
        let folder = docs.appending(path: "_assets")
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        let ref = SketchRef(id: UUID())
        try await store.saveSketch(ref, pixels: sample.png, ink: sample.ink, expected: nil)
        do {
            _ = try await store.createPractice(sample, sketchID: ref.id)
            XCTFail("A reserved drawing identifier must prevent publishing the practice note")
        } catch PocketError.changed {}
        let stillHere = try await store.sketchData(ref, ink: true)
        XCTAssertEqual(stillHere, sample.ink)
        let pages = try await store.list()
        XCTAssertEqual(pages.map(\.id), [page.id])
    }

    @MainActor func testPaperChangeKeepsBothDrawingsAndOriginalNote() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let docs = root.appending(path: "Notes")
        let store = PocketStore(folder: docs, support: root.appending(path: "Storage"), role: .phone)
        let other = PocketStore(folder: docs, support: root.appending(path: "Other"), role: .phone)
        let drawing = BeamPractice.drawing()
        let first = try await SketchExport.make(drawing, paper: .dots)
        let page = try await store.createPractice(first)
        let ref = try XCTUnwrap(SketchRef.last(in: page.text))
        let opened = try await store.openSketch(ref)
        let paper = try await SketchExport.make(drawing, paper: .grid)
        try await other.saveSketch(ref, pixels: paper.png, ink: opened.ink, expected: opened.revision)

        var updated = drawing
        updated.strokes.removeLast()
        let mine = try await SketchExport.make(updated, paper: .ruled)
        do {
            try await store.saveSketch(ref, pixels: mine.png, ink: mine.ink, expected: opened.revision)
            XCTFail("An unchanged ink file must not mask a preview conflict")
        } catch PocketError.changed {}
        let recovery = try await store.recoverSketch(mine)
        let recovered = try XCTUnwrap(SketchRef.last(in: recovery.text))
        XCTAssertNotEqual(recovered, ref)
        let a = try await store.openSketch(ref)
        let b = try await store.openSketch(recovered)
        XCTAssertEqual(a.preview, paper.png)
        XCTAssertEqual(a.ink, opened.ink)
        XCTAssertEqual(b.preview, mine.png)
        XCTAssertEqual(b.ink, mine.ink)
        XCTAssertEqual(try PKDrawing(data: b.ink).strokes.count, 12)
        XCTAssertEqual(try String(contentsOf: page.url, encoding: .utf8), page.text)
        let pages = try await store.list()
        XCTAssertEqual(Set(pages.map(\.id)), [page.id, recovery.id])
    }

    @MainActor func testDeletedPreviewCannotBeSilentlyOverwritten() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let docs = root.appending(path: "Notes")
        let store = PocketStore(folder: docs, support: root.appending(path: "Data"), role: .phone)
        let ref = SketchRef(id: UUID())
        let picture = try await SketchExport.make(BeamPractice.drawing(), paper: .dots)
        try await store.saveSketch(ref, pixels: picture.png, ink: picture.ink, expected: nil)
        let opened = try await store.openSketch(ref)
        let url = docs.appending(path: "_assets/sketch-\(ref.id.uuidString).png")
        try FileManager.default.removeItem(at: url)
        do {
            try await store.saveSketch(ref, pixels: picture.png, ink: Data([5]), expected: opened.revision)
            XCTFail("A deleted preview must be reported on the original edit")
        } catch PocketError.changed {}
        let missing = try await store.openSketch(ref)
        XCTAssertNil(missing.preview)
        XCTAssertEqual(missing.ink, picture.ink)
        try await store.saveSketch(ref, pixels: picture.png, ink: picture.ink, expected: missing.revision)
        XCTAssertEqual(try Data(contentsOf: url), picture.png)
    }

    func testNegativeAndEmptyDrawingBounds() {
        let size = CGSize(width: 320, height: 360)
        for ink in [CGRect(x: -470, y: -330, width: 810, height: 540),
                    CGRect(x: 300, y: 500, width: 10, height: 8)] {
            let camera = InkCamera(view: size, ink: ink)
            XCTAssertEqual(ink.midX * camera.zoom - camera.offset.x, size.width / 2, accuracy: 0.01)
            XCTAssertEqual(ink.midY * camera.zoom - camera.offset.y, size.height / 2, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(camera.padding.left, -camera.offset.x)
            XCTAssertGreaterThanOrEqual(camera.padding.top, -camera.offset.y)
        }
        for bounds in [CGRect.null, .infinite, .zero] {
            let camera = InkCamera(view: size, ink: bounds)
            XCTAssertEqual(camera.zoom, 1)
            XCTAssertEqual(camera.offset, .zero)
        }
    }
}
#endif
