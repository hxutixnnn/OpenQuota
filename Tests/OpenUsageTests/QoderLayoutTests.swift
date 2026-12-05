import XCTest
@testable import OpenUsage

/// Layout defaults for Qoder's credit meters. Uses the real provider's registry with the real
/// `DefaultLayout` seeds, so a change to placement or pinning is caught here.
@MainActor
final class QoderLayoutTests: XCTestCase {

    func testFreshDefaultsEnableAndPinPlanCredits() {
        let store = makeStore("FreshDefaults")

        XCTAssertEqual(store.placed.map(\.descriptorID), ["qoder.credits", "qoder.packCredits"])
        XCTAssertEqual(store.pinnedMetricIDs, ["qoder.credits"])

        let group = store.customizeGroups.first { $0.provider.id == "qoder" }
        XCTAssertEqual(group?.alwaysShownMetrics.map(\.id), ["qoder.credits", "qoder.packCredits"])
        XCTAssertEqual(group?.expandedMetrics.map(\.id), [])
    }

    func testSavedPinsAreNotReseeded() {
        let defaults = makeDefaults("SavedPins")
        defaults.set([String](), forKey: "layout.menuBarPins")

        let store = LayoutStore(registry: .qoderOnly, defaults: defaults, storageKey: "layout")

        XCTAssertTrue(store.pinnedMetricIDs.isEmpty)
    }

    func testPlanCreditsIsPinnable() {
        let store = makeStore("Pinnable")

        store.setPinned(false, for: "qoder.credits")
        XCTAssertTrue(store.pinnedMetricIDs.isEmpty)
        XCTAssertTrue(store.canPin("qoder.credits"))
    }

    // MARK: - Fixtures

    private func makeStore(_ name: String) -> LayoutStore {
        LayoutStore(registry: .qoderOnly, defaults: makeDefaults(name), storageKey: "layout")
    }

    private func makeDefaults(_ name: String) -> UserDefaults {
        let suiteName = "OpenUsageTests.QoderLayout.\(name).\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }
}

private extension WidgetRegistry {
    @MainActor
    static var qoderOnly: WidgetRegistry { .from([QoderProvider()]) }
}
