#if canImport(AppIntentsTesting)
import AppIntentsTesting
import XCTest

@available(iOS 27.0, *)
final class SiriTests: XCTestCase {
    @MainActor func testSystemIntentDiscoveryAndCapture() async throws {
        // Use the same bundle for the test window and every dispatched intent.
        // A simulator can also have a normal Aether and a Watch pairing fixture installed.
        let host = try XCTUnwrap(Bundle(for: Self.self)
            .object(forInfoDictionaryKey: "AetherIntentHostIdentifier") as? String)
        guard !host.isEmpty, !host.contains("$(") else {
            return XCTFail("Missing the Aether intent test host")
        }
        let app = XCUIApplication(bundleIdentifier: host)
        app.launchArguments = ["-AetherUIFixture"]
        app.launch()
        guard app.buttons["library.new"].waitForExistence(timeout: 20) else {
            return XCTFail("The capture fixture is unavailable")
        }
        let definitions = IntentDefinitions(bundleIdentifier: host)
        let note = definitions.intents["CaptureNoteIntent"].makeIntent(words: "Check the lab diagram")
        let task = definitions.intents["CaptureTaskIntent"].makeIntent(words: "Pack a ruler")
        let queued = definitions.intents["QueueTaskIntent"].makeIntent(words: "Review the load case")
        // The system index may be catching up with a fresh simulator install.
        // Retry only the explicit pre-dispatch “not present” lookup error.
        // Never re-run an action on a timeout or an uncertain save.
        for attempt in 0...6 {
            do {
                _ = try await note.run()
                break
            } catch let failure as NSError where
                    failure.domain == "AppIntentsServicesMetadataErrorDomain" && failure.code == 400 &&
                    failure.localizedDescription.contains("\(host) is not present") && attempt < 6 {
                try await Task.sleep(for: .seconds(2))
            }
        }
        _ = try await task.run()
        _ = try await queued.run()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Check the lab diagram'"))
            .firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pack a ruler'"))
            .firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Check the lab diagram'")).count, 1)
        let review = app.buttons["library.review"]
        guard review.waitForExistence(timeout: 10) else { return XCTFail("Missing the drafts queue") }
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Review the load case'")).firstMatch.exists)
        review.tap()
        XCTAssertTrue(app.staticTexts["Review the load case"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["draft.approve"].isEnabled)
    }
}
#endif
