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

    /// The widgets build their bars from the snapshot's resources, so every published row names the
    /// resources it draws: that link is all the phone has to put those bars in dashboard order.
    func testPublishedRowNamesTheLimitsResourcesItDraws() throws {
        let fixture = try Fixture(now: now, week: week, descriptors: MockData.descriptors.map {
            $0.id == "claude.weekly" ? $0.exportingLimit("weekly", unit: "percent") : $0
        })
        let snapshot = LimitsSnapshot(generatedAt: now, providers: [:], errors: [], layout: fixture.layout)
        let claude = try XCTUnwrap(try LimitsSnapshot.decode(from: try snapshot.encode()).layout?.providers.first)

        XCTAssertEqual(try XCTUnwrap(claude.rows.first { $0.id == "claude.weekly" }).resourceKeys, ["weekly"])
        XCTAssertNil(try XCTUnwrap(claude.rows.first { $0.id == "claude.session" }).resourceKeys)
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

    /// A metric the user hid on the Mac must not draw on the phone, but it still has to reach the
    /// phone's Customize list so it can be turned back on. Regression: the phone drew rows the Mac's
    /// dashboard never showed (a hidden "Devin Daily", an "Argon Weekly" with no data).
    func testHiddenMetricTravelsToThePhoneButStaysOffTheDashboard() throws {
        let fixture = try Fixture(now: now, week: week)
        fixture.store.setMetricEnabled("claude.extra", false)

        let claude = try XCTUnwrap(fixture.layout.providers.first { $0.id == "claude" })
        let extra = try XCTUnwrap(claude.rows.first { $0.id == "claude.extra" })
        XCTAssertFalse(extra.isOnDashboard)
        XCTAssertFalse(claude.alwaysVisible.contains { $0.id == "claude.extra" })
        XCTAssertEqual(claude.rows(in: .always).map(\.id), ["claude.session", "claude.extra", "claude.today"])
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

    /// The phone's Customize switch reaches the Mac: turning a metric off removes it from the Mac's
    /// dashboard without losing its place, and turning it back on puts it back in that place.
    func testWriteTurnsAMetricOffAndBackOn() throws {
        let fixture = try Fixture(now: now, week: week)
        var write = fixture.layout
        let index = try XCTUnwrap(write.providers[0].rows.firstIndex { $0.id == "claude.extra" })
        write.providers[0].rows[index].enabled = false

        guard case .applied(let hidden) = fixture.apply(write) else { return XCTFail("expected applied") }
        XCTAssertFalse(fixture.store.isMetricEnabled("claude.extra"))
        XCTAssertFalse(hidden.providers[0].alwaysVisible.contains { $0.id == "claude.extra" })

        var restore = hidden
        let restoreIndex = try XCTUnwrap(restore.providers[0].rows.firstIndex { $0.id == "claude.extra" })
        restore.providers[0].rows[restoreIndex].enabled = true

        guard case .applied(let shown) = fixture.apply(restore) else { return XCTFail("expected applied") }
        XCTAssertTrue(fixture.store.isMetricEnabled("claude.extra"))
        XCTAssertEqual(shown.providers[0].alwaysVisible.map(\.id), ["claude.session", "claude.extra", "claude.today"])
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

    /// A layout from a Mac that predates the per-metric flag carries no `enabled`: every row it sent
    /// is one it drew, so the phone must keep drawing them.
    func testRowWithoutEnabledFlagReadsAsShown() throws {
        let json = #"""
        {"schema":"openusage.limits.v1","generatedAt":"2026-12-07T00:00:00.000Z","providers":{},"errors":[],
         "layout":{"revision":3,"settings":{"meterStyle":"used","resetDisplay":"relative","alwaysShowPacing":false},
         "providers":[{"id":"devin","displayName":"Devin","enabled":true,"expanded":false,
         "rows":[{"id":"devin.daily","title":"Daily","placement":"onDemand","pinned":false,"kind":"meter","warningFlame":false,"headline":"—"},
                 {"id":"devin.weekly","title":"Weekly","placement":"always","pinned":true,"kind":"meter","warningFlame":false,"enabled":false,"headline":"90% left"}]}]}}
        """#
        let layout = try XCTUnwrap(try LimitsSnapshot.decode(from: Data(json.utf8)).layout)
        let provider = try XCTUnwrap(layout.providers.first)

        XCTAssertEqual(provider.onDemand.map(\.id), ["devin.daily"])
        XCTAssertTrue(provider.alwaysVisible.isEmpty)
        XCTAssertEqual(provider.rows(in: .always).map(\.id), ["devin.weekly"])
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

        init(now: Date, week: TimeInterval, descriptors: [WidgetDescriptor] = MockData.descriptors) throws {
            let suiteName = "OpenUsageTests.LayoutSync.\(UUID().uuidString)"
            let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
            defaults.removePersistentDomain(forName: suiteName)

            let registry = WidgetRegistry(providers: MockData.providers, descriptors: descriptors)
            let enablement = ProviderEnablementStore(defaults: defaults)
            enablement.setEnabled(true, for: "claude")
            enablement.setEnabled(true, for: "codex")
            enablement.setEnabled(true, for: "cursor")

            let store = LayoutStore(
                registry: registry,
                defaults: defaults,
                storageKey: "layout",
                defaultMetricIDs: descriptors.map(\.id),
                defaultPinnedMetricIDs: [],
                defaultExpandedMetricIDs: [],
                isProviderEnabled: { enablement.isEnabled($0) }
            )
            store.expandedMetricIDs = ["claude.weekly"]
            store.setPinned(true, for: "claude.session")

            let runtime = TestProviderRuntime(
                provider: MockData.claude,
                descriptors: descriptors.filter { $0.providerID == "claude" },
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
