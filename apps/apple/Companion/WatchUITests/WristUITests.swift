import XCTest

final class WristUITests: XCTestCase {
    #if AETHER_PAIR_TEST && DEBUG && targetEnvironment(simulator)
    @MainActor func testReviewFromPhone() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let draft = app.descendants(matching: .any).matching(identifier: "watch.draft").firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 75), app.debugDescription)
        XCTAssertTrue(draft.label.contains("Review beam reactions"))
        draft.tap()
        let approve = app.buttons["watch.approve"]
        XCTAssertTrue(approve.waitForExistence(timeout: 12))
        let screen = XCTAttachment(screenshot: app.screenshot())
        screen.name = "Review on the wrist"
        screen.lifetime = .keepAlways
        add(screen)
        approve.tap()
        XCTAssertTrue(draft.waitForNonExistence(timeout: 30))
        XCTAssertTrue(app.buttons["watch.note"].waitForExistence(timeout: 15))
        // Keep the foreground channel alive until we have the phone's receipt.
        let sync = app.buttons["watch.sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 10))
        let acknowledged = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == 'Connected' OR label == 'Sync now'"),
            object: sync
        )
        XCTAssertEqual(XCTWaiter.wait(for: [acknowledged], timeout: 40), .completed, app.debugDescription)
    }
    #endif

    #if DEBUG && targetEnvironment(simulator)
    @MainActor func testConfirmationOnlyAfterSaving() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AetherUIFixture", "-AetherWristPrefill"]
        app.launch()
        let feedback = app.descendants(matching: .any).matching(identifier: "watch.confirmation").firstMatch
        XCTAssertTrue(app.buttons["watch.note"].waitForExistence(timeout: 24))
        XCTAssertFalse(feedback.exists)
        app.buttons["watch.note"].tap()
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 8))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.buttons["watch.task"].waitForExistence(timeout: 8))
        XCTAssertFalse(feedback.exists)
        for (id, label) in [("watch.note", "Note saved"), ("watch.task", "Task saved")] {
            app.buttons[id].tap()
            let save = app.buttons["watch.save"]
            XCTAssertTrue(save.waitForExistence(timeout: 8))
            XCTAssertTrue(save.isEnabled)
            save.tap()
            XCTAssertTrue(feedback.wait(for: \.label, toEqual: label, timeout: 10), app.debugDescription)
            let screen = XCTAttachment(screenshot: app.screenshot())
            screen.name = label
            screen.lifetime = .keepAlways
            add(screen)
        }
    }
    #endif

    @MainActor func testWristControls() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AetherUIFixture"]
        app.launch()
        for id in ["watch.note", "watch.task"] {
            let action = app.buttons[id]
            XCTAssertTrue(action.waitForExistence(timeout: 24))
            action.tap()
            let save = app.buttons["watch.save"]
            XCTAssertTrue(save.waitForExistence(timeout: 6))
            XCTAssertFalse(save.isEnabled)
            let screen = XCTAttachment(screenshot: app.screenshot())
            screen.name = id
            screen.lifetime = .keepAlways
            add(screen)
            app.buttons["Cancel"].firstMatch.tap()
        }
    }
}
