import XCTest
@testable import OpenUsage

/// Covers merging `RetrieveUserQuotaSummary` bodies from both Cloud Code hosts and the completeness
/// check that describes a single body's coverage.
final class AntigravityQuotaSummaryMergeTests: XCTestCase {
    private func used(_ line: MetricLine?) -> Double? {
        guard case .progress(_, let used, _, _, _, _, _)? = line else { return nil }
        return used
    }

    private func resetsAt(_ line: MetricLine?) -> Date? {
        guard case .progress(_, _, _, _, let reset, _, _)? = line else { return nil }
        return reset
    }

    private let completeJSON = #"{"response":{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":1},{"bucketId":"gemini-weekly","remainingFraction":1},{"bucketId":"3p-5h","remainingFraction":1},{"bucketId":"3p-weekly","remainingFraction":1}]}]}}"#

    func testMergedSummariesTakeTheMostConsumedBucketPerID() {
        let first = #"{"groups":[{"buckets":[{"bucketId":"gemini-5h"},{"bucketId":"3p-5h","remainingFraction":0.5}]}]}"#
        let second = #"{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":0.75},{"bucketId":"3p-5h","remainingFraction":0.1}]}]}"#
        let lines = AntigravityUsageMapper.parseQuotaSummaries([Data(first.utf8), Data("not json".utf8), Data(second.utf8)])
        XCTAssertEqual(lines?.map(\.label), ["Session", "Claude"])
        XCTAssertEqual(lines?.map { used($0) }, [25, 90],
                       "hosts disagree: the smaller remaining fraction is the honest reading")
        XCTAssertNil(AntigravityUsageMapper.parseQuotaSummaries([Data("{}".utf8)]))
    }

    func testMergedSummariesTakeTheMostConsumedArgon() {
        let argon = { (fraction: Double) in
            #"{"groups":[{"displayName":"Gemini 4 Argon","buckets":[{"bucketId":"gemini-argon-wtu-weekly","window":"weekly","remainingFraction":\#(fraction)}]}]}"#
        }
        let lines = AntigravityUsageMapper.parseQuotaSummaries([Data(argon(0.6).utf8), Data(argon(0.1).utf8)])
        XCTAssertEqual(lines?.map(\.label), ["Argon Weekly"], "two hosts' Argon groups must not read as an ambiguous bucket")
        XCTAssertEqual(lines?.map { used($0) }, [90])
    }

    /// 2026-12-06: the weekly window reset while `cloudcode-pa` still served the previous window
    /// (27% left, reset Dec 8) and `daily-cloudcode-pa` served the new one (100% left, reset Dec 13).
    /// Keeping the most-consumed bucket hid the reset; the newest window must win.
    func testMergedSummariesPreferTheNewWindowWhenAHostLagsAcrossAReset() {
        let production = #"{"groups":[{"buckets":[{"bucketId":"gemini-weekly","remainingFraction":0.27193433,"resetTime":"2026-12-08T09:32:51Z","window":"weekly"},{"bucketId":"gemini-5h","remainingFraction":1,"resetTime":"2026-12-06T09:01:39Z","window":"5h"}]}]}"#
        let daily = #"{"groups":[{"buckets":[{"bucketId":"gemini-weekly","remainingFraction":1,"resetTime":"2026-12-13T04:01:41Z","window":"weekly"},{"bucketId":"gemini-5h","remainingFraction":1,"resetTime":"2026-12-06T09:01:41Z","window":"5h"}]}]}"#
        let now = OpenUsageISO8601.date(from: "2026-12-08T10:00:00Z")!
        let lines = AntigravityUsageMapper.parseQuotaSummaries([Data(production.utf8), Data(daily.utf8)], now: now)
        XCTAssertEqual(lines?.map(\.label), ["Session", "Weekly"])
        XCTAssertEqual(lines?.map { used($0) }, [0, 0], "the reset weekly window is empty, not 73% used")
        XCTAssertEqual(
            lines?.last.flatMap(resetsAt)?.timeIntervalSince1970,
            OpenUsageISO8601.date(from: "2026-12-13T04:01:41Z")?.timeIntervalSince1970,
            "the newer window's reset time travels with its reading"
        )
    }

    func testMergedSummariesTakeMostConsumedWithinOneWindow() {
        let production = #"{"groups":[{"buckets":[{"bucketId":"gemini-weekly","remainingFraction":0.5,"resetTime":"2026-12-13T04:01:39Z","window":"weekly"}]}]}"#
        let daily = #"{"groups":[{"buckets":[{"bucketId":"gemini-weekly","remainingFraction":1,"resetTime":"2026-12-13T04:01:41Z","window":"weekly"}]}]}"#
        let now = OpenUsageISO8601.date(from: "2026-12-08T10:00:00Z")!
        let lines = AntigravityUsageMapper.parseQuotaSummaries([Data(production.utf8), Data(daily.utf8)], now: now)
        XCTAssertEqual(lines?.map { used($0) }, [50],
                       "a two-second host skew is the same window, so the smaller fraction still wins")
    }

