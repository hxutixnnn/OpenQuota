import SwiftUI
import XCTest
@testable import OpenUsage

@MainActor
final class FireworksProviderTests: XCTestCase {
    private struct Ledger: HTTPClient {
        var summary: String
        func send(_ request: HTTPRequest) async throws -> HTTPResponse {
            XCTAssertEqual(request.headers["Authorization"], "Bearer demo")
            XCTAssertEqual(request.url.host, "api.fireworks.ai")
            if request.url.path == "/v1/accounts" {
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(
                    #"{"accounts":[{"name":"accounts/demo","createTime":"2026-03-11T08:53:50.555433Z"}]}"#.utf8))
            }
            XCTAssertEqual(request.url.path, "/v1/accounts/demo/billing/summary")
            XCTAssertTrue(request.url.absoluteString.contains("startTime=2026-03-11T08:53:50Z"))
            XCTAssertTrue(request.url.absoluteString.contains("endTime=2026-12-26T00:00:00Z"))
            return HTTPResponse(statusCode: 200, headers: [:], body: Data(summary.utf8))
        }
    }

    func testPrepaidLessLifetimeSpend() async throws {
        let summary = #"{"lineItems":[{"totalCost":{"currencyCode":"USD","units":"1"}},{"totalCost":{"currencyCode":"USD","nanos":250000000}}]}"#
        let client = FireworksUsageClient(http: Ledger(summary: summary))
        let date = try Date("2026-12-25T22:00:00Z", strategy: .iso8601)
        let value = try await client.balance(key: "demo", funded: 6, now: date)
        XCTAssertEqual(value, 4.75)
        let depleted = try await client.balance(key: "demo", funded: 1, now: date)
        XCTAssertEqual(depleted, 0)
    }

    func testInvalidSummaryDoesNotRestoreFullCredit() async throws {
        let date = try Date("2026-12-25T22:00:00Z", strategy: .iso8601)
        for summary in ["{}", #"{"lineItems":[{"totalCost":{"currencyCode":"EUR","units":"1"}}]}"#] {
            do {
                _ = try await FireworksUsageClient(http: Ledger(summary: summary))
                    .balance(key: "demo", funded: 6, now: date)
                XCTFail("Invalid ledger accepted")
            } catch {}
        }
    }
}
