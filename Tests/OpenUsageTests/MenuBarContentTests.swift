import XCTest
@testable import OpenUsage

/// Covers `MenuBarContentBuilder`: it resolves pinned provider groups into Text groups (order, labels,
/// and values preserved) and Bars entries (bounded metrics only, first four in order), and reports empty
/// when nothing is pinned.
@MainActor
final class MenuBarContentTests: XCTestCase {
    func testEmptyWhenNoGroups() {
        let content = MenuBarContentBuilder.build(groups: [], data: { $0.sample })
        XCTAssertTrue(content.isEmpty)
        XCTAssertTrue(content.bars.isEmpty)
    }

    func testTextGroupsPreserveOrderLabelsAndValues() {
        let m1 = percent("a.m1", "Session", 97)
        let m2 = percent("a.m2", "Weekly", 12)
        let b1 = percent("b.m1", "Total", 50)
        let content = MenuBarContentBuilder.build(groups: [group("a", m1, m2), group("b", b1)], data: { $0.sample })

        XCTAssertEqual(content.groups.map(\.providerID), ["a", "b"])
        XCTAssertEqual(content.groups[0].metrics.map(\.id), ["a.m1", "a.m2"])
        XCTAssertEqual(content.groups[0].metrics[0].label, "Session")
        XCTAssertEqual(content.groups[0].metrics[0].value, m1.sample.valueText)
        XCTAssertEqual(content.groups[1].metrics.map(\.id), ["b.m1"])
    }

    func testBarsIncludeBoundedMetricsAndDropUnbounded() {
        // A bounded dollar metric has a fill, so it belongs in Bars. An unbounded value (raw spend,
        // no limit) has no fill and is dropped.
        let content = MenuBarContentBuilder.build(
            groups: [group("a",
                percent("a.pct", "Pct", 40),
                boundedDollars("a.credits", "Credits", used: 12000, limit: 18000),
                unbounded("a.spend", "Spend"))],
            data: { $0.sample }
        )

        XCTAssertEqual(content.groups[0].metrics.map(\.id), ["a.pct", "a.credits", "a.spend"])  // Text: all
        XCTAssertEqual(content.bars.map(\.id), ["a.pct", "a.credits"])                          // Bars: bounded only
    }

    func testBarsCappedToFourInOrder() {
        let content = MenuBarContentBuilder.build(
            groups: [
                group("a", percent("a.m1", "M1", 10), percent("a.m2", "M2", 20)),
                group("b", percent("b.m1", "M1", 30), percent("b.m2", "M2", 40)),
                group("c", percent("c.m1", "M1", 50), percent("c.m2", "M2", 60))
            ],
            data: { $0.sample }
        )

        XCTAssertEqual(content.bars.count, 4)
        XCTAssertEqual(content.bars.map(\.id), ["a.m1", "a.m2", "b.m1", "b.m2"])
    }

    func testNoDataMetricsDropFromStrip() {
        // The strip is dynamic: a pinned metric without data vanishes instead of rendering "—", and
        // the surviving pin renders alone (full size). A provider whose pins all lack data
        // contributes no icon at all.
        let content = MenuBarContentBuilder.build(
            groups: [
                group("a", percent("a.live", "Session", 41), noDataPercent("a.dark", "Weekly")),
                group("b", noDataPercent("b.nd", "ND"))
            ],
            data: { $0.sample }
        )

        XCTAssertEqual(content.groups.map(\.providerID), ["a"])
        XCTAssertEqual(content.groups[0].metrics.map(\.id), ["a.live"])
        XCTAssertEqual(content.bars.map(\.id), ["a.live"])
    }

    func testAllPinsWithoutDataFallBackToAppIcon() {
        let content = MenuBarContentBuilder.build(
            groups: [group("a", noDataPercent("a.nd", "ND"))],
            data: { $0.sample }
        )
        XCTAssertTrue(content.isEmpty)
    }

