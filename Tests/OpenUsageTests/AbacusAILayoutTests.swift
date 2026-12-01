import XCTest
@testable import OpenUsage

/// Layout defaults for Abacus.AI's single credit meter. Uses the real provider's registry with the
/// real `DefaultLayout` seeds, so a change to its placement or pin is caught here.
@MainActor
final class AbacusAILayoutTests: XCTestCase {

    func testFreshDefaultsEnableAndPinMonthlyCredits() {
        let store = makeStore("FreshDefaults")

        XCTAssertEqual(store.placed.map(\.descriptorID), ["abacus.monthly"])
        XCTAssertEqual(store.pinnedMetricIDs, ["abacus.monthly"])

        let group = store.customizeGroups.first { $0.provider.id == "abacus" }
        XCTAssertEqual(group?.alwaysShownMetrics.map(\.id), ["abacus.monthly"])
        XCTAssertEqual(group?.expandedMetrics.map(\.id), [])
    }

    func testSavedPinsAreNotReseeded() {
        let defaults = makeDefaults("SavedPins")
        defaults.set([String](), forKey: "layout.menuBarPins")

        let store = LayoutStore(registry: .abacusOnly, defaults: defaults, storageKey: "layout")

        XCTAssertTrue(store.pinnedMetricIDs.isEmpty)
    }

    func testMonthlyCreditsIsPinnable() {
        let store = makeStore("Pinnable")

        store.setPinned(false, for: "abacus.monthly")
        XCTAssertTrue(store.pinnedMetricIDs.isEmpty)
        XCTAssertTrue(store.canPin("abacus.monthly"))
    }

    // MARK: - Fixtures

    private func makeStore(_ name: String) -> LayoutStore {
        LayoutStore(registry: .abacusOnly, defaults: makeDefaults(name), storageKey: "layout")
    }

    private func makeDefaults(_ name: String) -> UserDefaults {
        let suiteName = "OpenUsageTests.AbacusLayout.\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }
}

private extension WidgetRegistry {
    @MainActor
    static var abacusOnly: WidgetRegistry { .from([AbacusAIProvider()]) }
}
