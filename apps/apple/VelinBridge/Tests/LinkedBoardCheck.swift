import Foundation

@main
enum LinkedBoardCheck {
    static func main() throws {
        let temp = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("VelinLinkedCheck-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: temp) }
        let url = temp.appendingPathComponent("Test.engboard")
        try VelinLinked.create(at: url, title: "Synthetic drawing")
        let seed = try LinkedBoardFile.read(url)
        var extra = try JSONSerialization.jsonObject(with: seed) as! [String: Any]
        extra["customData"] = ["label": "portable"]
        try JSONSerialization.data(withJSONObject: extra).write(to: url)
        let base = try LinkedBoardFile.read(url)
        var a = try BoardFile.decode(base)
        var b = a
        let first = DrawingElement(kind: .stroke, points: [InkPoint(x: 13, y: 21)])
        let second = DrawingElement(kind: .line, points: [InkPoint(x: 55, y: 30), InkPoint(x: 200, y: 44)])
        a.elements.append(first)
        b.elements.append(second)
        let (_, earlier) = try LinkedBoardFile.save(a, base: base, to: url)
        let (combined, bytes) = try LinkedBoardFile.save(b, base: base, to: url)
        precondition(combined.elements.map(\.id) == [first.id, second.id], "Concurrent appends")
        let metadata = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
        precondition((metadata["customData"] as? [String: String])?["label"] == "portable")

        var stale = a
        stale.elements.removeAll()
        do {
            _ = try LinkedBoardFile.save(stale, base: earlier, to: url)
            preconditionFailure("Overwrote a concurrent edit")
        } catch LinkedBoardFailure.conflict { }
        let preserved = try LinkedBoardFile.read(url)
        precondition(preserved == bytes)
        let recovered = try BoardFile.decode(LinkedBoardFile.recovery(stale, base: earlier))
        precondition(recovered.elements.isEmpty)

        let alias = temp.appendingPathComponent("Alias.engboard")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: url)
        do {
            _ = try LinkedBoardFile.read(alias)
            preconditionFailure("Followed a board symlink")
        } catch LinkedBoardFailure.unsafe { }

        // Follow the same decode/edit/merge/write path used by both editors after conversion.
        let sceneFile = temp.appendingPathComponent("Scene.excalidraw")
        let sceneJSON = #"{"type":"excalidraw","version":2,"elements":[{"type":"rectangle","x":80,"y":40,"width":100,"height":60}]}"#
        let sceneData = Data(sceneJSON.utf8)
        try sceneData.write(to: sceneFile)
        let imported = try VelinLinked.readExcalidraw(at: sceneFile)
        let convertedFile = temp.appendingPathComponent("Converted.engboard")
        try imported.board.write(to: convertedFile)
        var edited = try BoardFile.decode(imported.board)
        let convertedRect = edited.elements[0]
        edited.elements.append(first)
        _ = try LinkedBoardFile.save(edited, base: imported.board, to: convertedFile)
        let reopened = try BoardFile.read(from: convertedFile)
        precondition(reopened.elements == [convertedRect, first])
        let originalSource = try Data(contentsOf: sceneFile)
        precondition(originalSource == sceneData && reopened.notes == imported.report)

        var future = combined
        future.version = 9
        try JSONEncoder().encode(future).write(to: url)
        do {
            _ = try VelinLinked.validatedBytes(at: url)
            preconditionFailure("Accepted an unsupported version")
        } catch BoardFileError.unsupportedVersion { }
        print("Velin linked-board save, merge, conflict recovery, metadata, symlink, version and imported-scene native edit round-trip checks passed.")
    }
}
