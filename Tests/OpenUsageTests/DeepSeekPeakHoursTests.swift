import XCTest
@testable import OpenUsage

/// DeepSeek's peak clock: 01:00-04:00 and 06:00-10:00 UTC, Monday-Friday. All dates are UTC
/// (2026-12-07 is a Monday, 2026-12-11 a Friday, 2026-12-12 a Saturday, 2026-12-14 a Monday).
final class DeepSeekPeakHoursTests: XCTestCase {
    private func date(_ iso: String) -> Date {
        OpenUsageISO8601.date(from: iso)!
    }

    func testPeakWindowsOnMonday() {
        let cases: [(String, Bool)] = [
            ("2026-12-07T00:59:00Z", false),
            ("2026-12-07T01:00:00Z", true),
            ("2026-12-07T03:59:00Z", true),
            ("2026-12-07T04:00:00Z", false),
            ("2026-12-07T05:59:00Z", false),
            ("2026-12-07T06:00:00Z", true),
            ("2026-12-07T09:59:00Z", true),
            ("2026-12-07T10:00:00Z", false),
            ("2026-12-07T23:00:00Z", false)
        ]
        for (iso, expected) in cases {
            XCTAssertEqual(DeepSeekPeakHours.isPeak(at: date(iso)), expected, iso)
        }
    }

    func testWeekendsAreOffPeakAtWednesdaysPeakTimes() {
        XCTAssertTrue(DeepSeekPeakHours.isPeak(at: date("2026-12-11T02:00:00Z")), "Friday 02:00 UTC")
        XCTAssertFalse(DeepSeekPeakHours.isPeak(at: date("2026-12-12T02:00:00Z")), "Saturday 02:00 UTC")
        XCTAssertFalse(DeepSeekPeakHours.isPeak(at: date("2026-12-13T07:00:00Z")), "Sunday 07:00 UTC")
    }

    func testNextTransitionWithinAndAcrossDays() {
        let cases: [(String, String)] = [
            ("2026-12-07T00:30:00Z", "2026-12-07T01:00:00Z"),
            ("2026-12-07T02:00:00Z", "2026-12-07T04:00:00Z"),
            ("2026-12-07T04:00:00Z", "2026-12-07T06:00:00Z"),
            ("2026-12-07T07:30:00Z", "2026-12-07T10:00:00Z"),
            ("2026-12-07T10:00:00Z", "2026-12-08T01:00:00Z"),
            ("2026-12-11T10:00:00Z", "2026-12-14T01:00:00Z"),
            ("2026-12-12T15:00:00Z", "2026-12-14T01:00:00Z")
        ]
        for (from, expected) in cases {
            XCTAssertEqual(DeepSeekPeakHours.nextTransition(after: date(from)), date(expected), from)
        }
    }

    func testLineReportsPeakWithCountdownToFlip() {
        guard case let .badge(label, text, _, subtitle) =
            DeepSeekPeakHours.line(at: date("2026-12-07T01:30:00Z"))
        else { return XCTFail("peak line is not a badge") }
        XCTAssertEqual(label, DeepSeekPeakHours.lineLabel)
        XCTAssertEqual(text, "Peak · 2×")
        XCTAssertEqual(subtitle, "Ends in 2h 30m")
    }

    func testLineReportsOffPeakWithCountdownToFlip() {
        guard case let .badge(_, text, _, subtitle) =
            DeepSeekPeakHours.line(at: date("2026-12-07T05:00:00Z"))
        else { return XCTFail("off-peak line is not a badge") }
        XCTAssertEqual(text, "Off-peak · 1×")
        XCTAssertEqual(subtitle, "Starts in 1h")
    }

    func testLineOverWeekendCountsDownToMonday() {
        guard case let .badge(_, text, _, subtitle) =
            DeepSeekPeakHours.line(at: date("2026-12-11T11:00:00Z"))
        else { return XCTFail("weekend line is not a badge") }
        XCTAssertEqual(text, "Off-peak · 1×")
        XCTAssertEqual(subtitle, "Starts in 2d 14h")
    }
}
