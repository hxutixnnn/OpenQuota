import XCTest
import OpenQuotaCore
@testable import OpenUsage

final class LocalLimitsAPITests: XCTestCase {
    private let fetchedAt = OpenUsageISO8601.date(from: "2026-07-13T01:39:30.000Z")!
    private let generatedAt = OpenUsageISO8601.date(from: "2026-07-13T01:40:00.000Z")!

    private func json(_ data: Data?) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(data)) as? [String: Any])
    }

    func testLimitsEnvelopeCarriesRawScalarsAndFreshnessWithoutUIPresentation() throws {
        let provider = Provider(id: "codex", displayName: "Codex", icon: .providerMark("codex"))
        let session = WidgetDescriptor.percent(id: "codex.session", provider: provider, title: "Session")
            .exportingLimit("session", unit: "percent")
        let credits = WidgetDescriptor.combined(
            id: "codex.credits", provider: provider, title: "Extra Usage", metricLabel: "Credits"
        )
        .exportingLimit("credits", kind: .balance, unit: "credits", source: .value(kind: .count, label: "credits"))
        .exportingLimit("creditValue", kind: .balance, unit: "usd", source: .value(kind: .dollars))
        let snapshot = ProviderSnapshot(
            providerID: "codex",
            displayName: "Codex",
            plan: "Pro 200",
            lines: [
                .progress(
                    label: "Session", used: 42, limit: 100, format: .percent,
                    resetsAt: OpenUsageISO8601.date(from: "2026-07-13T06:00:00.000Z"),
                    periodDurationMs: 18_000_000,
                    colorHex: "#ff0000"
                ),
                .values(label: "Credits", values: [
                    MetricValue(number: 32.84, kind: .dollars),
                    MetricValue(number: 821, kind: .count, label: "credits")
                ]),
                .chart(label: "Usage Trend", points: [], note: "UI only")
            ],
            refreshedAt: fetchedAt
        )
        let state = makeState(snapshot: snapshot, descriptors: [session, credits])

        let response = LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: state)
        let root = try json(response.body)
        let providerJSON = try XCTUnwrap((root["providers"] as? [String: Any])?["codex"] as? [String: Any])
        let resources = try XCTUnwrap(providerJSON["resources"] as? [String: Any])
        let sessionJSON = try XCTUnwrap(resources["session"] as? [String: Any])
        let creditsJSON = try XCTUnwrap(resources["credits"] as? [String: Any])

        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(root["schema"] as? String, "openusage.limits.v1")
        XCTAssertEqual(root["generatedAt"] as? String, "2026-07-13T01:40:00.000Z")
        XCTAssertEqual(providerJSON["plan"] as? String, "Pro 200")
        XCTAssertEqual(providerJSON["fetchedAt"] as? String, "2026-07-13T01:39:30.000Z")
        XCTAssertEqual(providerJSON["expiresAt"] as? String, "2026-07-13T01:44:30.000Z")
        XCTAssertEqual(providerJSON["stale"] as? Bool, false)
        XCTAssertEqual(sessionJSON["kind"] as? String, "consumption")
        XCTAssertEqual(sessionJSON["unit"] as? String, "percent")
        XCTAssertEqual(sessionJSON["used"] as? Double, 42)
        XCTAssertEqual(sessionJSON["limit"] as? Double, 100)
        XCTAssertEqual(sessionJSON["remaining"] as? Double, 58)
        XCTAssertEqual(try XCTUnwrap(sessionJSON["utilization"] as? Double), 0.42, accuracy: 0.000_001)
        XCTAssertEqual(sessionJSON["windowSeconds"] as? Double, 18_000)
        XCTAssertEqual(creditsJSON["kind"] as? String, "balance")
        XCTAssertEqual(creditsJSON["available"] as? Double, 821)
        XCTAssertNotNil(resources["creditValue"])
        XCTAssertNil(resources["Usage Trend"])
        XCTAssertNil(sessionJSON["color"])
        XCTAssertNil(sessionJSON["subtitle"])
        XCTAssertNil(sessionJSON["label"])

        var expiredState = state
        expiredState.generatedAt = fetchedAt.addingTimeInterval(RefreshSetting.interval)
        let expiredRoot = try json(LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: expiredState).body)
        let expiredProviders = try XCTUnwrap(expiredRoot["providers"] as? [String: Any])
        let expiredProvider = try XCTUnwrap(expiredProviders["codex"] as? [String: Any])
        XCTAssertEqual(expiredProvider["stale"] as? Bool, true)
    }

    func testUsageAndLimitsProjectTheSameRenderedSnapshot() throws {
        let provider = Provider(id: "codex", displayName: "Codex", icon: .providerMark("codex"))
        let session = WidgetDescriptor.percent(id: "codex.session", provider: provider, title: "Session")
            .exportingLimit("session", unit: "percent")
        let snapshot = ProviderSnapshot(
            providerID: "codex",
            displayName: "Codex",
            lines: [.progress(label: "Session", used: 73, limit: 100, format: .percent)],
            refreshedAt: fetchedAt
        )
        let state = makeState(snapshot: snapshot, descriptors: [session])

        let usage = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: XCTUnwrap(LocalUsageAPI.respond(method: "GET", path: "/v1/usage", state: state).body)
            ) as? [[String: Any]]
        )
        let usageLine = try XCTUnwrap((usage.first?["lines"] as? [[String: Any]])?.first)
        let limitsRoot = try json(LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: state).body)
        let limitsProvider = try XCTUnwrap((limitsRoot["providers"] as? [String: Any])?["codex"] as? [String: Any])
        let limitsSession = try XCTUnwrap((limitsProvider["resources"] as? [String: Any])?["session"] as? [String: Any])

        XCTAssertEqual(usageLine["used"] as? Double, 73)
        XCTAssertEqual(limitsSession["used"] as? Double, 73)
    }

    func testCoreDecodesTheMacLimitsResponse() throws {
        let provider = Provider(id: "codex", displayName: "Codex", icon: .providerMark("codex"))
        let session = WidgetDescriptor.percent(id: "codex.session", provider: provider, title: "Session")
            .exportingLimit("session", unit: "percent")
        let credits = WidgetDescriptor.combined(
            id: "codex.credits", provider: provider, title: "Credits", metricLabel: "Credits"
        ).exportingLimit("credits", kind: .balance, unit: "credits", source: .value(kind: .count))
        let reset = fetchedAt.addingTimeInterval(3_600)
        let expiry = fetchedAt.addingTimeInterval(7_200)
        let snapshot = ProviderSnapshot(
            providerID: "codex", displayName: "Codex",
            lines: [
                .progress(label: "Session", used: 42, limit: 100, format: .percent, resetsAt: reset),
                .values(label: "Credits", values: [MetricValue(number: 2, kind: .count, estimated: true)],
                        expiriesAt: [expiry, reset])
            ],
            refreshedAt: fetchedAt
        )
        var state = makeState(snapshot: snapshot, descriptors: [session, credits])
        state.enabledOrderedIDs.append("claude")
        state.errors["claude"] = "Not logged in"
        let response = LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: state)
        let decoded = try LimitsSnapshot.decode(from: XCTUnwrap(response.body))
        let codex = try XCTUnwrap(decoded.providers["codex"])
        let usage = try XCTUnwrap(codex.resources["session"])
        let balance = try XCTUnwrap(codex.resources["credits"])

        XCTAssertEqual(decoded.generatedAt, generatedAt)
        XCTAssertEqual(codex.fetchedAt, fetchedAt)
        XCTAssertEqual(codex.expiresAt, fetchedAt.addingTimeInterval(RefreshSetting.interval))
        XCTAssertNil(codex.plan)
        XCTAssertFalse(codex.stale)
        XCTAssertEqual(usage.kind, .consumption)
        XCTAssertEqual(usage.used, 42)
        XCTAssertEqual(usage.resetsAt, reset)
        XCTAssertEqual(balance.kind, .balance)
        XCTAssertEqual(balance.available, 2)
        XCTAssertEqual(balance.expiresAt, [reset, expiry])
        XCTAssertEqual(balance.estimated, true)
        XCTAssertNil(balance.limit)
        XCTAssertEqual(decoded.errors.first?.providerID, "claude")
        XCTAssertEqual(decoded.errors.first?.message, "Not logged in")
    }

    func testCoreRejectsUnsupportedSchemaAndInvalidTimestamp() {
        let unsupported = #"{"schema":"openusage.limits.v2","generatedAt":"2026-07-13T01:40:00.000Z","providers":{},"errors":[]}"#
        let invalid = #"{"schema":"openusage.limits.v1","generatedAt":"not a date","providers":{},"errors":[]}"#

        for (payload, key) in [(unsupported, "schema"), (invalid, "generatedAt")] {
            XCTAssertThrowsError(try LimitsSnapshot.decode(from: Data(payload.utf8))) { error in
                guard case DecodingError.dataCorrupted(let context) = error else {
                    return XCTFail("Expected a decoding error, got \(error)")
                }
                XCTAssertEqual(context.codingPath.map(\.stringValue), [key])
            }
        }
    }

    func testLimitsEncodingFailureIsNotAnEmptySuccess() throws {
        let provider = Provider(id: "codex", displayName: "Codex", icon: .providerMark("codex"))
        let session = WidgetDescriptor.percent(id: "codex.session", provider: provider, title: "Session")
            .exportingLimit("session", unit: "percent")
        let snapshot = ProviderSnapshot(
            providerID: "codex", displayName: "Codex",
            lines: [.progress(label: "Session", used: .infinity, limit: 100, format: .percent)],
            refreshedAt: fetchedAt
        )
        let state = makeState(snapshot: snapshot, descriptors: [session])
        let response = LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: state)

        XCTAssertEqual(response.status, 500)
        XCTAssertEqual(try json(response.body)["error"] as? String, "encoding_failed")
    }

    func testKnownProviderRouteUsesSameEnvelopeAndReportsMissingSnapshotAsEmpty() throws {
        var state = LocalUsageAPI.State(
            enabledOrderedIDs: [],
            knownIDs: ["codex"],
            snapshots: [:],
            generatedAt: generatedAt
        )
        // Known but never fetched → the shape never changes: 200 with an empty envelope.
        let pending = LocalUsageAPI.respond(method: "GET", path: "/v1/limits/codex", state: state)
        XCTAssertEqual(pending.status, 200)
        let pendingRoot = try json(pending.body)
        XCTAssertTrue((pendingRoot["providers"] as? [String: Any])?.isEmpty == true)
        XCTAssertEqual(LocalUsageAPI.respond(method: "GET", path: "/v1/limits/nope", state: state).status, 404)

        state.errors["codex"] = "Not logged in"
        let failed = LocalUsageAPI.respond(method: "GET", path: "/v1/limits/codex", state: state)
        let root = try json(failed.body)
        let errors = try XCTUnwrap(root["errors"] as? [[String: Any]])
        XCTAssertEqual(failed.status, 200)
        XCTAssertTrue((root["providers"] as? [String: Any])?.isEmpty == true)
        XCTAssertEqual(errors.first?["providerId"] as? String, "codex")
        XCTAssertEqual(errors.first?["message"] as? String, "Not logged in")
    }

    func testFlexibleConsumptionExportsUncappedValueWithoutInventingLimit() throws {
        let provider = Provider(id: "claude", displayName: "Claude", icon: .providerMark("claude"))
        let extra = WidgetDescriptor.boundedDollars(
            id: "claude.extra", provider: provider, title: "Extra Usage",
            metricLabel: "Extra usage spent", limit: 100
        ).exportingLimit("extraUsage", unit: "usd", source: .progressOrValue(kind: .dollars))
        let snapshot = ProviderSnapshot(
            providerID: "claude",
            displayName: "Claude",
            lines: [.values(label: "Extra usage spent", values: [MetricValue(number: 12.5, kind: .dollars)])],
            refreshedAt: fetchedAt
        )
        let resource = try limitResource("extraUsage", snapshot: snapshot, descriptors: [extra])

        XCTAssertEqual(resource["used"] as? Double, 12.5)
        XCTAssertNil(resource["limit"])
        XCTAssertNil(resource["remaining"])
        XCTAssertNil(resource["utilization"])
    }

    @MainActor
    func testCopilotPremiumCreditsExportsPersonalCountAndPaidPercent() throws {
        let credits = CopilotProvider().widgetDescriptors.first { $0.id == "copilot.premium" }!
        let personal = ProviderSnapshot(
            providerID: "copilot",
            displayName: "Copilot",
            plan: "Business",
            lines: [.values(label: "Credits", values: [MetricValue(number: 2111, kind: .count)])],
            refreshedAt: fetchedAt
        )
        let paid = ProviderSnapshot(
            providerID: "copilot",
            displayName: "Copilot",
            plan: "Pro",
            lines: [.progress(label: "Credits", used: 59, limit: 100, format: .percent)],
            refreshedAt: fetchedAt
        )

        let count = try limitResource("premiumCredits", snapshot: personal, descriptors: [credits])
        XCTAssertEqual(count["used"] as? Double, 2111)
        XCTAssertEqual(count["unit"] as? String, "credits")
        XCTAssertNil(count["limit"])

        let percent = try limitResource("premiumCredits", snapshot: paid, descriptors: [credits])
        XCTAssertEqual(percent["used"] as? Double, 59)
        XCTAssertEqual(percent["unit"] as? String, "percent")
        XCTAssertEqual(percent["limit"] as? Double, 100)
    }

    func testProgressResourceUnitFollowsRuntimeMetricFormat() throws {
        let provider = Provider(id: "cursor", displayName: "Cursor", icon: .providerMark("cursor"))
        let total = WidgetDescriptor.percent(
            id: "cursor.usage", provider: provider, title: "Total Usage", metricLabel: "Total usage"
        ).exportingLimit("totalUsage", unit: "percent")
        let snapshot = ProviderSnapshot(
            providerID: "cursor",
            displayName: "Cursor",
            lines: [.progress(
                label: "Total usage", used: 37, limit: 750,
                format: .count(suffix: "requests")
            )],
            refreshedAt: fetchedAt
        )
        let resource = try limitResource("totalUsage", snapshot: snapshot, descriptors: [total])

        XCTAssertEqual(resource["unit"] as? String, "requests")
        XCTAssertEqual(resource["used"] as? Double, 37)
        XCTAssertEqual(resource["limit"] as? Double, 750)
    }

    @MainActor
    func testAntigravityArgonWeeklyExportsSeparatelyAndIsOmittedWhenAbsent() throws {
        let descriptors = AntigravityProvider().widgetDescriptors
        let reset = OpenUsageISO8601.date(from: "2026-07-20T01:39:30.000Z")!
        var snapshot = ProviderSnapshot(
            providerID: "antigravity",
            displayName: "Antigravity",
            plan: "Pro",
            lines: [
                .progress(label: "Weekly", used: 10, limit: 100, format: .percent,
                          periodDurationMs: MetricPeriod.weekMs),
                .progress(label: "Argon Weekly", used: 75, limit: 100, format: .percent,
                          resetsAt: reset, periodDurationMs: MetricPeriod.weekMs)
            ],
            refreshedAt: fetchedAt
        )
        let argon = try limitResource("argonWeekly", snapshot: snapshot, descriptors: descriptors)
        let gemini = try limitResource("geminiWeekly", snapshot: snapshot, descriptors: descriptors)

        XCTAssertEqual(argon["unit"] as? String, "percent")
        XCTAssertEqual(argon["used"] as? Double, 75)
        XCTAssertEqual(argon["remaining"] as? Double, 25)
        XCTAssertEqual(argon["windowSeconds"] as? Double, 604_800)
        XCTAssertEqual(argon["resetsAt"] as? String, OpenUsageISO8601.string(from: reset))
        XCTAssertEqual(gemini["used"] as? Double, 10)

        // Older endpoints or accounts without the separate quota retain their existing resources.
        snapshot.lines.removeAll { $0.label == "Argon Weekly" }
        let state = makeState(snapshot: snapshot, descriptors: descriptors)
        let root = try json(LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: state).body)
        let provider = try XCTUnwrap((root["providers"] as? [String: Any])?["antigravity"] as? [String: Any])
        let resources = try XCTUnwrap(provider["resources"] as? [String: Any])
        XCTAssertEqual(Set(resources.keys), ["geminiWeekly"])
    }

    @MainActor
    func testMistralAllowanceMetersExportPercentResources() throws {
        let budget: [String: Any] = [
            "api_budget": [
                "usage_percentage": 2.4, "initial_budget": 25.5,
                "reset_at": "2026-08-01T00:00:00.000Z", "payg_enabled": false
            ],
            "vibe_budget": [
                "usage_percentage": 40, "initial_budget": 255,
                "reset_at": "2026-08-01T00:00:00.000Z", "payg_enabled": true
            ]
        ]
        let snapshot = ProviderSnapshot(
            providerID: "mistral",
            displayName: "Mistral",
            plan: "Individual",
            lines: MistralUsageMapper.budgetLines(from: budget),
            refreshedAt: fetchedAt
        )
        let state = makeState(snapshot: snapshot, descriptors: MistralProvider().widgetDescriptors)
        let root = try json(LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: state).body)
        let providerJSON = try XCTUnwrap((root["providers"] as? [String: Any])?["mistral"] as? [String: Any])
        let resources = try XCTUnwrap(providerJSON["resources"] as? [String: Any])

        XCTAssertEqual(Set(resources.keys), ["apiAllowance", "vibeStudioAllowance"])
        let api = try XCTUnwrap(resources["apiAllowance"] as? [String: Any])
        XCTAssertEqual(api["kind"] as? String, "consumption")
        XCTAssertEqual(api["unit"] as? String, "percent")
        XCTAssertEqual(api["used"] as? Double, 2.4)
        XCTAssertEqual(api["limit"] as? Double, 100)
        XCTAssertEqual(try XCTUnwrap(api["utilization"] as? Double), 0.024, accuracy: 0.000_001)
        XCTAssertEqual(api["resetsAt"] as? String, "2026-08-01T00:00:00.000Z")
        XCTAssertEqual(api["windowSeconds"] as? Double, 2_678_400)

        let vibe = try XCTUnwrap(resources["vibeStudioAllowance"] as? [String: Any])
        XCTAssertEqual(vibe["used"] as? Double, 40)
        XCTAssertEqual(vibe["remaining"] as? Double, 60)
        XCTAssertNil(resources["payg"])
    }

    @MainActor
    func testEveryProviderDeclaresTheApprovedPublicResourceKeys() {
        let defaults = UserDefaults(suiteName: "LocalLimitsAPITests.\(UUID().uuidString)")!
        let registry = WidgetRegistry.from(ProviderCatalog.make(defaults: defaults))
        let actual = registry.limitDescriptorsByProvider.mapValues { descriptors in
            Set(descriptors.flatMap(\.limitResources).map(\.key))
        }
        let expected: [String: Set<String>] = [
            "claude": ["session", "weekly", "sonnet", "fable", "extraUsage", "rateLimitResets"],
            "codex": ["session", "weekly", "spark", "sparkWeekly", "credits", "creditValue", "rateLimitResets"],
            "cursor": ["totalUsage", "grokBot", "autoUsage", "apiUsage", "onDemand", "requests", "credits"],
            "antigravity": ["geminiSession", "geminiWeekly", "argonWeekly", "nonGeminiSession", "nonGeminiWeekly", "promptCredits", "flowCredits"],
            "abacus": ["monthlyCredits"],
            "copilot": ["premiumCredits", "extraUsage", "orgCredits", "orgSpend", "chat", "completions"],
            "devin": ["daily", "weekly", "extraUsageBalance"],
            "grok": ["weekly"],
            "ollama": ["session", "weekly", "monthly", "purchasedCredits"],
            "opencode": ["session", "weekly", "monthly"],
            "openrouter": ["credits", "balance", "keyLimit"],
            "qoder": ["planCredits", "packCredits"],
            "mistral": ["apiAllowance", "vibeStudioAllowance"],
            "nebius": [],
            "typesafe": [],
            "zai": ["session", "weekly", "webSearches"]
        ]

        XCTAssertEqual(actual, expected)
    }

    private func makeState(snapshot: ProviderSnapshot, descriptors: [WidgetDescriptor]) -> LocalUsageAPI.State {
        LocalUsageAPI.State(
            enabledOrderedIDs: [snapshot.providerID],
            knownIDs: [snapshot.providerID],
            snapshots: [snapshot.providerID: snapshot],
            limitDescriptors: [snapshot.providerID: descriptors],
            generatedAt: generatedAt
        )
    }

    private func limitResource(
        _ key: String,
        snapshot: ProviderSnapshot,
        descriptors: [WidgetDescriptor]
    ) throws -> [String: Any] {
        let state = makeState(snapshot: snapshot, descriptors: descriptors)
        let root = try json(LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: state).body)
        let provider = try XCTUnwrap((root["providers"] as? [String: Any])?[snapshot.providerID] as? [String: Any])
        return try XCTUnwrap((provider["resources"] as? [String: Any])?[key] as? [String: Any])
    }
}
