import Foundation
import SwiftUI
import VelinLinked

@main struct StudioCheck {
    @MainActor static func main() throws {
        // The reading column should never overflow its scroll view or jump
        // backwards as a window grows, including around the 200 pt boundary.
        for limit: CGFloat? in [nil, 700, 812] {
            var previous: CGFloat = 0
            var changes = 0
            for pt in 0...2500 {
                let available = CGFloat(pt)
                let width = ReadingMeasure.column(available: available, maximum: limit)
                precondition(width.isFinite && width >= previous && width <= available)
                if let limit { precondition(width <= limit) }
                if available >= 268 && limit == nil {
                    precondition((26...42).contains((available - width) / 2))
                    if previous != width { changes += 1 }
                }
                previous = width
            }
            if limit == nil { precondition((130...145).contains(changes)) }
        }
        precondition(ReadingMeasure.column(available: .infinity, maximum: 740) == 740)
        precondition(ReadingMeasure.column(available: .nan, maximum: nil) == 0)
        for (width, expected): (CGFloat, CGFloat) in [(609,0), (610,170), (653,170), (654,194), (703,194), (704,214)] {
            precondition(NotebookColumn.width(at: width) == expected)
        }
        for pt in 400...1620 {
            let size = CGSize(width: pt, height: 380)
            let idle = DeskPanels(size, tools: false, browsing: false)
            let open = DeskPanels(size, tools: true, browsing: true)
            precondition(idle.dockTools == (pt >= 744))
            precondition((open.browserWidth == nil) == (pt < 640))
            precondition((idle.browserWidth == nil) == (open.browserWidth == nil))
            precondition(open.popoverHeight == (pt < 744 ? 300 : 420))
            if let width = open.browserWidth { precondition((320...540).contains(width)) }
        }
        let fm = FileManager.default
        let id = UUID().uuidString
        let vault = NoteFiles.canonical(fm.temporaryDirectory).appendingPathComponent(id, isDirectory: true)
        let folder = vault.appendingPathComponent("Beam tests", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let settings = UserDefaults(suiteName: id)!
        defer {
            try? fm.removeItem(at: vault)
            settings.removePersistentDomain(forName: id)
        }
        var style = VaultStyle.load(for: vault, defaults: settings)
        precondition(style.theme == .blueHour)
        precondition(WorkspaceTheme.style.scheme(for: .blueHour) == .dark)
        precondition(WorkspaceTheme.style.scheme(for: .stickerBook) == .light)
        precondition(WorkspaceTheme.system.scheme(for: .stickerBook) == nil)
        precondition(WorkspaceTheme.dark.scheme(for: .stickerBook) == .dark)
        for theme in NoteTheme.allCases {
            style.choose(theme)
            style.save(for: vault, defaults: settings)
            precondition(style == VaultStyle.load(for: vault, defaults: settings))
        }
        let name = "original"
        let old = try NoteFiles.create(vault, in: folder, name: name, text: "Preserve me.\n")
        var urls = Set<URL>()
        for step in BeamBalance.steps {
            let beam = BeamBalance(step)
            precondition(beam.left + beam.right == 120 && beam.right * 20 == 120 * step)
            let note = try VelinBoardLink.practiceNote(in: vault, folder: folder, dark: step.isMultiple(of: 2), beam: beam)
            let contents = try String(contentsOf: note, encoding: .utf8)
            let reference = contents.components(separatedBy: "\n").first { $0.hasPrefix("[Whiteboard]") }!
            let file = VelinBoardLink.resolve(reference, in: vault, beside: note)!
            precondition(urls.insert(file).inserted)
            let data = try VelinLinked.validatedBytes(at: file)
            let board = try JSONSerialization.jsonObject(with: data) as! [String: Any]
            let elements = board["elements"] as! [[String: Any]]
            let arrows = elements.filter { $0["kind"] as? String == "arrow" }
            precondition(arrows.count == 3 && elements.allSatisfy { $0["locked"] as? Bool == false })
            let marks = elements.compactMap { $0["text"] as? String }
            precondition(marks.contains("\(beam.left) N") && marks.contains("\(beam.right) N"))
            for (arrow, position) in zip(arrows, [200 + step * 40, 200, 1000]) {
                let points = arrow["points"] as! [[String: Any]]
                precondition(points.count == 2 && points.allSatisfy { $0["x"] as? Int == position })
            }
            let entry = NoteFiles.describe(note, modified: Date())
            precondition(LibraryBrowser.Filter.drawings.includes(entry, pins: []))
            precondition(entry.tasks.total == 2 && entry.tasks.done == 0)
            precondition(contents.contains("\(beam.moment) N·m"))
        }
        let marker = "![Sketch](_assets/sketch-\(UUID().uuidString).png)"
        let quoted = "~~~markdown\n[Whiteboard](<diagram.engboard>)\n\(marker)\n~~~\n"
        let example = try NoteFiles.create(vault, in: folder, name: "Example", text: quoted)
        let sketch = try NoteFiles.create(vault, in: folder, name: "From iPad", text: marker)
        precondition(!NoteFiles.describe(example, modified: Date()).hasDrawing)
        precondition(NoteFiles.describe(sketch, modified: Date()).hasDrawing)
        let intact = try String(contentsOf: old, encoding: .utf8)
        precondition(intact == "Preserve me.\n")
        print("Verified \(NoteTheme.allCases.count) saved styles, 17 beam lessons, Velin geometry, drawing filters and untouched original.")
    }
}