    func testAccessibilityTextSummarizesGroups() {
        let content = MenuBarContentBuilder.build(
            groups: [group("a", percent("a.m1", "Session", 41), percent("a.m2", "Weekly", 12))],
            data: { $0.sample }
        )
        XCTAssertEqual(content.accessibilityText, "A Session 41%, Weekly 12%")
    }

    func testTrayLabelsShortenLongTimeWindows() {
        let content = MenuBarContentBuilder.build(
            groups: [group("a", percent("a.today", "Today", 5), percent("a.month", "Last 30 Days", 80))],
            data: { $0.sample }
        )
        XCTAssertEqual(content.groups[0].metrics.map(\.label), ["T", "M"])
    }

    func testBoundedTrayValuesStayUnitAware() {
        // Percent meters still read as percentages, while bounded dollars/counts keep their natural
        // unit in the strip instead of collapsing to "used / limit" percentages.
        let usage = percent("a.usage", "Usage", 67)
        let credits = boundedDollars("a.credits", "Credits", used: 12000, limit: 18000)
        let requests = boundedCount("a.requests", "Requests", used: 412, limit: 500)
        let spend = unbounded("a.spend", "Spend")   // unbounded $42
        let content = MenuBarContentBuilder.build(groups: [group("a", usage, credits, requests, spend)], data: { $0.sample })

        XCTAssertEqual(content.groups[0].metrics.map(\.value), ["67%", "$12K", "412", "$42"])
    }

    // Compact-notation rules for tray values (abbreviation, decimal rounding) are pinned exactly in
    // MetricFormatterTests — the strip only relays MetricFormatter output.

    // MARK: - Used-up weekly and monthly quotas

    func testExhaustedWeeklyQuotaHidesUntilTheWindowRefills() {
        // A used-up weekly pin leaves the strip; the refresh after the quota resets brings it back on
        // its own, with no settings change and no timer of its own.
        let spent = weekly("a.weekly", "Weekly", used: 100)
        XCTAssertTrue(MenuBarContentBuilder.build(groups: [group("a", spent)], data: { $0.sample }).isEmpty)

        let refilled = weekly("a.weekly", "Weekly", used: 12)
        let back = MenuBarContentBuilder.build(groups: [group("a", refilled)], data: { $0.sample })
        XCTAssertEqual(back.groups.first?.metrics.map(\.id), ["a.weekly"])
    }

    func testExhaustedQuotaHidesTheWholeProviderSegment() {
        // The strip hides the provider, not just the spent row: its other pins would keep reading as if
        // the provider had room, and its bars would still advertise a fill. A neighbour keeps its slot.
        let content = MenuBarContentBuilder.build(
            groups: [
                group("a", weekly("a.weekly", "Weekly", used: 100), percent("a.session", "Session", 40)),
                group("b", percent("b.session", "Session", 30))
            ],
            data: { $0.sample }
        )

        XCTAssertEqual(content.groups.map(\.providerID), ["b"])
        XCTAssertEqual(content.groups[0].metrics.map(\.id), ["b.session"])
        XCTAssertEqual(content.bars.map(\.id), ["b.session"])
    }

    func testExhaustedMonthlyQuotaHidesTheWholeProviderWithARealMonthLength() {
        // Mistral reports a 31-day month, not a flat 30, so the rule keys on the window's length
        // instead of one exact constant. The whole segment leaves and returns together.
        let spent = MenuBarContentBuilder.build(
            groups: [group("a", monthly("a.month", "API Allowance", used: 100, days: 31), percent("a.other", "Other", 40))],
            data: { $0.sample }
        )
        XCTAssertTrue(spent.isEmpty)

        let refilled = MenuBarContentBuilder.build(
            groups: [group("a", monthly("a.month", "API Allowance", used: 99, days: 31), percent("a.other", "Other", 40))],
            data: { $0.sample }
        )
        XCTAssertEqual(refilled.groups.first?.metrics.map(\.id), ["a.month", "a.other"])
    }

