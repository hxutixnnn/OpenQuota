import Foundation
@testable import OpenUsage

enum OpenAIPlatformTestDates {
    static func date(_ value: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)!
        return formatter.date(from: value) ?? Date(timeIntervalSince1970: 0)
    }
}

func openAIPlatformDate(_ value: String) -> Date {
    OpenAIPlatformTestDates.date(value)
}

func openAIPlatformUnix(_ day: String) -> Int {
    Int(OpenAIPlatformTestDates.date("\(day)T00:00:00Z").timeIntervalSince1970)
}

func openAIPlatformBucket(_ day: String, amounts: [Any]) -> [String: Any] {
    [
        "object": "bucket",
        "start_time": openAIPlatformUnix(day),
        "end_time": openAIPlatformUnix(day) + 86_400,
        "results": amounts.map { amount in
            [
                "object": "organization.costs.result",
                "amount": ["value": amount, "currency": "usd"],
                "line_item": NSNull(),
                "project_id": NSNull()
            ]
        }
    ]
}

func openAIPlatformPage(
    _ buckets: [[String: Any]],
    hasMore: Bool = false,
    nextPage: String? = nil
) -> [String: Any] {
    [
        "object": "page",
        "data": buckets,
        "has_more": hasMore,
        "next_page": nextPage ?? NSNull()
    ]
}

func openAIPlatformData(_ object: [String: Any]) -> Data {
    (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
}

func openAIPlatformJSONResponse(_ object: [String: Any], status: Int = 200) -> HTTPResponse {
    HTTPResponse(statusCode: status, headers: [:], body: openAIPlatformData(object))
}
