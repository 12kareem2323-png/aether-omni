import XCTest

/// Uses an isolated folder and suppresses connectivity. A simulator run never
/// adds examples to a real notebook or approves a user's pending draft.
final class NotebookUITests: XCTestCase {
    @MainActor private func launch(_ extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AetherUIFixture", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        return app
    }

    @MainActor private func tap(_ element: XCUIElement, wait: TimeInterval = 12,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: wait), "Missing \(element)", file: file, line: line)
        element.tap()
    }

    @MainActor private func button(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.buttons.matching(identifier: identifier).firstMatch
    }

    @MainActor private func evidence(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.lifetime = .keepAlways
        attachment.name = name
        add(attachment)
    }

    @MainActor func testWritingAndRecoverableDelete() throws {
        let app = launch()
        tap(button(app, "library.new"), wait: 30)
        let editor = app.textViews["editor.text"]
        tap(editor)
        editor.typeText("Beam deflection\nCheck the support positions.")
        tap(button(app, "editor.check"))
        XCTAssertTrue((editor.value as? String)?.contains("- [ ] Check the support positions.") == true)
        if button(app, "editor.done").exists { tap(button(app, "editor.done")) }
        evidence("Writing")
        tap(button(app, "editor.menu"))
        tap(app.buttons["Delete"].firstMatch)
        tap(app.buttons["Move to Deleted"].firstMatch)
        tap(app.segmentedControls.buttons["Deleted"].firstMatch)
        tap(button(app, "library.restore"))
        let row = app.buttons.containing(NSPredicate(format: "label CONTAINS 'Beam deflection'")).firstMatch
        let matching = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Beam deflection'")).firstMatch
        tap(matching.exists ? matching : row)
        XCTAssertTrue(editor.waitForExistence(timeout: 8))
        XCTAssertEqual(editor.value as? String, "Beam deflection\n- [ ] Check the support positions.")
    }

    @MainActor func testReviewTaskAndComplete() throws {
        let app = launch()
        tap(button(app, "library.capture"), wait: 30)
        let capture = app.descendants(matching: .any).matching(identifier: "quick.words").firstMatch
        tap(capture)
        capture.typeText("Read section four")
        tap(button(app, "quick.review"))
        let send = button(app, "quick.save")
        XCTAssertTrue(send.wait(for: \.label, toEqual: "Queue", timeout: 6), app.debugDescription)
        evidence("Capture for review")
        tap(send)
        tap(button(app, "library.review"))
        XCTAssertTrue(button(app, "draft.approve").wait(for: \.isHittable, toEqual: true, timeout: 6))
        evidence("Review")
        tap(button(app, "draft.approve"))
        tap(app.segmentedControls.buttons["Tasks"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Read section four'")).firstMatch)
        tap(button(app, "editor.toggle"))
        let editor = app.textViews["editor.text"]
        let done = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '- [x] '"), object: editor)
        XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 8), .completed)
        evidence("Task")
    }

    @MainActor func testDraftFromEmptyReviewRequiresApproval() throws {
        let app = launch()
        tap(button(app, "library.menu"), wait: 30)
        tap(button(app, "library.menu.review"))
        tap(button(app, "draft.new"))
        let input = app.descendants(matching: .any).matching(identifier: "quick.words").firstMatch
        tap(input)
        input.typeText("Check the beam deflection")
        let queue = button(app, "quick.save")
        XCTAssertEqual(queue.label, "Queue")
        XCTAssertFalse(button(app, "quick.direct").exists)
        tap(queue)
        let approve = button(app, "draft.approve")
        XCTAssertTrue(approve.wait(for: \.isHittable, toEqual: true, timeout: 12))
        evidence("Review a new draft")
        tap(app.buttons["Done"].firstMatch)
        let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Check the beam deflection'"))
        let review = button(app, "library.review")
        XCTAssertTrue(review.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertEqual(saved.count, 0)
        tap(review)
        tap(approve)
        XCTAssertTrue(saved.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(saved.count, 1)
        XCTAssertTrue(review.waitForNonExistence(timeout: 8))
    }

    @MainActor func testSaveNowAndWithdrawStaySeparate() throws {
        let app = launch()
        tap(button(app, "library.capture"), wait: 30)
        let input = app.descendants(matching: .any).matching(identifier: "quick.words").firstMatch
        tap(input)
        input.typeText("Inspect the drawing")
        tap(button(app, "quick.review"))
        tap(button(app, "quick.direct"))
        let save = button(app, "quick.save")
        XCTAssertTrue(save.wait(for: \.label, toEqual: "Save", timeout: 6))
        tap(save)
        let saved = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Inspect the drawing'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 10))
        XCTAssertFalse(button(app, "library.review").exists)
        tap(button(app, "library.capture"))
        tap(input)
        input.typeText("Remove this draft")
        tap(button(app, "quick.review"))
        tap(save)
        tap(button(app, "library.review"))
        tap(button(app, "draft.withdraw"))
        tap(app.buttons["Withdraw draft"].firstMatch)
        XCTAssertTrue(button(app, "library.review").waitForNonExistence(timeout: 8))
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Remove this draft'")).firstMatch.exists)
    }

    @MainActor func testSketchAndContinueWriting() throws {
        let app = launch()
        tap(button(app, "library.new"), wait: 30)
        let editor = app.textViews["editor.text"]
        tap(editor)
        editor.typeText("Sketch of the beam")
        tap(button(app, "editor.sketch"))
        let area = app.descendants(matching: .any).matching(identifier: "sketch.canvas").firstMatch
        XCTAssertTrue(area.waitForExistence(timeout: 10))
        let start = area.coordinate(withNormalizedOffset: .init(dx: 0.19, dy: 0.38))
        let end = area.coordinate(withNormalizedOffset: .init(dx: 0.78, dy: 0.59))
        start.press(forDuration: 0.1, thenDragTo: end)
        let insert = button(app, "sketch.insert")
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        evidence("Drawing")
        tap(insert)
        XCTAssertTrue(insert.waitForNonExistence(timeout: 15))
        // The editor resumes in the sheet's onDismiss, after the button disappears.
        tap(button(app, "editor.done"))
        XCTAssertTrue(button(app, "sketch.view").waitForExistence(timeout: 10))
        let shown = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(shown.hasPrefix("Sketch of the beam"))
        XCTAssertFalse(shown.contains("_assets/"))
        evidence("Inline preview")
        editor.coordinate(withNormalizedOffset: .init(dx: 0.10, dy: 0.84)).tap()
        editor.typeText("Load acts downwards.")
        XCTAssertTrue((editor.value as? String)?.hasSuffix("Load acts downwards.") == true)
        XCTAssertFalse((editor.value as? String)?.contains("_assets/") == true)
        evidence("Sketch and text")
        tap(button(app, "editor.done"))
        XCTAssertTrue(button(app, "sketch.view").waitForExistence(timeout: 10))
        tap(button(app, "editor.menu"))
        tap(app.buttons["Duplicate"].firstMatch)
        XCTAssertTrue(button(app, "sketch.view").waitForExistence(timeout: 10))
        let copy = try XCTUnwrap(app.textViews["editor.text"].value as? String)
        XCTAssertTrue(copy.hasPrefix("Sketch of the beam"))
        XCTAssertTrue(copy.hasSuffix("Load acts downwards."))
        XCTAssertFalse(copy.contains("_assets/"))
        evidence("Reopened sketch")
    }
}

extension NotebookUITests {
    @MainActor func testQuickClassAndTasksWithinNote() throws {
        let app = launch(["-aether.mobile.appearance", "Dark"])
        let card = button(app, "library.class")
        XCTAssertTrue(card.waitForExistence(timeout: 30))
        evidence("Aether library at night")
        tap(card)
        let field = app.textFields["class.subject"]
        tap(field)
        field.typeText("Forces and moments")
        evidence("Start a class")
        tap(button(app, "class.start"))
        let editor = app.textViews["editor.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 15))
        XCTAssertTrue(button(app, "editor.done").waitForExistence(timeout: 8))
        editor.typeText("Take moments about the pivot.")
        let before = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(before.contains("## Key ideas\n\nTake moments about the pivot."), before)
        XCTAssertTrue(before.hasPrefix("# Forces and moments"))
        XCTAssertTrue(before.contains("\n## Questions\n"))
        tap(button(app, "editor.done"))
        evidence("Notes for class")
        tap(button(app, "editor.tasks"))
        let toggle = button(app, "editor.task.toggle")
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        XCTAssertEqual(toggle.label, "Review these notes")
        let meter = app.descendants(matching: .any).matching(identifier: "editor.tasks.progress")
        XCTAssertTrue(meter.matching(NSPredicate(format: "value == %@", "0 of 1 complete"))
            .firstMatch.waitForExistence(timeout: 6))
        tap(toggle)
        XCTAssertTrue(meter.matching(NSPredicate(format: "value == %@", "1 of 1 complete"))
            .firstMatch.waitForExistence(timeout: 6))
        XCTAssertEqual(toggle.value as? String, "Completed")
        evidence("Class review")
        tap(button(app, "editor.tasks.done"))
        XCTAssertTrue((editor.value as? String)?.contains("- [x] Review these notes") == true)
    }

    @MainActor func testWritingCommandsAndContinuedList() throws {
        let app = launch()
        tap(button(app, "library.new"), wait: 30)
        let editor = app.textViews["editor.text"]
        tap(editor)
        editor.typeText("Workshop planning\n/ta")
        tap(button(app, "editor.command.task"))
        editor.typeText("Check drawings\nOrder material\n\n/quote\nMake a jig")
        let text = try XCTUnwrap(editor.value as? String)
        XCTAssertEqual(text, "Workshop planning\n- [ ] Check drawings\n- [ ] Order material\n> Make a jig")
        tap(button(app, "editor.done"))
        tap(button(app, "editor.tasks"))
        let items = app.buttons.matching(identifier: "editor.task.toggle")
        XCTAssertTrue(items.firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(items.count, 2)
        tap(items.element(boundBy: 1))
        tap(button(app, "editor.tasks.done"))
        let after = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(after.contains("- [ ] Check drawings\n- [x] Order material"))
        evidence("Embedded tasks")
    }

    @MainActor func testWritingPreferencesKeepLiteralText() throws {
        let app = launch(["-aether.writing.slash", "NO", "-aether.writing.lists", "NO"])
        tap(button(app, "library.new"), wait: 30)
        let editor = app.textViews["editor.text"]
        tap(editor)
        let literal = "Class reference\n/date\n- [ ] One\nTwo"
        editor.typeText(literal)
        XCTAssertEqual(try XCTUnwrap(editor.value as? String), literal)
        tap(button(app, "editor.done"))
        XCTAssertEqual(try XCTUnwrap(editor.value as? String), literal)
    }

    @MainActor func testSlashWhiteboardAndResumeWriting() throws {
        let app = launch(["-aether.mobile.appearance", "Dark"])
        tap(button(app, "library.new"), wait: 30)
        let editor = app.textViews["editor.text"]
        tap(editor)
        editor.typeText("Resultant force\n\n/")
        XCTAssertTrue(button(app, "editor.command.whiteboard").waitForExistence(timeout: 8))
        evidence("Writing shortcuts")
        editor.typeText("whiteboard\n")
        let area = app.descendants(matching: .any).matching(identifier: "sketch.canvas").firstMatch
        XCTAssertTrue(area.waitForExistence(timeout: 12), app.debugDescription)
        func stroke(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) {
            let a = area.coordinate(withNormalizedOffset: .init(dx: x, dy: y))
            let b = area.coordinate(withNormalizedOffset: .init(dx: u, dy: v))
            a.press(forDuration: 0.14, thenDragTo: b)
        }
        stroke(0.12, 0.57, 0.88, 0.57)
        stroke(0.50, 0.21, 0.50, 0.51)
        stroke(0.41, 0.43, 0.50, 0.51)
        stroke(0.59, 0.43, 0.50, 0.51)
        let insert = button(app, "sketch.insert")
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        evidence("Sketch a load")
        tap(insert)
        XCTAssertTrue(insert.waitForNonExistence(timeout: 12))
        XCTAssertTrue(button(app, "editor.done").waitForExistence(timeout: 8))
        editor.typeText("The force acts at the centre.")
        let text = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(text.hasPrefix("Resultant force\n\n"), text)
        XCTAssertTrue(text.hasSuffix("The force acts at the centre."), text)
        XCTAssertFalse(text.contains("/whiteboard"))
        XCTAssertFalse(text.contains("_assets/"))
        tap(button(app, "editor.done"))
        XCTAssertTrue(button(app, "sketch.view").waitForExistence(timeout: 10))
        evidence("Lecture sketch with notes")
        tap(button(app, "editor.share"))
        let share = button(app, "export.package")
        XCTAssertTrue(share.waitForExistence(timeout: 16), app.debugDescription)
        XCTAssertTrue(button(app, "export.text").exists)
        evidence("Share with drawings")
        tap(button(app, "export.done"))
        XCTAssertTrue(share.waitForNonExistence(timeout: 8))
        XCTAssertEqual(editor.value as? String, text)
    }
}

extension NotebookUITests {
    @MainActor func testLongSearchAndLocalFind() throws {
        let app = launch(["-AetherSearchFixture"])
        XCTAssertTrue(button(app, "library.new").waitForExistence(timeout: 30))
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 4) {
            let search = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'search'")).firstMatch
            if search.exists { search.tap() }
            else { app.swipeDown() }
        }
        tap(field)
        field.typeText("cafe")
        let hit = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Field notebook'")).firstMatch
        XCTAssertTrue(hit.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(hit.label.contains("reference point"), hit.label)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Class plan'")).firstMatch.exists)
        evidence("Search in long notes")
        tap(hit)
        let editor = app.textViews["editor.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 12))
        XCTAssertTrue((editor.value as? String)?.contains("café") == true)
        XCTAssertTrue(button(app, "editor.tasks").waitForExistence(timeout: 10))
        let current = button(app, "matches.current")
        XCTAssertTrue(current.waitForExistence(timeout: 8))
        func waitForMatch(_ number: Int) {
            let expected = NSPredicate(format: "value == %@", "\(number) of 2")
            let found = XCTNSPredicateExpectation(predicate: expected, object: current)
            XCTAssertEqual(XCTWaiter.wait(for: [found], timeout: 8), .completed)
        }
        waitForMatch(1)
        evidence("Jump to the match")
        tap(button(app, "matches.next"))
        waitForMatch(2)
        evidence("Next match")
        tap(button(app, "matches.previous"))
        waitForMatch(1)
        tap(button(app, "matches.close"))
        XCTAssertTrue(current.waitForNonExistence(timeout: 6))
        tap(button(app, "editor.menu"))
        tap(button(app, "editor.find"))
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 10) ||
                      app.textFields.firstMatch.waitForExistence(timeout: 5))
        evidence("Find within a note")
    }

    @MainActor func testRelatedIdeaVisitReturnAndSaveWikiLink() throws {
        let app = launch(["-AetherConnectionFixture"])
        let editor = app.textViews["editor.text"]
        let connections = button(app, "editor.connections")
        XCTAssertTrue(editor.waitForExistence(timeout: 30))
        let before = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(before.hasPrefix("# Height"))
        tap(connections)
        let incoming = button(app, "connections.note.Beam lab")
        XCTAssertTrue(incoming.waitForExistence(timeout: 15))
        let lift = button(app, "connections.note.Lifting a mass")
        XCTAssertTrue(lift.waitForExistence(timeout: 15))
        // Match the explanatory copy after inference so the test won't
        // mistake a library row for a semantic suggestion.
        let related = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Compared passages'")).firstMatch
        XCTAssertTrue(related.waitForExistence(timeout: 25))
        evidence("Connections")
        let map = button(app, "connections.map")
        tap(map)
        let lab = button(app, "map.node.Beam lab")
        let energy = button(app, "map.node.Lifting a mass")
        XCTAssertTrue(energy.waitForExistence(timeout: 10))
        XCTAssertTrue(energy.isSelected)
        XCTAssertTrue(app.staticTexts["Similar passages"].firstMatch.waitForExistence(timeout: 8))
        evidence("Compare passages")
        tap(lab)
        XCTAssertTrue(lab.isSelected)
        XCTAssertFalse(energy.isSelected)
        tap(energy)
        tap(map)
        tap(lift)
        let back = button(app, "editor.return")
        XCTAssertTrue(back.waitForExistence(timeout: 10))
        XCTAssertTrue((editor.value as? String)?.contains("lifted higher") == true)
        tap(back)
        XCTAssertTrue(connections.waitForExistence(timeout: 10))
        XCTAssertEqual(editor.value as? String, before)
        tap(connections)
        XCTAssertTrue(related.waitForExistence(timeout: 15))
        tap(button(app, "connections.insert.Lifting a mass"))
        XCTAssertTrue(connections.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertEqual(editor.value as? String, before + "\n\n[[Lifting a mass]]")
        tap(connections)
        XCTAssertTrue(incoming.waitForExistence(timeout: 10))
        XCTAssertTrue(lift.waitForExistence(timeout: 10))
        XCTAssertFalse(button(app, "connections.insert.Lifting a mass").exists)
        evidence("Written link and backlink")
    }

    @MainActor func testSlashLinkAndContinueWriting() throws {
        let app = launch(["-AetherConnectionFixture"])
        let editor = app.textViews["editor.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 30))
        tap(editor)
        let end = editor.coordinate(withNormalizedOffset: .init(dx: 0.25, dy: 0.56))
        end.tap()
        editor.typeText("\n/link\n")
        let target = button(app, "connections.note.Beam lab")
        tap(target, wait: 15)
        XCTAssertTrue(target.waitForNonExistence(timeout: 10))
        XCTAssertTrue(button(app, "editor.done").waitForExistence(timeout: 12))
        editor.typeText("Keep writing")
        let text = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(text.contains("[[Beam lab]]\nKeep writing"), text)
        XCTAssertFalse(text.contains("/link"), text)
    }

    @MainActor func testAnimationSwitchSurvivesRelaunch() {
        let app = launch()
        func settings() -> XCUIElement {
            tap(button(app, "library.menu"), wait: 30)
            tap(button(app, "library.settings"))
            let control = app.switches["preferences.motion"].firstMatch
            XCTAssertTrue(control.waitForExistence(timeout: 10))
            return control
        }
        func flip(_ item: XCUIElement, to value: String) {
            if item.value as? String != value {
                item.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
                let match = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: item)
                XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 4), .completed)
            }
        }
        flip(settings(), to: "0")
        evidence("Motion off in settings")
        tap(app.buttons["Done"].firstMatch)
        app.launch()
        tap(button(app, "library.beam"), wait: 30)
        XCTAssertTrue(app.sliders["beam.range"].waitForExistence(timeout: 10))
        XCTAssertFalse(button(app, "beam.play").exists)
        app.sliders["beam.range"].adjust(toNormalizedSliderPosition: 0)
        XCTAssertTrue(app.staticTexts["beam.distance"].wait(for: \.label, toEqual: "0.2 m from left", timeout: 6))
        evidence("Beam lab with motion off")
        tap(button(app, "beam.close"))
        flip(settings(), to: "1")
        tap(app.buttons["Done"].firstMatch)
        tap(button(app, "library.beam"))
        XCTAssertTrue(app.sliders["beam.range"].waitForExistence(timeout: 10))
    }

    @MainActor func testStudioAndCustomBeam() throws {
        let app = launch(["-aether.mobile.appearance", "Style"])
        let change = button(app, "library.studio")
        XCTAssertTrue(change.waitForExistence(timeout: 30))
        if change.label == "Switch to Blue Hour" {
            tap(change)
            XCTAssertTrue(change.wait(for: \.label, toEqual: "Switch to Sticker Book", timeout: 6))
        }
        XCTAssertEqual(change.label, "Switch to Sticker Book")
        evidence("Blue Hour")
        tap(change)
        XCTAssertTrue(change.wait(for: \.label, toEqual: "Switch to Blue Hour", timeout: 6))
        evidence("Sticker Book")
        tap(button(app, "library.beam"))
        let slider = app.sliders["beam.range"]
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        slider.adjust(toNormalizedSliderPosition: 0)
        XCTAssertTrue(app.staticTexts["beam.distance"].wait(for: \.label, toEqual: "0.2 m from left", timeout: 6))
        evidence("Beam lab at 0.2 m")
        tap(button(app, "beam.centre"))
        slider.adjust(toNormalizedSliderPosition: 1)
        XCTAssertTrue(app.staticTexts["beam.distance"].wait(for: \.label, toEqual: "1.8 m from left", timeout: 6))
        tap(button(app, "beam.keep"))
        let editor = app.textViews["editor.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 14))
        let text = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(text.contains("1.8 m"))
        XCTAssertTrue(text.contains("216 N·m"))
        XCTAssertTrue(text.contains("108 N upwards"))
        XCTAssertTrue(text.contains("12 N upwards"))
        XCTAssertTrue(button(app, "sketch.edit").waitForExistence(timeout: 10))
        evidence("Editable beam calculation")
        // Verify iPad's split view retains this drawing and does not replace
        // the open editor when changing themes or filtering the library.
        if change.exists && change.isHittable {
            tap(change)
            XCTAssertTrue(change.wait(for: \.label, toEqual: "Switch to Sticker Book", timeout: 6))
            XCTAssertEqual(editor.value as? String, text)
            evidence("Beam calculation in Blue Hour")
            let filter = button(app, "library.scope")
            tap(filter)
            tap(app.buttons["Drawings"])
            let clear = button(app, "library.clearScope")
            XCTAssertTrue(clear.waitForExistence(timeout: 8))
            XCTAssertEqual(editor.value as? String, text)
            evidence("Drawing filter with the calculation open")
            tap(clear)
            XCTAssertTrue(change.waitForExistence(timeout: 8))
            XCTAssertEqual(editor.value as? String, text)
        }
    }

    @MainActor func testOpenPracticeAndFitSketch() throws {
        let app = launch()
        tap(button(app, "library.menu"), wait: 30)
        tap(button(app, "library.menu.practice"))
        let editor = app.textViews["editor.text"]
        XCTAssertTrue(editor.waitForExistence(timeout: 14))
        let text = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(text.contains("Balancing a beam"))
        XCTAssertTrue(text.contains("120 N"))
        XCTAssertFalse(text.contains("sketch-"))
        let edit = button(app, "sketch.edit")
        XCTAssertTrue(edit.wait(for: \.isHittable, toEqual: true, timeout: 12))
        evidence("Beam practice")
        tap(edit)
        let fit = button(app, "sketch.fit")
        XCTAssertTrue(fit.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        tap(fit)
        let insert = button(app, "sketch.insert")
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        evidence("Fit beam")
        tap(insert)
        XCTAssertTrue(insert.waitForNonExistence(timeout: 15))
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        XCTAssertEqual(editor.value as? String, text)
    }

    @MainActor func testDrawingToolsAndReopen() throws {
        let app = launch()
        tap(button(app, "library.new"), wait: 30)
        let editor = app.textViews["editor.text"]
        tap(editor)
        editor.typeText("Sketchbook")
        tap(button(app, "editor.sketch"))
        let area = app.descendants(matching: .any).matching(identifier: "sketch.canvas").firstMatch
        XCTAssertTrue(area.waitForExistence(timeout: 14))
        tap(button(app, "sketch.pens"))
        let preset = button(app, "sketch.preset.edit")
        XCTAssertTrue(preset.waitForExistence(timeout: 8))
        XCTAssertTrue(preset.isHittable)
        evidence("Pen presets")
        tap(preset)
        XCTAssertTrue(app.buttons["Red"].firstMatch.isSelected)
        XCTAssertFalse(button(app, "sketch.insert").isEnabled)
        tap(button(app, "sketch.paper"))
        XCTAssertTrue(app.segmentedControls.buttons["Fine"].firstMatch.isSelected)
        let grid = button(app, "sketch.paper.grid")
        tap(grid)
        XCTAssertTrue(grid.isSelected)
        tap(app.segmentedControls.buttons["Thick"].firstMatch)
        evidence("Sketch options")
        tap(button(app, "sketch.paper.done"))
        let insert = button(app, "sketch.insert")
        let ruler = button(app, "sketch.ruler")
        tap(ruler)
        XCTAssertTrue(ruler.isSelected)
        tap(ruler)
        tap(button(app, "sketch.tool.highlighter"))
        func stroke() {
            let a = area.coordinate(withNormalizedOffset: .init(dx: 0.17, dy: 0.36))
            let b = area.coordinate(withNormalizedOffset: .init(dx: 0.72, dy: 0.66))
            a.press(forDuration: 0.2, thenDragTo: b)
        }
        stroke()
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        tap(button(app, "sketch.undo"))
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: false, timeout: 6))
        tap(button(app, "sketch.redo"))
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: true, timeout: 6))
        tap(button(app, "sketch.tool.lasso"))
        XCTAssertTrue(button(app, "sketch.tool.lasso").isSelected)
        tap(button(app, "sketch.tool.eraser"))
        stroke()
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: false, timeout: 8))
        tap(button(app, "sketch.undo"))
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        tap(button(app, "sketch.tool.pen"))
        evidence("Drawing on squared paper")
        tap(insert)
        XCTAssertTrue(insert.waitForNonExistence(timeout: 15))
        tap(button(app, "editor.done"))
        tap(button(app, "sketch.edit"))
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        tap(button(app, "sketch.paper"))
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        XCTAssertTrue(grid.isSelected)
        tap(button(app, "sketch.paper.done"))
        evidence("Reopened on original paper")

        // Tool selection and viewport changes must not prompt to discard.
        tap(button(app, "sketch.tool.eraser"))
        tap(button(app, "sketch.fit"))
        tap(button(app, "sketch.cancel"))
        XCTAssertTrue(insert.waitForNonExistence(timeout: 10))
        tap(button(app, "sketch.edit"))
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        tap(button(app, "sketch.paper"))
        tap(button(app, "sketch.paper.ruled"))
        tap(button(app, "sketch.paper.done"))
        tap(insert)
        XCTAssertTrue(insert.waitForNonExistence(timeout: 15))
        tap(button(app, "sketch.edit"))
        XCTAssertTrue(insert.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        tap(button(app, "sketch.paper"))
        let ruled = button(app, "sketch.paper.ruled")
        XCTAssertTrue(ruled.waitForExistence(timeout: 10))
        XCTAssertTrue(ruled.isSelected)
    }
}
