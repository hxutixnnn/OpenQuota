import Foundation

/// Turns OpenAI's daily organization-cost buckets into the provider's four rows. OpenAI reports spend
/// in UTC day buckets, so Today / This Week / This Month are all UTC calendar windows (the week starts
/// Monday) and the trend is the same 31-day window the rest of the app draws.
enum OpenAIPlatformUsageMapper {
    /// The owner-approved display order: This Month, Usage Trend, Today, This Week.
    static func metricLines(from costs: [OpenAIPlatformDailyCost], now: Date) -> [MetricLine] {
        let todayKey = dayKey(now)
        let monthStartKey = dayKey(monthStart(before: now))
        let weekStartKey = dayKey(weekStart(before: now))

        var byDay: [String: Double] = [:]
        for cost in costs {
            byDay[cost.day, default: 0] += cost.amountUSD
        }

        func total(from startKey: String) -> Double {
            byDay.reduce(0) { partial, entry in
                guard entry.key >= startKey, entry.key <= todayKey else { return partial }
                return partial + entry.value
            }
        }

        var lines: [MetricLine] = [
            .values(label: "This Month", values: [.init(number: total(from: monthStartKey), kind: .dollars)])
        ]
        if let trend = trendLine(byDay: byDay, now: now) {
            lines.append(trend)
        }
        lines.append(.values(label: "Today", values: [.init(number: total(from: todayKey), kind: .dollars)]))
        lines.append(.values(label: "This Week", values: [.init(number: total(from: weekStartKey), kind: .dollars)]))
        return lines
    }

    /// The first bucket the provider needs to request: whichever is earlier, the UTC month start or
    /// 30 days before today. That covers This Month and the 31-point trend in one request.
    static func costsStartTime(now: Date) -> Date {
        let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: calendar.startOfDay(for: now))
            ?? calendar.startOfDay(for: now)
        return min(monthStart(before: now), thirtyDaysAgo)
    }

    /// Enough daily buckets to span `costsStartTime(now:)` through today, with a floor of 31 and a
    /// generous ceiling so a clock or calendar oddity can't ask for an unbounded page.
    static func costsLimit(now: Date) -> Int {
        let start = costsStartTime(now: now)
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: start, to: today).day ?? 30
        return min(max(31, days + 1), 62)
    }

    /// Parse one costs page. The response is validated at this boundary: a missing timestamp, results
    /// list, amount, currency, or numeric value is a malformed page, not a silent zero. Empty
    /// `results: []` is valid and means a measured `$0` for that day.
    static func costPage(from body: Data) throws -> OpenAIPlatformCostPage {
        guard let root = ProviderParse.jsonObject(body) else {
            throw OpenAIPlatformUsageError.invalidResponse
        }
        guard let rawBuckets = root["data"] as? [[String: Any]] else {
            throw OpenAIPlatformUsageError.malformedPage("data is not an array of buckets")
        }

        var costs: [OpenAIPlatformDailyCost] = []
        for bucket in rawBuckets {
            guard let start = ProviderParse.number(bucket["start_time"]),
                  start.isFinite,
                  (0...maxUnixSeconds).contains(start) else {
                throw OpenAIPlatformUsageError.malformedPage("bucket start_time is missing or invalid")
            }
            let day = dayKey(Date(timeIntervalSince1970: start))
            var amount = 0.0
            guard let results = bucket["results"] as? [[String: Any]] else {
                throw OpenAIPlatformUsageError.malformedPage("bucket results is missing or not an array")
            }
            for result in results {
                guard let amountObject = result["amount"] as? [String: Any] else {
                    throw OpenAIPlatformUsageError.malformedPage("cost result amount is missing")
                }
                guard let value = ProviderParse.number(amountObject["value"]), value.isFinite else {
                    throw OpenAIPlatformUsageError.malformedPage("cost result amount.value is missing or not numeric")
                }
                guard let currency = amountObject["currency"] as? String,
                      !currency.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw OpenAIPlatformUsageError.malformedPage("cost result currency is missing or not a string")
                }
                // The costs endpoint is documented in USD. A non-USD line (if one ever appears) is
                // filtered out rather than failing the page, so a mixed bucket still sums its USD rows.
                guard currency.caseInsensitiveCompare("usd") == .orderedSame else {
                    continue
                }
                amount += value
            }
            costs.append(OpenAIPlatformDailyCost(day: day, amountUSD: amount))
        }

        guard let rawHasMore = root["has_more"] as? NSNumber,
              CFGetTypeID(rawHasMore) == CFBooleanGetTypeID() else {
            throw OpenAIPlatformUsageError.malformedPage("has_more is missing or not a JSON boolean")
        }
        let hasMore = rawHasMore.boolValue
        let nextPage: String?
        if root["next_page"] == nil || root["next_page"] is NSNull {
            nextPage = nil
        } else if let page = root["next_page"] as? String {
            guard !page.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw OpenAIPlatformUsageError.malformedPage("next_page is empty")
            }
            nextPage = page
        } else {
            throw OpenAIPlatformUsageError.malformedPage("next_page is not a string")
        }
        if hasMore, nextPage == nil {
            throw OpenAIPlatformUsageError.malformedPage("has_more is true but next_page is missing")
        }
        return OpenAIPlatformCostPage(costs: costs, hasMore: hasMore, nextPage: nextPage)
    }

    /// A plausible Unix-seconds bound for a daily bucket (year 9999). Keeps a garbage timestamp from
    /// flowing into calendar math or a `Date` far outside the API's domain.
    private static let maxUnixSeconds: Double = 253_402_300_799

    private static func trendLine(byDay: [String: Double], now: Date) -> MetricLine? {
        guard byDay.values.contains(where: { $0 > 0 }) else { return nil }

        let today = calendar.startOfDay(for: now)
        let points: [MetricChartPoint] = (0...30).reversed().compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let value = max(0, byDay[dayKey(date)] ?? 0)
            return MetricChartPoint(
                value: value,
                label: monthDayLabel(date),
                valueLabel: MetricFormatter.number(value, kind: .dollars, style: .row)
            )
        }
        return .chart(label: "Usage Trend", points: points, note: "Organization spend by UTC day")
    }

    /// UTC midnight on the first of the current month.
    private static func monthStart(before now: Date) -> Date {
        var components = calendar.dateComponents([.year, .month], from: now)
        components.day = 1
        return calendar.date(from: components) ?? calendar.startOfDay(for: now)
    }

    /// UTC midnight on the Monday of the current week. Calendar weekday is 1 = Sunday … 7 = Saturday.
    private static func weekStart(before now: Date) -> Date {
        let today = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: today)
        let daysSinceMonday = (weekday + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: today) ?? today
    }

    static func dayKey(_ date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    /// The chart's axis label must follow the bucket's UTC day, not the Mac's local day — otherwise a
    /// US-Pacific evening would label a UTC midnight bucket as the previous date.
    private static func monthDayLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate("MMM d")
        return formatter.string(from: date)
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()
}
