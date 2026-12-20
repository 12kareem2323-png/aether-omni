#if os(iOS)
import Foundation
import Testing
import UIKit
@testable import Aether

struct PageIndexTests {
    @Test func readingMatchesFollowVisibleCharactersAndWrap() throws {
        let source = "🌙\r\n\u{FFFC} Diagram\r\nCafe\u{301} near the river. Full width ＣＡＦＥ and Café."
        let first = try #require(ReadingMatch.first("cafe", in: source))
        #expect(first.counter == "1 of 3")
        #expect(first.range == (source as NSString).range(of: "Cafe\u{301}"))
        let last = try #require(first.moving(backwards: true, in: source))
        #expect(last.counter == "3 of 3")
        #expect(last.moving(backwards: false, in: source) == first)
        let centre = try #require(first.moving(backwards: false, in: source))
        #expect((source as NSString).substring(with: centre.range) == "ＣＡＦＥ")
        #expect(centre.moving(backwards: true, in: "") == nil)
        #expect(ReadingMatch.first("", in: source) == nil)
        #expect(ReadingMatch.first("missing", in: source) == nil)
        #expect(ReadingMatch.first("river", in: source)?.multiple == false)
    }

    @Test func commonMatchesRemainNavigableBeyondBoundedStorage() throws {
        let source = String(repeating: "x ", count: 2_000)
        let first = try #require(ReadingMatch.first("x", in: source))
        #expect(first.multiple && first.counter == nil)
        let last = try #require(first.moving(backwards: true, in: source))
        #expect(last.range.location == 3998)
        #expect(last.moving(backwards: false, in: source) == first)
        #expect(first.moving(backwards: false, in: source)?.range.location == 2)
    }

