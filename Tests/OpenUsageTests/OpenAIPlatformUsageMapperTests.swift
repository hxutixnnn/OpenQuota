import XCTest
@testable import OpenUsage

final class OpenAIPlatformUsageMapperTests: XCTestCase {
    func testCostPageSumsEveryUSDResultAndAcceptsStringAmounts() throws {
        let rawBucket: [String: Any] = [
            "start_time": openAIPlatformUnix("2026-12-01"),
            "results": [
                ["amount": ["value": 1.25, "currency": "usd"]],
                ["amount": ["value": "2.5", "currency": "USD"]],
                ["amount": ["value": 99, "currency": "eur"]]
            ]
        ]
        let parsed = try OpenAIPlatformUsageMapper.costPage(from: openAIPlatformData(openAIPlatformPage([rawBucket])))

        XCTAssertEqual(parsed.costs, [OpenAIPlatformDailyCost(day: "2026-12-01", amountUSD: 3.75)])
        XCTAssertFalse(parsed.hasMore)
        XCTAssertNil(parsed.nextPage)
    }

    func testCostPageKeepsEmptyBucketAsZero() throws {
        let parsed = try OpenAIPlatformUsageMapper.costPage(from: openAIPlatformData(openAIPlatformPage([
            openAIPlatformBucket("2026-12-01", amounts: [])
        ])))

        XCTAssertEqual(parsed.costs, [OpenAIPlatformDailyCost(day: "2026-12-01", amountUSD: 0)])
    }

    func testCostPageParsesPagination() throws {
        let parsed = try OpenAIPlatformUsageMapper.costPage(from: openAIPlatformData(openAIPlatformPage(
            [openAIPlatformBucket("2026-12-01", amounts: [1])], hasMore: true, nextPage: "p2"
        )))

        XCTAssertTrue(parsed.hasMore)
        XCTAssertEqual(parsed.nextPage, "p2")
    }

    func testCostPageRejectsMalformedBuckets() {
        assertMalformed(
            openAIPlatformPage([["results": []]]),
            reason: "bucket start_time is missing or invalid"
        )
        assertMalformed(
            openAIPlatformPage([["start_time": openAIPlatformUnix("2026-12-01")]]),
            reason: "bucket results is missing or not an array"
        )
        assertMalformed(
            openAIPlatformPage([[
                "start_time": openAIPlatformUnix("2026-12-01"),
                "results": ["not a result object"]
            ]]),
            reason: "bucket results is missing or not an array"
        )
        assertMalformed(
            openAIPlatformPage([[
                "start_time": openAIPlatformUnix("2026-12-01"),
                "results": [["amount": "not an object"]]
            ]]),
            reason: "cost result amount is missing"
        )
        assertMalformed(
            openAIPlatformPage([[
                "start_time": openAIPlatformUnix("2026-12-01"),
                "results": [["amount": ["currency": "usd"]]]
            ]]),
            reason: "cost result amount.value is missing or not numeric"
        )
    }

    func testCostPageRejectsMissingOrNonStringCurrency() {
        assertMalformed(
            openAIPlatformPage([[
                "start_time": openAIPlatformUnix("2026-12-01"),
                "results": [["amount": ["value": 1]]]
            ]]),
            reason: "cost result currency is missing or not a string"
        )
        assertMalformed(
            openAIPlatformPage([[
                "start_time": openAIPlatformUnix("2026-12-01"),
                "results": [["amount": ["value": 1, "currency": ""]]]
            ]]),
            reason: "cost result currency is missing or not a string"
        )
        assertMalformed(
            openAIPlatformPage([[
                "start_time": openAIPlatformUnix("2026-12-01"),
                "results": [["amount": ["value": 1, "currency": 840]]]
            ]]),
            reason: "cost result currency is missing or not a string"
        )
    }

    func testCostPageRejectsInvalidPaginationMetadata() {
        assertMalformed(
            openAIPlatformPage([openAIPlatformBucket("2026-12-01", amounts: [1])], hasMore: true),
            reason: "has_more is true but next_page is missing"
        )
        assertMalformed(
            openAIPlatformPage([openAIPlatformBucket("2026-12-01", amounts: [1])], hasMore: true, nextPage: ""),
            reason: "next_page is empty"
        )

        var numericCursor = openAIPlatformPage(
            [openAIPlatformBucket("2026-12-01", amounts: [1])],
            hasMore: true
        )
        numericCursor["next_page"] = 123
        assertMalformed(numericCursor, reason: "next_page is not a string")

        var missingHasMore = openAIPlatformPage([openAIPlatformBucket("2026-12-01", amounts: [1])])
        missingHasMore.removeValue(forKey: "has_more")
        assertMalformed(missingHasMore, reason: "has_more is missing or not a JSON boolean")

        var numericHasMore = openAIPlatformPage(
            [openAIPlatformBucket("2026-12-01", amounts: [1])],
            hasMore: true,
            nextPage: "p2"
        )
        numericHasMore["has_more"] = 0
        assertMalformed(numericHasMore, reason: "has_more is missing or not a JSON boolean")
    }

