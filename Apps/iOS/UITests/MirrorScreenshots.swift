import XCTest

/// Simulator proof for the Mac-mirroring dashboard: pairs with the stub over a pairing link, captures
/// the requested screens, and performs the edit gestures (toggle, star, drag) so the stub's log and
/// state can be checked from the host afterwards.
///
/// The stub runs on 127.0.0.1 (the simulator shares the Mac's loopback). Point the test at it with
/// OPENQUOTA_STUB_PORT / OPENQUOTA_STUB_TOKEN; the defaults match /tmp/openquota-stub.
final class MirrorScreenshots: XCTestCase {
    private let dir = ProcessInfo.processInfo.environment["OPENQUOTA_SHOTS"] ?? "/tmp/openquota-shots"
    private let port = ProcessInfo.processInfo.environment["OPENQUOTA_STUB_PORT"] ?? "6738"
    private let token = ProcessInfo.processInfo.environment["OPENQUOTA_STUB_TOKEN"] ?? "test"
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
        pairIfNeeded()
    }

    func testMirrorScreens() {
        sleep(2)
        save("ios-dashboard")
        let more = app.buttons["Show more"].firstMatch
        if more.waitForExistence(timeout: 5) { more.tap() }
        sleep(1)
        save("ios-dashboard-expanded")

        openCustomize()
        save("ios-customize")

        app.staticTexts["Mistral"].tap()
        XCTAssertTrue(app.navigationBars["Mistral"].waitForExistence(timeout: 5))
        sleep(1)
        save("ios-provider-detail")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
        app.staticTexts["Usage Display"].firstMatch.tap()
        sleep(1)
        save("ios-display-settings")
    }

    /// Dashboard header drags scroll instead of reordering; provider order changes only through
    /// Customize's reorder grips, and the new order survives relaunch.
    func testProviderOrderChangesOnlyInCustomize() {
        let first = app.staticTexts["Abacus.AI"]
        let second = app.staticTexts["Antigravity"]
        XCTAssertTrue(second.waitForExistence(timeout: 5))
        XCTAssertLessThan(first.frame.midY, second.frame.midY)
        let startY = second.frame.midY
        second.press(forDuration: 0.1, thenDragTo: first)
        XCTAssertLessThan(second.frame.midY, startY - 20)
        app.scrollViews.firstMatch.swipeDown()
        XCTAssertLessThan(first.frame.midY, second.frame.midY)

        openCustomize()
        sleep(1)
        // iOS suffixes the grip label with the row subtitle ("Reorder Antigravity, 2 metrics").
        func reorderGrip(_ provider: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder \(provider)")).firstMatch
        }
        let grip = reorderGrip("Antigravity"), target = reorderGrip("Abacus.AI")
        guard grip.waitForExistence(timeout: 3), target.exists else {
            print(app.debugDescription)
            XCTFail("reorder grips not exposed in Customize")
            return
        }
        grip.press(forDuration: 0.8, thenDragTo: target, withVelocity: 150, thenHoldForDuration: 0.5)
        sleep(2)
        app.buttons["Done"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertLessThan(second.frame.midY, first.frame.midY)
        app.terminate()
        app.launch()
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(second.exists)
        XCTAssertLessThan(second.frame.midY, first.frame.midY)
    }

    func testEdits() {
        openCustomize()
        let cursor = app.switches["Enable Cursor"]
        XCTAssertTrue(cursor.waitForExistence(timeout: 5))
        if (cursor.value as? String) == "0" { cursor.tap() }
        sleep(2)
        save("ios-cursor-enabled")

        // Provider drag-reorder through the List's reorder control.
        let reorderCursor = app.buttons["Reorder Cursor"]
        if reorderCursor.waitForExistence(timeout: 3) {
            let target = app.staticTexts["Antigravity"]
            if target.exists {
                reorderCursor.press(forDuration: 0.3, thenDragTo: target)
                sleep(2)
                save("ios-provider-moved")
            }
        }

        app.staticTexts["Abacus.AI"].tap()
        XCTAssertTrue(app.navigationBars["Abacus.AI"].waitForExistence(timeout: 5))
        sleep(1)

        if app.buttons["Star Today"].waitForExistence(timeout: 3) {
            app.buttons["Star Today"].tap()
            sleep(2)
        }
        save("ios-pinned-second")

        if app.buttons["Star Usage Trend"].waitForExistence(timeout: 3) {
            app.buttons["Star Usage Trend"].tap()
            sleep(1)
            save("ios-pin-cap")
        }

        if let grip = element("Reorder Monthly Credits"), let dropRow = element("Reorder Usage Trend") {
            grip.press(forDuration: 0.2, thenDragTo: dropRow)
            sleep(2)
            save("ios-metric-moved")
        }
    }

    private func element(_ label: String) -> XCUIElement? {
        for candidate in [app.images[label], app.buttons[label], app.descendants(matching: .any)[label]]
        where candidate.exists {
            return candidate
        }
        return nil
    }

    private func openCustomize() {
        app.buttons["Menu"].tap()
        XCTAssertTrue(app.buttons["Customize"].waitForExistence(timeout: 5))
        app.buttons["Customize"].tap()
        XCTAssertTrue(app.navigationBars["Customize"].waitForExistence(timeout: 5))
        sleep(1)
    }

    private func pairIfNeeded() {
        if app.navigationBars["Pair With Mac"].waitForExistence(timeout: 4) {
            let link = app.textFields["openquota://pair?…"]
            XCTAssertTrue(link.waitForExistence(timeout: 3))
            link.tap()
            link.typeText("openquota://pair?host=127.0.0.1&port=\(port)&token=\(token)")
            app.buttons["Pair With Link"].tap()
            sleep(4)
            save("ios-pair-attempt")
            if app.navigationBars["Pair With Mac"].exists {
                pairManually()
            }
        }
        if !app.staticTexts["Abacus.AI"].waitForExistence(timeout: 10) {
            save("ios-pair-failed")
            print(app.debugDescription)
        }
        XCTAssertTrue(app.staticTexts["Abacus.AI"].exists)
    }

    private func pairManually() {
        let host = app.textFields["Host (my-mac.local)"]
        host.tap()
        host.typeText("127.0.0.1")
        let portField = app.textFields["Port"]
        portField.tap()
        portField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "\(port)")
        let tokenField = app.secureTextFields["Token"]
        tokenField.tap()
        tokenField.typeText(token)
        app.buttons["Pair"].tap()
        sleep(5)
        save("ios-pair-manual")
    }

    private func save(_ name: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
}