    @Test @MainActor func saveLoopTracksOnlyDurableBytesAndPreservesLaterEdits() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PocketStore(folder: root.appending(path: "Notes"), support: root.appending(path: "Private"), role: .phone)
        let note = try await store.create("Café\r\n")
        var receipts = [String]()
        var editAfterFirstSave: (() -> Void)?
        let draft = Draft(note, store: store) { saved in
            receipts.append(saved.text)
            if receipts.count == 1 { editAfterFirstSave?() }
        }
        editAfterFirstSave = { [weak draft] in draft?.edit("Final 📝\n") }
        #expect(!draft.dirty)
        draft.edit("Cafe\u{301}\r\n")
        #expect(draft.dirty)
        draft.edit(note.text)
        #expect(!draft.dirty)
        draft.edit("Draft one")
        #expect(await draft.save())
        #expect(receipts == ["Draft one", "Final 📝\n"])
        #expect(!draft.dirty)
        #expect(try await store.open(note.url).text == "Final 📝\n")
        _ = try await store.update(draft.base, text: "Changed outside Aether")
        draft.edit("Conflict draft")
        #expect(!(await draft.save()))
        #expect(draft.dirty && draft.error != nil)
        let copied = draft.revision
        draft.edit("Still typing")
        #expect(!draft.discardAfterCopy(of: copied))
        #expect(draft.dirty && draft.text == "Still typing")
        #expect(try await store.open(note.url).text == "Changed outside Aether")
        _ = try await store.create(draft.text)
        #expect(draft.discardAfterCopy(of: draft.revision))
        #expect(!draft.dirty && draft.error == nil)
    }

    @Test func taskFilterRunsBeforePagination() {
        let source = String(repeating: "- [ ] Check materials\n", count: 175) +
            "\n~~~\n- [ ] Café sample\n~~~\n- [x] Café sketch 🧰\n- [ ] Cafe second\n"
        let hits = NoteSyntax.taskLines(in: source, limit: 1, matching: "  CAFE ")
        #expect(hits.count == 1)
        #expect(hits.first?.label == "Café sketch 🧰")
        #expect(hits.first?.done == true)
        #expect(NoteSyntax.taskLines(in: source, matching: "cafe").count == 2)
        #expect(NoteSyntax.taskLines(in: source, limit: 5).count == 5)
    }

    @Test func filtersUseTheFullPageButIgnoreCodeExamples() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PocketStore(folder: root.appending(path: "Pages"), support: root.appending(path: "State"), role: .phone)
        let diagram = SketchRef(id: UUID()).markdown
        let material = "\(diagram)\n[[Moment arm]]\n- [ ] Check equilibrium\n"
        let saved = try await store.create("# Beam\n\n" + String(repeating: "x", count: 2200) + "\n" + material)
        _ = try await store.create("# Examples\n\n" + "\u{60}\u{60}\u{60}md\n" + material + "\u{60}\u{60}\u{60}\n- [x] Done\n")
        let entries = try await store.list()
        for budget in [0, 4096] {
            let index = PageIndex(store: store, budget: budget)
            for selection in [ContentScope.open, .links, .drawings] {
                let filtered = try await index.search(entries, deleted: false, onlyTasks: false, query: "", scope: selection)
                #expect(filtered.rows.map(\.id) == [saved.url])
                let combined = try await index.search(entries, deleted: false, onlyTasks: false, query: "equilibrium",
                                                      scope: selection)
                #expect(combined.rows.map(\.id) == [saved.url])
                let excluded = try await index.search(entries, deleted: false, onlyTasks: false, query: "Examples",
                                                      scope: selection)
                #expect(excluded.rows.isEmpty)
            }
        }
    }

    @Test func matchesBeyondPreviewAndUsesTitleFirst() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PocketStore(folder: root.appending(path: "Pages"), support: root.appending(path: "State"), role: .phone)
        let body = String(repeating: "x", count: 1535) + "🧲\n\n- [ ] Revise the café example 🛠️\n"
        let first = try await store.create(body)
        let title = try await store.create("# Café de Paris\n\nLocations")
        let entries = try await store.list()
        #expect(entries.count == 2)
        for budget in [0, 6 * 1024 * 1024] {
            let index = PageIndex(store: store, budget: budget)
            let results = try await index.search(entries, deleted: false, onlyTasks: false, query: " CAFE ")
            #expect(results.rows.map(\.id) == [title.url, first.url])
            #expect(results.matches[first.url]?.excerpt.contains("🧲") == true)
            #expect(results.tasks[first.url]?.next == "Revise the café example 🛠️")
            let tasks = try await index.search(entries, deleted: false, onlyTasks: true, query: "")
            #expect(tasks.rows.map(\.id) == [first.url])
            let notAHit = try await index.search(entries, deleted: false, onlyTasks: false,
                                                 query: String(repeating: "x", count: 512) + "bad")
            #expect(notAHit.rows.isEmpty)
        }
        #expect(try await store.open(first.url).text == body)
    }

    @Test func searchReflectsSavedEditedAndRestoredPages() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PocketStore(folder: root.appending(path: "Notes"), support: root.appending(path: "State"), role: .phone)
        let index = PageIndex(store: store)
        let head = String(repeating: "Support reaction\n", count: 120)
        let file = try await store.create(head + "- [ ] Obtain the mass")
        let result = try await index.search(store.list(), deleted: false, onlyTasks: true, query: "mass")
        #expect(result.tasks[file.id]?.completed == 0)
        let revised = try await store.update(file, text: head + "- [X] Verify the force value")
        let current = try await index.search(store.list(), deleted: false, onlyTasks: true, query: "mass")
        #expect(current.rows.isEmpty)
        #expect(current.tasks[file.id]?.finished == true)
        try await store.move(file.id, toTrash: true)
        let deleted = try await index.search(store.list(deleted: true), deleted: true, onlyTasks: false, query: "force")
        let stored = try #require(deleted.rows.first)
        try await store.move(stored.id, toTrash: false)
        let recovered = try await index.search(store.list(), deleted: false, onlyTasks: false, query: "force")
        #expect(recovered.rows.map(\.id) == [revised.id])
    }

    @Test func fencedExamplesAndPropertiesStayOutOfTasks() throws {
        let source = "---\r\n- [ ] Metadata\r\n---\r\n# Force ⚙️\r\n" +
            "~~~text\r\n- [ ] Example\r\n~~~~\r\n" +
            "* [X]  Volt ⚡\r\n  01) [ ] Lab ✓\r\n- [ ]\r\n" +
            "\u{60}\u{60}\u{60}\n- [x] code"
        let items = NoteSyntax.taskLines(in: source)
        #expect(items.map(\.label) == ["Volt ⚡", "Lab ✓", "Untitled task"])
        #expect(items.map(\.done) == [true, false, false])
        #expect(items.map { (source as NSString).substring(with: $0.marker) } == ["X", " ", " "])
        #expect(TaskDigest(source).completed == 1)
        #expect(NoteSyntax.taskLines(in: source, limit: 2).count == 2)
        #expect(NoteSyntax.taskLines(in: source, limit: 0).isEmpty)
    }

    @Test func commandAndReturnRulesPreserveBoundaries() throws {
        func end(_ text: String) -> NSRange { NSRange(location: text.utf16.count, length: 0) }
        func list(_ text: String) -> TextChange? { WritingRules.nextListItem(in: text, at: end(text)) }
        let title = "# Résistance 🧑🏽‍🔧\r\n"
        let page = title + "/whiteboard"
        let line = try #require(CommandLine(in: page, at: end(page)))
        #expect(line.exact == .whiteboard)
        #expect(line.range.location == title.utf16.count)
        #expect(!line.stillPresent(in: page + "abc"))
        #expect(CommandLine(in: "/ta", at: end("/ta"))?.matches == [.task])
        let menu = try #require(CommandLine(in: "/", at: end("/")))
        #expect(menu.matches == [.whiteboard, .task, .heading, .list, .numbered,
                                 .quote, .date, .divider, .link])
        #expect(CommandLine(in: "/li", at: end("/li"))?.matches == [.list, .link])
        #expect(CommandLine(in: "/link", at: end("/link"))?.exact == .link)
        for s in ["https://example.org/whiteboard", "2 / 3", "~~~\n/task", "x/task", "/missing"] {
            #expect(CommandLine(in: s, at: end(s)) == nil)
        }
        #expect(list(title + "  09) [x] Δ")?.content == "\r\n  10) [ ] ")
        #expect(list("- [X] First")?.content == "\n- [ ] ")
        #expect(list("+ Hello!")?.content == "\n+ ")
        #expect(list("8. Example")?.content == "\n9. ")
        #expect(list("- [ ] ") == TextChange(range: NSRange(location: 0, length: 6), content: ""))
        #expect(list("~~~\n- [ ] a") == nil)
        #expect(list("- - -") == nil)
        #expect(WritingRules.nextListItem(in: "- Test", at: .init(location: 3, length: 0)) == nil)
        #expect(WritingRules.nextListItem(in: "- Test", at: .init(location: 4, length: 2)) == nil)
    }

    @MainActor @Test func editingTheChecklistAfterADrawingDoesNotDamageTextOrSketch() throws {
        let view = SketchTextView(frame: .zero, textContainer: nil)
        let start = "A diagram ✍️\n"
        view.text = start + "/whiteboard"
        let line = try #require(CommandLine(in: view.text, at: NSRange(location: view.textStorage.length, length: 0)))
        let sketch = SketchRef(id: UUID())
        view.addDrawing(sketch, replacing: line)
        #expect(view.markdown == start + sketch.markdown + "\n\n")
        let task = "- [ ] Check λ"
        view.change(TextChange(range: view.selectedRange, content: task), name: "Type below")
        let item = try #require(NoteSyntax.taskLines(in: view.text).first)
        #expect(view.toggle(item))
        #expect(!view.toggle(item))
        #expect(view.markdown == start + sketch.markdown + "\n\n- [x] Check λ")
        let stale = try #require(NoteSyntax.taskLines(in: view.text).first)
        view.textStorage.append(NSAttributedString(string: " again"))
        #expect(!view.toggle(stale))
        #expect(view.markdown.hasSuffix("- [x] Check λ again"))
        #expect(SketchProjection.entries(in: view.textStorage).count == 1)
    }
}
#endif
