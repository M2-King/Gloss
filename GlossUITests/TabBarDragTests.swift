import XCTest

/// Drags across the tab bar the way a person would, on iPhone (the system tab
/// bar) and on iPad (Gloss's own bar).
///
/// 1. Long-press Today, slide halfway to Saved and hold. The screenshot job
///    captures the glass lens during the hold (the test writes a marker file
///    just before it starts the gesture).
/// 2. Long-press Today and drag all the way to Saved, then let go: the Saved
///    screen must open.
///
/// Environment (set by scripts/ci/screenshots.sh through TEST_RUNNER_…):
/// GLOSS_APPEARANCE (light or dark), GLOSS_MARKER_DIR (where to write the marker).
final class TabBarDragTests: XCTestCase {
    @MainActor
    func testLensFollowsTheFinger() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let appearance = environment["GLOSS_APPEARANCE"] ?? "light"
        let markerDir = environment["GLOSS_MARKER_DIR"] ?? NSTemporaryDirectory()

        let app = XCUIApplication()
        app.launchArguments = ["-screen", "today", "-appearance", appearance]
        app.launch()

        let today = tab("Today", in: app)
        let saved = tab("Saved", in: app)
        XCTAssertTrue(today.waitForExistence(timeout: 60), "Today tab not found")
        XCTAssertTrue(saved.waitForExistence(timeout: 10), "Saved tab not found")
        sleep(2)

        let start = today.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let distance = saved.frame.midX - today.frame.midX
        let halfway = start.withOffset(CGVector(dx: distance / 2, dy: 0))
        let end = start.withOffset(CGVector(dx: distance, dy: 0))

        // 1. Hold the lens halfway between Today and Saved. The marker goes to the
        // shared folder and, as a fallback, to this runner's own tmp folder.
        for dir in [markerDir, NSTemporaryDirectory()] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let marker = URL(fileURLWithPath: dir).appendingPathComponent("drag-\(appearance).started")
            try? Data("started".utf8).write(to: marker)
        }
        start.press(forDuration: 0.6, thenDragTo: halfway,
                    withVelocity: XCUIGestureVelocity(rawValue: 80), thenHoldForDuration: 8)
        let afterHold = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        afterHold.name = "After the halfway drag"
        afterHold.lifetime = .keepAlways
        add(afterHold)
        XCTAssertEqual(app.state, .runningForeground, "Gloss stopped during the halfway drag")

        // 2. Back to Today, then drag all the way to Saved and let go.
        today.tap()
        XCTAssertTrue(waitUntilSelected(today), "Tapping Today didn't select it")
        start.press(forDuration: 0.5, thenDragTo: end,
                    withVelocity: XCUIGestureVelocity(rawValue: 300), thenHoldForDuration: 0.3)
        XCTAssertTrue(waitUntilSelected(saved), "Dragging the lens to Saved didn't switch tabs")
        let savedScreen = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "ready to review"))
            .firstMatch
        XCTAssertTrue(savedScreen.waitForExistence(timeout: 10), "The Saved screen didn't open")
    }

    /// The system tab bar's button on iPhone, or Gloss's own tab on iPad.
    @MainActor
    private func tab(_ name: String, in app: XCUIApplication) -> XCUIElement {
        let system = app.tabBars.buttons[name]
        if system.waitForExistence(timeout: 20) { return system }
        return app.buttons["tab.\(name.lowercased())"]
    }

    @MainActor
    private func waitUntilSelected(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let selected = NSPredicate(format: "isSelected == true")
        let expectation = XCTNSPredicateExpectation(predicate: selected, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
