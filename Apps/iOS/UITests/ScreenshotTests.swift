import XCTest

/// Simulator proof: captures the dashboard and adds the widgets to the home screen.
/// Needs the stub server (script/ios_stub_server.py) on 127.0.0.1:6737 and a paired app group.
/// Output folder comes from OPENQUOTA_SHOTS (default: /tmp/openquota-shots), and the file name prefix from
/// OPENQUOTA_SHOT_PREFIX. Switch light or dark first with `xcrun simctl ui <udid> appearance`.
final class ScreenshotTests: XCTestCase {
    let dir = ProcessInfo.processInfo.environment["OPENQUOTA_SHOTS"] ?? "/tmp/openquota-shots"

    override func setUp() { continueAfterFailure = false }

    func save(_ name: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }

    func testDashboard() {
        let app = launchPaired()
        save(shot("dashboard"))
        app.buttons["Show more"].firstMatch.tap()
        sleep(1)
        save(shot("dashboard-expanded"))
        app.buttons["Show less"].firstMatch.tap()
    }

    func testCustomizeAndShare() {
        let app = launchPaired()
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Customize"].waitForExistence(timeout: 5))
        app.buttons["Customize"].tap()
        XCTAssertTrue(app.navigationBars["Customize"].waitForExistence(timeout: 5))
        sleep(1)
        save(shot("customize-panel"))
        app.buttons["Done"].tap()
        app.buttons["Share Card"].firstMatch.tap()
        sleep(4)
        save(shot("share-sheet"))
    }

    func testAddWidgets() throws {
        _ = launchPaired()
        XCUIDevice.shared.press(.home)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sleep(1)
        try addWidget(home, swipes: 0)
        save(shot("widget-small"))
        try addWidget(home, swipes: 1)
        save(shot("widget-medium"))
    }

    private func shot(_ name: String) -> String {
        (ProcessInfo.processInfo.environment["OPENQUOTA_SHOT_PREFIX"] ?? "ios-") + name
    }

    /// Launches the app and pairs it with the stub server on 127.0.0.1:6737 when it is not paired yet.
    private func launchPaired() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        if app.navigationBars["Pair With Mac"].waitForExistence(timeout: 3) {
            let port = ProcessInfo.processInfo.environment["OPENQUOTA_STUB_PORT"] ?? "6738"
            let token = ProcessInfo.processInfo.environment["OPENQUOTA_STUB_TOKEN"] ?? "test"
            let link = app.textFields["openquota://pair?…"]
            link.tap()
            link.typeText("openquota://pair?host=127.0.0.1&port=\(port)&token=\(token)")
            app.buttons["Pair With Link"].tap()
        }
        XCTAssertTrue(app.staticTexts["Abacus.AI"].waitForExistence(timeout: 20))
        return app
    }

    func testLockScreenWidget() throws {
        XCUIDevice.shared.press(.home)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCUIDevice.shared.perform(NSSelectorFromString("pressLockButton"))
        sleep(2)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.5)
        try tap(home.buttons["posterboard-customize-button"], "customize")
        sleep(2)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.27)).tap()
        sleep(2)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.79)).tap()
        sleep(2)
        let cell = home.cells["OpenQuota"].firstMatch
        for _ in 0..<8 where !cell.exists {
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                .press(forDuration: 0.1, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
            sleep(1)
        }
        try tap(cell, "OpenQuota cell")
        sleep(2)
        let circular = ProcessInfo.processInfo.environment["OPENQUOTA_LOCK"] == "circular"
        home.coordinate(withNormalizedOffset: CGVector(dx: circular ? 0.28 : 0.61, dy: 0.74)).tap()
        sleep(2)
        save(circular ? "ios-widget-lockscreen-circular" : "ios-widget-lockscreen-rectangular")
    }

    private func tap(_ element: XCUIElement, _ what: String) throws {
        XCTAssertTrue(element.waitForExistence(timeout: 10), what)
        element.tap()
    }

    private func addWidget(_ home: XCUIApplication, swipes: Int) throws {
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 1.5)
        try tap(home.buttons["Edit"], "Edit")
        try tap(home.buttons["Add Widget"], "Add Widget menu")
        let field = home.searchFields["Search Widgets"]
        try tap(field, "gallery search")
        field.typeText("OpenQuota")
        try tap(home.staticTexts["OpenQuota"].firstMatch, "OpenQuota result")
        sleep(1)
        for _ in 0..<swipes {
            home.buttons.matching(NSPredicate(format: "value BEGINSWITH 'Widget'")).firstMatch.swipeLeft()
            sleep(1)
        }
        try tap(home.buttons.matching(NSPredicate(format: "label ENDSWITH 'Add Widget'")).firstMatch, "Add Widget")
        sleep(1)
        let done = home.buttons["Done"]
        if done.waitForExistence(timeout: 3) { done.tap() }
        sleep(2)
    }
}
