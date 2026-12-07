import XCTest
@testable import OpenUsage
import OpenQuotaCore

/// Locks the shared layout contract: what the Mac publishes for the phone (placement, pins, row copy,
/// settings, revision) and what a phone write is allowed to change. These assert user-visible results —
/// the strings and states the phone will draw — not the serializer's internals.
@MainActor
final class LayoutSyncTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let week: TimeInterval = 7 * 24 * 60 * 60

    // MARK: - Publishing

    func testPublishedLayoutCarriesOrderPlacementPinsAndMacCopy() throws {
        let fixture = try Fixture(now: now, week: week)
        let layout = fixture.layout

        XCTAssertEqual(layout.providers.map(\.id), ["claude", "codex", "cursor"])
        let claude = try XCTUnwrap(layout.providers.first)

        let session = try XCTUnwrap(claude.rows.first { $0.id == "claude.session" })
        XCTAssertEqual(session.placement, .always)
        XCTAssertTrue(session.pinned)
        XCTAssertEqual(session.kind, .meter)
        XCTAssertEqual(session.headline, "58% left")
        XCTAssertTrue(session.trailing?.hasPrefix("Resets in") == true)
        XCTAssertEqual(session.severity, "normal")
        // Half the window gone, 42% used → comfortably ahead, so no warning copy.
        XCTAssertNil(session.warning)

        let weekly = try XCTUnwrap(claude.rows.first { $0.id == "claude.weekly" })
        XCTAssertEqual(weekly.placement, .onDemand)

        let extra = try XCTUnwrap(claude.rows.first { $0.id == "claude.extra" })
        XCTAssertEqual(extra.kind, .text)
        XCTAssertEqual(extra.headline, "$5.17")
    }

    func testPublishedSettingsFollowTheMacsDisplayPreferences() throws {
        let fixture = try Fixture(now: now, week: week)
        fixture.data.meterStyle = .used
        fixture.data.resetDisplayMode = .absolute
        fixture.data.alwaysShowPacing = true

        let layout = fixture.layout
        XCTAssertEqual(layout.settings.meterStyle, "used")
        XCTAssertEqual(layout.settings.resetDisplay, "absolute")
        XCTAssertTrue(layout.settings.alwaysShowPacing)
    }

    func testDisabledProviderIsPublishedForThePhonesCustomizeList() throws {
        let fixture = try Fixture(now: now, week: week)
        fixture.enablement.setEnabled(false, for: "cursor")

        let cursor = try XCTUnwrap(fixture.layout.providers.first { $0.id == "cursor" })
        XCTAssertFalse(cursor.enabled)
        XCTAssertEqual(cursor.rows.map(\.id).count, 4)
    }

    // MARK: - Writes

    func testWriteAppliesOrderPlacementPinsEnablementAndSettings() throws {
        let fixture = try Fixture(now: now, week: week)
        var write = fixture.layout
        write.providers.reverse()
        write.providers[0].rows.reverse()
        for index in write.providers[0].rows.indices { write.providers[0].rows[index].placement = .onDemand }
        write.providers[1].enabled = false
        write.settings = .init(meterStyle: "used", resetDisplay: "absolute", alwaysShowPacing: true)

        let outcome = fixture.apply(write)
        guard case .applied(let applied) = outcome else { return XCTFail("expected applied, got \(outcome)") }

        XCTAssertEqual(fixture.store.providerOrder, ["cursor", "codex", "claude"])
        XCTAssertFalse(fixture.enablement.isEnabled("codex"))
        XCTAssertEqual(Set(applied.providers[0].rows.map(\.placement)), [.onDemand])
        XCTAssertEqual(applied.providers[0].id, "cursor")
        XCTAssertEqual(fixture.data.meterStyle, .used)
        XCTAssertEqual(fixture.data.resetDisplayMode, .absolute)
        XCTAssertTrue(fixture.data.alwaysShowPacing)
        XCTAssertGreaterThan(applied.revision, write.revision)
    }

    func testStaleRevisionIsRefusedAndChangesNothing() throws {
        let fixture = try Fixture(now: now, week: week)
        var write = fixture.layout
        write.revision -= 1
        write.providers.reverse()
        write.providers[0].enabled = false

        let before = fixture.store.providerOrder
        let enabledBefore = fixture.enablement.isEnabled(write.providers[0].id)
        guard case .stale = fixture.apply(write) else { return XCTFail("expected stale") }
        XCTAssertEqual(fixture.store.providerOrder, before)
        XCTAssertEqual(fixture.enablement.isEnabled(write.providers[0].id), enabledBefore)
    }

    func testThirdPinIsRefusedBeforeAnyMutation() throws {
        let fixture = try Fixture(now: now, week: week)
        var write = fixture.layout
        write.providers[0].rows = write.providers[0].rows.map { row in
            var row = row
            row.pinned = true
            return row
        }

        guard case .invalid(let reason) = fixture.apply(write) else { return XCTFail("expected invalid") }
        XCTAssertEqual(reason, "too_many_pins")
        XCTAssertEqual(fixture.store.pinnedMetricIDs, ["claude.session"])
    }

    func testUnknownMetricIsRefused() throws {
        let fixture = try Fixture(now: now, week: week)
        var write = fixture.layout
        write.providers[0].rows[0].id = "claude.doesNotExist"

        guard case .invalid(let reason) = fixture.apply(write) else { return XCTFail("expected invalid") }
        XCTAssertEqual(reason, "unknown_metric")
    }

    // MARK: - Wire

    func testLayoutSurvivesTheLimitsSnapshotRoundTrip() throws {
        let fixture = try Fixture(now: now, week: week)
        let snapshot = LimitsSnapshot(
            generatedAt: now, providers: [:], errors: [], layout: fixture.layout
        )
        let decoded = try LimitsSnapshot.decode(from: try snapshot.encode())
        XCTAssertEqual(decoded.layout, fixture.layout)
    }

    func testPayloadWithoutLayoutStillDecodes() throws {
        // Older Macs and the CLI publish no layout; a phone must keep working against them.
        let json = #"{"schema":"openusage.limits.v1","generatedAt":"2026-12-07T00:00:00.000Z","providers":{},"errors":[]}"#
        let decoded = try LimitsSnapshot.decode(from: Data(json.utf8))
        XCTAssertNil(decoded.layout)
    }

    // MARK: - Fixture

    @MainActor
    private final class Fixture {
        let store: LayoutStore
        let data: WidgetDataStore
        let enablement: ProviderEnablementStore
        let now: Date

        init(now: Date, week: TimeInterval) throws {
            let suiteName = "OpenUsageTests.LayoutSync.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            defaults.removePersistentDomain(forName: suiteName)

            let registry = WidgetRegistry.mock
            let enablement = ProviderEnablementStore(defaults: defaults)
            enablement.setEnabled(true, for: "claude")
            enablement.setEnabled(true, for: "codex")
            enablement.setEnabled(true, for: "cursor")

            let store = LayoutStore(
                registry: registry,
                defaults: defaults,
                storageKey: "layout",
                defaultMetricIDs: MockData.descriptors.map(\.id),
                defaultPinnedMetricIDs: [],
                defaultExpandedMetricIDs: [],
                isProviderEnabled: { enablement.isEnabled($0) }
            )
            store.expandedMetricIDs = ["claude.weekly"]
            store.setPinned(true, for: "claude.session")

            let runtime = TestProviderRuntime(
                provider: MockData.claude,
                descriptors: MockData.descriptors.filter { $0.providerID == "claude" },
                snapshot: ProviderSnapshot(
                    providerID: "claude", displayName: "Claude",
                    lines: [
                        .progress(label: "Session", used: 42, limit: 100, format: .percent,
                                  resetsAt: now.addingTimeInterval(week * 0.5),
                                  periodDurationMs: Int(week * 1000), colorHex: nil),
                        .progress(label: "Weekly", used: 34, limit: 100, format: .percent,
                                  resetsAt: now.addingTimeInterval(week * 0.5),
                                  periodDurationMs: Int(week * 1000), colorHex: nil),
                        .values(label: "Extra usage",
                                values: [MetricValue(number: 5.17, kind: .dollars)])
                    ]
                )
            )
            let data = WidgetDataStore(
                registry: registry,
                providers: [runtime],
                defaults: defaults
            )
            data.snapshots["claude"] = runtime.snapshot
            self.store = store
            self.data = data
            self.enablement = enablement
            self.now = now
        }

        var layout: LimitsLayout {
            LocalLayoutAPI.layout(store: store, data: data, now: now)
        }

        func apply(_ write: LimitsLayout) -> LayoutSync.Outcome {
            LayoutSync.apply(write, layout: store, data: data, enablement: enablement)
        }
    }
}
