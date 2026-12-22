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

    /// Parse one costs page. Buckets with malformed timestamps are skipped; every USD result in a
    /// bucket is summed, and non-USD results are ignored because the row is dollar-denominated.
    static func costPage(from body: Data) -> OpenAIPlatformCostPage? {
        guard let root = ProviderParse.jsonObject(body) else { return nil }
        guard let rawBuckets = root["data"] as? [[String: Any]] else { return nil }

        var costs: [OpenAIPlatformDailyCost] = []
        for bucket in rawBuckets {
            guard let start = ProviderParse.number(bucket["start_time"]), start.isFinite else { continue }
            let day = dayKey(Date(timeIntervalSince1970: start))
            var amount = 0.0
            for result in bucket["results"] as? [[String: Any]] ?? [] {
                guard let amountObject = result["amount"] as? [String: Any] else { continue }
                let currency = (amountObject["currency"] as? String)?.lowercased()
                guard currency == nil || currency == "usd" else { continue }
                if let value = ProviderParse.number(amountObject["value"]) {
                    amount += value
                }
            }
            costs.append(OpenAIPlatformDailyCost(day: day, amountUSD: amount))
        }

        let hasMore = ProviderParse.bool(root["has_more"]) ?? false
        let nextPage: String?
        if let page = root["next_page"] as? String {
            nextPage = page.nilIfEmpty
        } else if let page = ProviderParse.number(root["next_page"]), page.isFinite {
            nextPage = String(Int(page))
        } else {
            nextPage = nil
        }
        return OpenAIPlatformCostPage(costs: costs, hasMore: hasMore, nextPage: nextPage)
    }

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