    func testMetricLinesUseUTCWindowsAndBuildTrend() throws {
        let now = openAIPlatformDate("2026-12-09T12:00:00Z")
        let costs = [
            OpenAIPlatformDailyCost(day: "2026-11-08", amountUSD: 99),
            OpenAIPlatformDailyCost(day: "2026-11-09", amountUSD: 1),
            OpenAIPlatformDailyCost(day: "2026-11-30", amountUSD: 2),
            OpenAIPlatformDailyCost(day: "2026-12-01", amountUSD: 3),
            OpenAIPlatformDailyCost(day: "2026-12-07", amountUSD: 4),
            OpenAIPlatformDailyCost(day: "2026-12-08", amountUSD: 5),
            OpenAIPlatformDailyCost(day: "2026-12-09", amountUSD: 6)
        ]

        let lines = OpenAIPlatformUsageMapper.metricLines(from: costs, now: now)

        XCTAssertEqual(lines.map(\.label), ["This Month", "Usage Trend", "Today", "This Week"])
        XCTAssertEqual(dollars(lines, "Today"), 6)
        XCTAssertEqual(dollars(lines, "This Week"), 15)
        XCTAssertEqual(dollars(lines, "This Month"), 18)

        let points = try XCTUnwrap(chartPoints(lines))
        XCTAssertEqual(points.count, 31)
        XCTAssertEqual(points.first?.value, 1)
        XCTAssertEqual(points.last?.value, 6)
        XCTAssertEqual(points[21].value, 2)
        XCTAssertEqual(points[22].value, 3)
    }

    func testIdleWindowShowsMeasuredZerosAndNoTrend() {
        let lines = OpenAIPlatformUsageMapper.metricLines(
            from: [OpenAIPlatformDailyCost(day: "2026-12-09", amountUSD: 0)],
            now: openAIPlatformDate("2026-12-09T12:00:00Z")
        )

        XCTAssertEqual(lines.map(\.label), ["This Month", "Today", "This Week"])
        XCTAssertEqual(dollars(lines, "Today"), 0)
        XCTAssertEqual(dollars(lines, "This Week"), 0)
        XCTAssertEqual(dollars(lines, "This Month"), 0)
        XCTAssertNil(chartPoints(lines))
    }

    func testTrendDropsDataOlderThanThirtyDays() throws {
        let lines = OpenAIPlatformUsageMapper.metricLines(
            from: [
                OpenAIPlatformDailyCost(day: "2026-11-08", amountUSD: 99),
                OpenAIPlatformDailyCost(day: "2026-12-09", amountUSD: 1)
            ],
            now: openAIPlatformDate("2026-12-09T12:00:00Z")
        )

        let points = try XCTUnwrap(chartPoints(lines))
        XCTAssertEqual(points.count, 31)
        XCTAssertEqual(points.map(\.value).reduce(0, +), 1)
    }

    func testCostWindowCoversMonthAndTrend() {
        let now = openAIPlatformDate("2026-12-09T12:00:00Z")
        XCTAssertEqual(
            OpenAIPlatformUsageMapper.costsStartTime(now: now),
            openAIPlatformDate("2026-11-09T00:00:00Z")
        )
        XCTAssertEqual(OpenAIPlatformUsageMapper.costsLimit(now: now), 31)
    }

    private func assertMalformed(
        _ object: [String: Any],
        reason: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        do {
            _ = try OpenAIPlatformUsageMapper.costPage(from: openAIPlatformData(object))
            XCTFail("expected malformed page: \(reason)", file: file, line: line)
        } catch let error as OpenAIPlatformUsageError {
            guard case .malformedPage(let actual) = error else {
                return XCTFail("unexpected error \(error)", file: file, line: line)
            }
            XCTAssertEqual(actual, reason, file: file, line: line)
        } catch {
            XCTFail("unexpected error \(error)", file: file, line: line)
        }
    }

    private func dollars(_ lines: [MetricLine], _ label: String) -> Double? {
        guard case .values(_, let values, _, _, _, _) = lines.first(where: { $0.label == label }) else {
            return nil
        }
        return values.first(where: { $0.kind == .dollars })?.number
    }

    private func chartPoints(_ lines: [MetricLine]) -> [MetricChartPoint]? {
        guard case .chart(_, let points, _) = lines.first(where: { $0.label == "Usage Trend" }) else {
            return nil
        }
        return points
    }
}
