import Foundation

@main
enum VelinBoardLinkCheck {
    static func main() throws {
        let vault = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("AetherBoardTest-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: vault) }
        let note = vault.appendingPathComponent("Drawing notes.md")
        try Data("Notes".utf8).write(to: note)
        let a = try VelinBoardLink.create(in: vault, beside: note)
        let b = try VelinBoardLink.create(in: vault, beside: note)
        precondition(a != b)
        let url = VelinBoardLink.resolve(a, in: vault, beside: note)!
        precondition(VelinBoardLink.resolve(b, in: vault, beside: note) != nil)
        let retained = try VelinBoardLink.importBoard(from: url, in: vault, beside: note)
        precondition(retained == a)
        let outside = vault.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".engboard")
        try FileManager.default.copyItem(at: url, to: outside)
        defer { try? FileManager.default.removeItem(at: outside) }
        let imported = try VelinBoardLink.importBoard(from: outside, in: vault, beside: note)
        let copied = VelinBoardLink.resolve(imported, in: vault, beside: note)!
        precondition(copied != outside && copied != url)
        let sourceBytes = try Data(contentsOf: outside)
        let copyBytes = try Data(contentsOf: copied)
        precondition(sourceBytes == copyBytes)
        let escape = "[Whiteboard](<../" + outside.lastPathComponent + ">)"
        precondition(VelinBoardLink.resolve(escape, in: vault, beside: note) == nil)
        let aliasName = "VelinAlias-" + UUID().uuidString
        let roots = ["/private/tmp/", "/tmp/"].map { URL(fileURLWithPath: $0 + aliasName, isDirectory: true) }
        try FileManager.default.createDirectory(at: roots[0], withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: roots[0]) }
        let aliasNotes = roots.map { $0.appendingPathComponent("Note.md") }
        try Data("Notes".utf8).write(to: aliasNotes[0])
        for root in roots {
            for sourceNote in aliasNotes {
                let markup = try VelinBoardLink.create(in: root, beside: sourceNote)
                precondition(markup.hasPrefix("[Whiteboard](<_assets/Whiteboards/"), markup)
                let boardURL = VelinBoardLink.resolve(markup, in: root, beside: sourceNote)!
                let reused = try VelinBoardLink.importBoard(from: boardURL, in: root, beside: sourceNote)
                precondition(reused == markup)
            }
        }
        let trap = roots[0].appendingPathComponent("Outside", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: trap, withDestinationURL: vault)
        do {
            _ = try VelinBoardLink.create(in: roots[1], beside: trap.appendingPathComponent("Drawing notes.md"))
            preconditionFailure("Created a board outside the vault via an alias")
        } catch { }
        print("Darwin /tmp and /private/tmp vault create, resolve, and reuse passed.")
        print("Two inserts, vault links, portable external import and path confinement passed.")
    }
}
