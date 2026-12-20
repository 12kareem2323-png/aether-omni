#if os(iOS)
import Foundation
import Testing
import UIKit
@testable import Aether

struct ConnectionTests {
    private func note(_ filename: String, _ text: String) -> PocketNote {
        PocketNote(url: URL(fileURLWithPath: "/examples/" + filename + ".md"), text: text,
                   modified: Date(timeIntervalSince1970: 1), byteCount: text.utf8.count)
    }

    @Test func realReferencesHaveDirectionAndIgnoreSyntaxExamples() {
        let source = note("a", "# Pivots\n[[CAFÉ#^p1|See diagram]] and ![[Load case]]\n")
        let other = [
            note("b", "# Cafe\u{301}\n[[pivots]]"),
            note("c", "# Load case\nOne direction"),
            note("d", "# Forces\nConsider [[pivots|a turn]]"),
            note("e", "---\nrelated: '[[Pivots]]'\n---\n# Worked examples\n~~~text\n[[Pivots]]\n~~~\n\u{60}[[Pivots]]\u{60}\n\\[[Pivots]]\n<!--\n[[Pivots]]\n-->"),
            note("f", "# Off device\n[[../../a.md]] [[example.org/a]]")
        ]
        let result = TopicCatalog(source: source.url, text: source.text, notes: other.map { ($0, TopicText($0.text)) }).list
        #expect(result.links.map(\.kind) == [.both, .outgoing, .incoming])
        #expect(result.links.map(\.canInsert) == [false, false, true])
        #expect(result.links.last?.markdown == "[[Forces]]")
        #expect(result.other.map(\.title) == ["Worked examples", "Off device"])
        #expect(result.ambiguous == 0)
    }

    @Test func duplicateAndUnsafeTitlesDoNotChooseAnArbitraryNote() {
        let page = note("a", "# Summary\n[[Work]]")
        let other = [note("b", "# Work"), note("c", "# WORK"), note("d", "# Lab|Report"), note("x", "# A#B")]
        let result = TopicCatalog(source: page.url, text: page.text, notes: other.map { ($0, TopicText($0.text)) }).list
        #expect(result.links.isEmpty && result.ambiguous == 1)
        #expect(result.other.allSatisfy { !$0.canInsert })
        #expect(TopicText.linkTitle("🏗 Beam forces") == "[[🏗 Beam forces]]")
    }

    @Test func longNotesUseTheRestOfThePageAndExcludeTrash() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PocketStore(folder: root.appending(path: "Notes"), support: root.appending(path: "Support"), role: .phone)
        let origin = try await store.create("# Moment arm")
        let tail = try await store.create("# Force\n" + String(repeating: "Example\n", count: 500) + "[[Moment arm]]")
        let removed = try await store.create("# Deleted experiment\n[[Moment arm]]")
        try await store.move(removed.id, toTrash: true)
        let notes = try await store.list()
        let book = try await TopicCatalog.read(source: origin.id, draft: origin.text, notes: notes, store: store)
        #expect(book.list.links.map(\.url) == [tail.id])
        #expect(book.list.other.isEmpty)
        #expect(book.list.missed == 0)
    }

    private func gravity() -> TopicCatalog {
        let current = note("a", "# Height\nRaising a load increases its gravitational potential energy even when it is stationary.")
        let related = note("b", "# Lifting a mass\nAn object stores more energy in the Earth's gravitational field when it is lifted higher.")
        let irrelevant = note("c", "# Revision\nThe novel changes narrator midway through the final chapter.")
        let privatePage = note("d", "---\nprivate: true\n---\n# My notes\nRaising a load increases its gravitational potential energy.")
        return TopicCatalog(source: current.id, text: current.text, notes: [related, irrelevant, privatePage].map { ($0, TopicText($0.text)) })
    }

    @Test func comparingSimilarLanguageDoesNotHideDifferences() {
        #expect(MatchEvidence(source: "Result −3 N.", destination: "Result 3 N.").caution != nil)
        #expect(MatchEvidence(source: "Allow 15 kW.", destination: "Allow 15 W.").caution != nil)
        #expect(MatchEvidence(source: "It does rotate.", destination: "It doesn’t rotate.").caution != nil)
        #expect(MatchEvidence(source: "Lifted by 5 N.", destination: "Force is 5N.").caution == nil)
        #expect(TopicText("---\nprivate: true\nThis unfinished page is private.").phrases.isEmpty)
        #expect(TopicText("# Title\nExample \u{60}hidden\u{60} fragments of code.").phrases.isEmpty)
    }

    @Test func fallbackHasNoFabricatedLinksAndKeepsPrivateTextOut() async throws {
        let book = gravity()
        let local = LocalTopics(resources: nil)
        #expect(book.samples.count == 2)
        #expect(TopicText("---\nai: off\n---\n# Title\nDo not use this text for suggestions.").phrases.isEmpty)
        let result = try await local.suggest(book)
        #expect(result.pages.isEmpty && result.unavailable)
        #expect(book.list.links.isEmpty)
        #expect(book.list.other.count == 3)
    }

    @Test(.enabled(if: Bundle.main.url(forResource: "MiniLM", withExtension: "mlmodelc", subdirectory: "TopicModel") != nil))
    func offlineModelFindsTheParaphraseAndCachesOnlyPassages() async throws {
        let book = gravity(), local = LocalTopics()
        let first = try await local.suggest(book, limit: 1)
        #expect(first.pages.map(\.title) == ["Lifting a mass"])
        #expect(first.checked == 1 && first.available == 2 && !first.unavailable)
        let second = try await local.suggest(book)
        #expect(second.pages.map(\.title) == ["Lifting a mass"])
        #expect(second.pages.first?.excerpt == "An object stores more energy in the Earth's gravitational field when it is lifted higher.")
        let pair = try #require(second.pages.first?.evidence)
        #expect(pair.destination == second.pages.first?.excerpt)
        #expect(pair.source == "Raising a load increases its gravitational potential energy even when it is stationary.")
        #expect(second.checked == 2 && second.available == 2)
        #expect(book.list.links.isEmpty)
        let count = await local.predictions
        #expect(count == 3)
        await local.unload()
        _ = try await local.suggest(book)
        #expect(await local.predictions == count)
        await local.unload(clear: true)
        _ = try await local.suggest(book)
        #expect(await local.predictions == 2 * count)
    }

    @Test @MainActor func insertLinkHandlesACommandACancelAndStaleSelection() throws {
        let tools = EditTools()
        let view = SketchTextView()
        tools.view = view
        view.text = "Ω\n/link"
        view.selectedRange = NSRange(location: view.text.utf16.count, length: 0)
        let line = try #require(CommandLine(in: view.text, at: view.selectedRange))
        #expect(line.exact == .link)
        tools.perform(.link, from: line)
        #expect(tools.linksVisible)
        tools.finishLinks(resume: true)
        #expect(view.markdown == "Ω\n/link")
        tools.perform(.link, from: line)
        view.text = "Changed in Files"
        tools.pendingLink = "[[New]]"
        tools.finishLinks(resume: true)
        #expect(view.markdown == "Changed in Files")
        view.text = "Ω\n/link"
        tools.perform(.link, from: line)
        tools.pendingLink = "[[New]]"
        tools.finishLinks(resume: true)
        #expect(view.markdown == "Ω\n[[New]]\n")
    }
}
#endif