    func testMergedSummariesPreferTheNewestArgonWindow() {
        let argon = { (fraction: Double, reset: String) in
            #"{"groups":[{"displayName":"Gemini 4 Argon","buckets":[{"bucketId":"gemini-argon-wtu-weekly","window":"weekly","remainingFraction":\#(fraction),"resetTime":"\#(reset)"}]}]}"#
        }
        let now = OpenUsageISO8601.date(from: "2026-12-08T10:00:00Z")!
        let lines = AntigravityUsageMapper.parseQuotaSummaries([
            Data(argon(0.6, "2026-12-08T09:32:51Z").utf8),
            Data(argon(1, "2026-12-13T04:01:41Z").utf8)
        ], now: now)
        XCTAssertEqual(lines?.map { used($0) }, [0])
    }

    /// 2026-12-08: production and daily both reported still-active windows, but with reset times hours
    /// apart. The later reset time alone did not prove the earlier window had ended — treating it as
    /// newer discarded the daily host's real usage and the meters falsely read 100% remaining.
    func testMergedSummariesKeepMostConsumedReadingWhenDifferentResetTimesAreStillFuture() {
        let production = #"{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":1,"resetTime":"2026-12-08T17:53:24Z","window":"5h"},{"bucketId":"gemini-weekly","remainingFraction":1,"resetTime":"2026-12-15T09:32:51Z","window":"weekly"}]}]}"#
        let daily = #"{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":0.8934384,"resetTime":"2026-12-08T13:51:42Z","window":"5h"},{"bucketId":"gemini-weekly","remainingFraction":0.87572664,"resetTime":"2026-12-14T01:00:17Z","window":"weekly"}]}]}"#
        let now = OpenUsageISO8601.date(from: "2026-12-08T12:53:24Z")!
        let lines = AntigravityUsageMapper.parseQuotaSummaries([Data(production.utf8), Data(daily.utf8)], now: now)
        XCTAssertEqual(lines?.map(\.label), ["Session", "Weekly"])
        XCTAssertEqual(lines?.map { used($0) }, [11, 12],
                       "both windows are still active, so the smaller remaining fraction wins even across differing reset times")
        XCTAssertEqual(
            lines?.first.flatMap(resetsAt)?.timeIntervalSince1970,
            OpenUsageISO8601.date(from: "2026-12-08T13:51:42Z")?.timeIntervalSince1970,
            "the session reading keeps its own (daily) reset time"
        )
        XCTAssertEqual(
            lines?.last.flatMap(resetsAt)?.timeIntervalSince1970,
            OpenUsageISO8601.date(from: "2026-12-14T01:00:17Z")?.timeIntervalSince1970,
            "the weekly reading keeps its own (daily) reset time"
        )
    }

    func testIsCompleteSummaryNeedsAllFourUsableBuckets() {
        XCTAssertTrue(AntigravityUsageMapper.isCompleteSummary(Data(completeJSON.utf8)))
        let missingWeekly = #"{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":1},{"bucketId":"3p-5h","remainingFraction":1},{"bucketId":"3p-weekly","remainingFraction":1}]}]}"#
        XCTAssertFalse(AntigravityUsageMapper.isCompleteSummary(Data(missingWeekly.utf8)))
        let noFraction = #"{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":1},{"bucketId":"gemini-weekly"},{"bucketId":"3p-5h","remainingFraction":1},{"bucketId":"3p-weekly","remainingFraction":1}]}]}"#
        XCTAssertFalse(AntigravityUsageMapper.isCompleteSummary(Data(noFraction.utf8)))
        XCTAssertFalse(AntigravityUsageMapper.isCompleteSummary(Data("not json".utf8)))
        let weeklyInArgon = #"{"groups":[{"buckets":[{"bucketId":"gemini-5h","remainingFraction":1},{"bucketId":"3p-5h","remainingFraction":1},{"bucketId":"3p-weekly","remainingFraction":1}]},{"displayName":"Gemini 4 Argon","buckets":[{"bucketId":"gemini-weekly","window":"weekly","remainingFraction":1}]}]}"#
        XCTAssertFalse(AntigravityUsageMapper.isCompleteSummary(Data(weeklyInArgon.utf8)),
                       "a shared bucket id inside the Argon group is not a usable shared-pool window")
    }
}