    func testExhaustedSessionAndDailyPinsKeepTheirProvider() {
        // Shorter windows are not hidden: a spent session or day is still the number worth seeing, and
        // the provider stays.
        let content = MenuBarContentBuilder.build(
            groups: [group("a",
                timedPercent("a.session", "Session", used: 100, periodMs: MetricPeriod.sessionMs),
                timedPercent("a.day", "Daily", used: 100, periodMs: MetricPeriod.dayMs))],
            data: { $0.sample }
        )
        XCTAssertEqual(content.groups.map(\.providerID), ["a"])
        XCTAssertEqual(content.groups[0].metrics.map(\.id), ["a.session", "a.day"])
    }

    func testUnderLimitAndUnboundedMonthlyRowsKeepTheirProvider() {
        // 99% is not used up, and a monthly row with no limit (a spend tally) has nothing to exhaust.
        var unboundedMonth = WidgetData(title: "Spend", icon: .providerMark("cursor"), kind: .dollars, used: 40, limit: nil)
        unboundedMonth.periodDurationMs = MetricPeriod.monthMs
        let content = MenuBarContentBuilder.build(
            groups: [group("a",
                monthly("a.month", "API Allowance", used: 99),
                descriptor("a.spend", "Spend", unboundedMonth))],
            data: { $0.sample }
        )
        XCTAssertEqual(content.groups.map(\.providerID), ["a"])
        XCTAssertEqual(content.groups[0].metrics.map(\.id), ["a.month", "a.spend"])
    }

    // MARK: - Fixtures

    private func group(_ providerID: String, _ metrics: WidgetDescriptor...) -> ProviderMetrics {
        let provider = Provider(
            id: providerID,
            displayName: providerID.uppercased(),
            icon: .providerMark("cursor")
        )
        return ProviderMetrics(provider: provider, metrics: metrics)
    }

    private func percent(_ id: String, _ label: String, _ used: Double) -> WidgetDescriptor {
        descriptor(id, label, WidgetData(title: label, icon: .providerMark("cursor"), kind: .percent, used: used, limit: 100))
    }

    private func boundedDollars(_ id: String, _ label: String, used: Double, limit: Double) -> WidgetDescriptor {
        descriptor(id, label, WidgetData(title: label, icon: .providerMark("cursor"), kind: .dollars, used: used, limit: limit))
    }

    private func boundedCount(_ id: String, _ label: String, used: Double, limit: Double) -> WidgetDescriptor {
        descriptor(id, label, WidgetData(title: label, icon: .providerMark("cursor"), kind: .count, used: used, limit: limit))
    }

    private func unbounded(_ id: String, _ label: String, _ used: Double = 42) -> WidgetDescriptor {
        descriptor(id, label, WidgetData(title: label, icon: .providerMark("cursor"), kind: .dollars, used: used, limit: nil))
    }

    private func noDataPercent(_ id: String, _ label: String) -> WidgetDescriptor {
        var sample = WidgetData(title: label, icon: .providerMark("cursor"), kind: .percent, used: 0, limit: 100)
        sample.hasData = false
        return descriptor(id, label, sample)
    }

    private func weekly(_ id: String, _ label: String, used: Double) -> WidgetDescriptor {
        timedPercent(id, label, used: used, periodMs: MetricPeriod.weekMs)
    }

    private func monthly(_ id: String, _ label: String, used: Double, days: Int = 30) -> WidgetDescriptor {
        timedPercent(id, label, used: used, periodMs: days * MetricPeriod.dayMs)
    }

    private func timedPercent(_ id: String, _ label: String, used: Double, periodMs: Int) -> WidgetDescriptor {
        var sample = WidgetData(title: label, icon: .providerMark("cursor"), kind: .percent, used: used, limit: 100)
        sample.periodDurationMs = periodMs
        return descriptor(id, label, sample)
    }

    private func descriptor(_ id: String, _ label: String, _ sample: WidgetData) -> WidgetDescriptor {
        WidgetDescriptor(
            id: id,
            providerID: String(id.prefix { $0 != "." }),
            metricLabel: label,
            sample: sample
        )
    }
}
