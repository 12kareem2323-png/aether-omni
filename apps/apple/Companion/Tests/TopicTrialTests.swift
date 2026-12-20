#if os(iOS)
import Darwin
import Foundation
import XCTest
@testable import Aether

/// The catalogue suggestions are discovery links. A note that mentions
/// a diode can be useful even when it doesn't contain its part number.
/// This never treats topic retrieval as an answer to a factual question.
final class TopicTrialTests: XCTestCase {
    struct Collection: Decodable {
        struct Document: Decodable { let id, text: String }
        struct Question: Decodable { let type, text, target: String }
        let documents: [Document]
        let queries: [Question]
    }

    struct Measurement: Codable {
        let dataset, kind, target, top: String
        let candidates: [String]
        let wallMS: Double
        let inferences: Int
        let peakHostRSS: Int
    }

    @MainActor func testStudySuggestionsUseExactSourceExcerpts() async throws {
        guard Bundle.main.url(forResource: "MiniLM", withExtension: "mlmodelc", subdirectory: "TopicModel") != nil
        else { throw XCTSkip("The optional sentence model is not staged.") }
        var rows: [Measurement] = []
        let index = LocalTopics()
        for name in ["study-cases", "study-holdout"] {
            let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "json"))
            let collection = try JSONDecoder().decode(Collection.self, from: Data(contentsOf: url))
            let pages = collection.documents.map { doc in
                let page = PocketNote(url: URL(fileURLWithPath: "/fixtures/" + doc.id + ".md"),
                                      text: "# " + doc.id + "\n\n" + doc.text, modified: .distantPast)
                return (page, TopicText(page.text))
            }
            let bank = Dictionary(uniqueKeysWithValues: collection.documents.map { ($0.id, $0.text) })
            for question in collection.queries where question.type != "keyword" {
                let input = "# Question\n\n" + question.text
                let before = await index.predictions
                let start = ProcessInfo.processInfo.systemUptime
                let shelf = TopicCatalog(source: URL(fileURLWithPath: "/fixtures/question.md"), text: input, notes: pages)
                let result = try await index.suggest(shelf)
                let elapsed = (ProcessInfo.processInfo.systemUptime - start) * 1000
                let count = await index.predictions
                XCTAssertFalse(result.unavailable)
                XCTAssertTrue(shelf.list.links.isEmpty)
                let names = result.pages.map(\.title)
                XCTAssertEqual(names.count, Set(names).count)
                for found in result.pages {
                    let evidence = try XCTUnwrap(found.evidence)
                    XCTAssertTrue(input.contains(evidence.source))
                    XCTAssertFalse(evidence.source.isEmpty)
                    XCTAssertEqual(evidence.destination, found.excerpt)
                    XCTAssertTrue(bank[found.title]?.contains(found.excerpt) == true)
                }
                var usage = rusage()
                getrusage(RUSAGE_SELF, &usage)
                rows.append(Measurement(dataset: name, kind: question.type, target: question.target,
                                        top: names.first ?? "", candidates: names, wallMS: elapsed,
                                        inferences: count - before, peakHostRSS: usage.ru_maxrss))
            }
        }
        let semantic = rows.filter { $0.kind == "meaning" }
        XCTAssertEqual(semantic.count, 36)
        XCTAssertTrue(semantic.contains { $0.top == $0.target })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let attachment = XCTAttachment(data: try encoder.encode(rows), uniformTypeIdentifier: "public.json")
        attachment.name = "Topic retrieval"
        attachment.lifetime = .keepAlways
        add(attachment)
        await index.unload(clear: true)
    }
}
#endif
