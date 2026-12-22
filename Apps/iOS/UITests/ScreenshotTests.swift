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
        app.buttons["Menu"].tap()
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

    func testRectangularWidgetSettings() {
        let app = launchPaired()
        app.buttons["Menu"].tap()
        XCTAssertTrue(app.buttons["Customize"].waitForExistence(timeout: 5))
        app.buttons["Customize"].tap()
        XCTAssertTrue(app.staticTexts["Rectangular Widget"].waitForExistence(timeout: 5))
        app.staticTexts["Rectangular Widget"].tap()
        XCTAssertTrue(app.navigationBars["Rectangular Widget"].waitForExistence(timeout: 5))
        sleep(1)
        save(shot("rectangular-settings-combine"))
        app.buttons["Focus"].tap()
        try? chooseFocusProvider(app, "Claude")
        if !app.buttons["Combine"].exists {
            app.staticTexts["Rectangular Widget"].tap()
            sleep(1)
        }
        save(shot("rectangular-settings-focus"))
        app.buttons["Combine"].tap()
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

    /// The squared widget with 1 tracker (ring), then 2 and 3 trackers (bars), through Edit Widget.
    func testSmallWidgetTrackers() throws {
        _ = launchPaired()
        // A fresh install needs a moment before WidgetKit lists the extension in the gallery.
        sleep(30)
        XCUIDevice.shared.press(.home)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sleep(1)
        try addWidget(home, swipes: 0)
        try editWidget(home, provider: "Devin", trackers: "1 Tracker")
        save(shot("small-1-tracker"))
        try editWidget(home, provider: "Claude", trackers: "2 Trackers")
        save(shot("small-2-trackers"))
        try editWidget(home, provider: "Antigravity", trackers: "3 Trackers")
        save(shot("small-3-trackers"))
    }

    /// The rectangular widget in Combine mode, then in Focus mode on Claude, set up inside the app.
    func testOverviewWidget() throws {
        let app = launchPaired()
        // A fresh install needs a moment before WidgetKit lists the extension in the gallery.
        sleep(30)
        XCUIDevice.shared.press(.home)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sleep(1)
        try addWidget(home, swipes: 1)
        sleep(3)
        save(shot("medium-combine"))
        app.activate()
        openRectangularSettings(app)
        app.buttons["Focus"].tap()
        try chooseFocusProvider(app, "Claude")
        save(shot("settings-focus"))
        XCUIDevice.shared.press(.home)
        sleep(4)
        save(shot("medium-focus"))
    }

    /// The large widget: every visible metric of every provider in one list.
    func testAllQuotasWidget() throws {
        let app = launchPaired()
        // A fresh install needs a moment before WidgetKit lists the extension in the gallery.
        sleep(30)
        // The foldable simulator keeps the app in a window when it is only sent to the background, and
        // the Home Screen edit menu does not open over it. Terminating restores the plain Home Screen.
        app.terminate()
        XCUIDevice.shared.press(.home)
        sleep(3)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sleep(1)
        // The gallery searches apps, not widget kinds: the large size is the third page.
        try addWidget(home, swipes: 2)
        save(shot("widget-large-all-quotas"))
    }

    /// Focus mode with All trackers on a four-row provider, in the preview and on the Home Screen.
    func testFocusAllTrackers() throws {
        let app = launchPaired()
        openRectangularSettings(app)
        app.buttons["Focus"].tap()
        try chooseFocusProvider(app, "Claude")
        if !app.buttons["Focus"].exists {
            app.staticTexts["Rectangular Widget"].tap()
            sleep(1)
        }
        app.buttons["All"].tap()
        sleep(1)
        save(shot("settings-focus-4rows"))
        XCUIDevice.shared.press(.home)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sleep(1)
        try addWidget(home, swipes: 1)
        sleep(3)
        save(shot("medium-focus-4rows"))
    }

    private func openRectangularSettings(_ app: XCUIApplication) {
        if !app.navigationBars["Rectangular Widget"].exists {
            app.buttons["Menu"].tap()
            XCTAssertTrue(app.buttons["Customize"].waitForExistence(timeout: 5))
            app.buttons["Customize"].tap()
            XCTAssertTrue(app.staticTexts["Rectangular Widget"].waitForExistence(timeout: 5))
            app.staticTexts["Rectangular Widget"].tap()
        }
        XCTAssertTrue(app.navigationBars["Rectangular Widget"].waitForExistence(timeout: 5))
    }

    private func chooseFocusProvider(_ app: XCUIApplication, _ name: String) throws {
        try tap(app.buttons["Provider"].firstMatch, "Provider row")
        sleep(2)
        // Screens behind the picker stay in the hierarchy, so take the visible match. A plain
        // Text picker option is exposed as a button, while a Label one also has a static text.
        let option = app.descendants(matching: .any).matching(identifier: name)
            .allElementsBoundByIndex.first { $0.isHittable }
        try tap(try XCTUnwrap(option), "Provider \(name)")
        sleep(1)
        // Selecting a navigation-link picker option usually pops on its own; only swipe back when
        // the picker is still on screen, or the swipe would pop the settings screen as well.
        if app.navigationBars["Provider"].exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
                .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
            sleep(1)
        }
        XCTAssertTrue(app.navigationBars["Rectangular Widget"].waitForExistence(timeout: 5), "Back on Rectangular Widget")
    }

    private func editWidget(_ home: XCUIApplication, provider: String, trackers: String) throws {
        let widget = home.otherElements.matching(NSPredicate(format: "label CONTAINS 'OpenQuota'")).firstMatch
        widget.press(forDuration: 1.5)
        try tap(home.buttons["Edit Widget"], "Edit Widget")
        XCTAssertTrue(home.staticTexts["Trackers"].waitForExistence(timeout: 20))
        sleep(1)
        let providerRow = home.cells.containing(.staticText, identifier: "Provider").firstMatch.buttons.firstMatch
        if providerRow.label != provider {
            try tap(providerRow, "Provider row")
            try tap(home.buttons[provider].firstMatch, "Provider option \(provider)")
            sleep(1)
        }
        let trackersRow = home.cells.containing(.staticText, identifier: "Trackers").firstMatch.buttons.firstMatch
        if !trackersRow.label.hasPrefix(trackers) {
            try tap(trackersRow, "Trackers row")
            sleep(1)
            try tap(home.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", trackers)).firstMatch, "Trackers option \(trackers)")
            sleep(1)
        }
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap()
        sleep(5)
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
        XCTAssertTrue(app.staticTexts[ProcessInfo.processInfo.environment["OPENQUOTA_READY_TEXT"] ?? "Antigravity"].waitForExistence(timeout: 20))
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

    private func addWidget(
        _ home: XCUIApplication, swipes: Int, search: String = "OpenQuota", result name: String = "OpenQuota"
    ) throws {
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).press(forDuration: 1.5)
        try tap(home.buttons["Edit"], "Edit")
        try tap(home.buttons["Add Widget"], "Add Widget menu")
        let field = home.searchFields["Search Widgets"]
        try tap(field, "gallery search")
        field.typeText(search)
        let result = home.staticTexts[name].firstMatch
        // A fresh install registers the widget after the gallery opened, and an open search does
        // not refresh on its own. Retype the query once the extension has had time to register.
        if !result.waitForExistence(timeout: 15) {
            let clear = home.buttons["Clear text"]
            if clear.exists {
                clear.tap()
            } else {
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
            }
            field.typeText(search)
        }
        XCTAssertTrue(result.waitForExistence(timeout: 45), "\(name) result")
        try tap(result, "\(name) result")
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
