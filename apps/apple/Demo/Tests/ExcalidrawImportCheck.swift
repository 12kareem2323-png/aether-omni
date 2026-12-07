import Foundation
import VelinLinked

@main enum ExcalidrawImportCheck {
    typealias Object = [String: Any]

    static func main() throws {
        let fm = FileManager.default
        let vault = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: vault) }
        let note = vault.appendingPathComponent("Test.md")
        try Data().write(to: note)
        let file = vault.appendingPathComponent("Lesson.excalidraw")
        func item(_ type: String, _ props: Object = [:]) -> Object {
            var base: Object = ["id": UUID().uuidString, "type": type, "x": -15, "y": -40, "width": 48, "height": 20,
                                "strokeColor": "#ff8040", "backgroundColor": "transparent", "strokeWidth": 3, "roughness": 1,
                                "angle": 0, "opacity": 80, "isDeleted": false, "groupIds": [], "roundness": NSNull()]
            base.merge(props) { _, new in new }
            return base
        }
        let objects = [
            item("freedraw", ["points": [[0, 0], [24, 9], [48, 0]], "pressures": [0.1, 0.9, 0.7], "simulatePressure": false]),
            item("line", ["points": [[0, 0], [12, 9]]]),
            item("arrow", ["points": [[0, 0], [48, 20]], "endArrowhead": "arrow"]),
            item("rectangle", ["strokeStyle": "dashed", "backgroundColor": "#ffff00", "angle": Double.pi / 2]),
            item("ellipse"), item("text", ["text": "α = 2", "fontSize": 18]),
            item("line", ["points": [[0, 0], [10, 6], [25, 12]]]),
            item("image", ["fileId": "original-only"]), item("diamond"), item("text", ["isDeleted": true]),
            item("rectangle", ["x": "invalid"])
        ]
        func write(_ objects: [Object], to file: URL, version: Int = 2) throws -> Data {
            let data = try JSONSerialization.data(withJSONObject: ["type": "excalidraw", "version": version, "elements": objects,
                "appState": ["viewBackgroundColor": "#fff"], "files": ["original-only": ["dataURL": "data:image/png;base64,iVBORw=="]]],
                options: [.prettyPrinted, .sortedKeys])
            try data.write(to: file, options: .atomic)
            return data
        }
        let original = try write(objects, to: file)
        let markdown = try VelinBoardLink.importBoard(from: file, in: vault, beside: note)
        let boardLine = String(markdown.split(whereSeparator: \.isNewline)[0])
        guard let boardURL = VelinBoardLink.resolve(boardLine, in: vault, beside: note) else { fatalError("Broken board embed") }
        let sourceCopy = boardURL.deletingPathExtension().appendingPathExtension("excalidraw")
        let originalAfter = try Data(contentsOf: file), copied = try Data(contentsOf: sourceCopy)
        precondition(originalAfter == original && copied == original)
        let data = try VelinLinked.validatedBytes(at: boardURL)
        let doc = try JSONSerialization.jsonObject(with: data) as! Object
        let items = doc["elements"] as! [Object]
        precondition(items.compactMap { $0["kind"] as? String } == ["stroke", "line", "arrow", "rectangle", "ellipse", "text", "stroke"])
        let points = items[0]["points"] as! [[String: Double]]
        precondition(points.map { $0["pressure"]! } == [0.1, 0.9, 0.7])
        precondition(points[1]["x"]! - points[0]["x"]! == 24)
        precondition(items[3]["rotation"] as? Double == 90 && items[3]["dash"] as? String == "Dashed")
        precondition(items[5]["text"] as? String == "α = 2")
        for word in ["7 editable elements", "1 × image", "1 × diamond", "1 × rectangle (invalid bounds)",
                     "Ignored 1 deleted", "multi-point lines", "fill colour", "Original Excalidraw drawing"] {
            precondition(markdown.contains(word), word)
        }
        // A subsequent native import points back to this same validated Velin file.
        let linked = try VelinBoardLink.importBoard(from: boardURL, in: vault, beside: note)
        precondition(linked == boardLine)
        let before = try fm.contentsOfDirectory(at: boardURL.deletingLastPathComponent(), includingPropertiesForKeys: nil).count
        let invalid = vault.appendingPathComponent("Other.excalidraw")
        for fixture in [[item("image")], [item("freedraw", ["points": [["oops", 3]]])]] {
            _ = try write(fixture, to: invalid)
            do { _ = try VelinBoardLink.importBoard(from: invalid, in: vault, beside: note); fatalError("Expected rejection") }
            catch { precondition(error.localizedDescription.contains("no supported visible elements")) }
        }
        _ = try write(objects, to: invalid, version: 999)
        precondition((try? VelinBoardLink.importBoard(from: invalid, in: vault, beside: note)) == nil)
        let after = try fm.contentsOfDirectory(at: boardURL.deletingLastPathComponent(), includingPropertiesForKeys: nil).count
        precondition(before == after)
        print("Excalidraw fixture converted, verified Velin document, preserved source and unsupported elements, checked import reports, geometry, pressure, and failure cleanup.")
    }
}
