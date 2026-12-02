import Foundation

enum QoderUsageMapper {
    static let monthlyPeriodMs = 30 * 24 * 60 * 60 * 1_000

    /// Maps the daemon's `daemon.get_usage_info` payload (`{usage: {...}}`) to one credit meter.
    static func map(_ body: Data) throws -> (plan: String?, lines: [MetricLine]) {
        guard let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let usage = root["usage"] as? [String: Any] else {
            throw QoderError.invalidResponse
        }
        guard let quota = usage["userQuota"] as? [String: Any],
              let used = number(quota["used"]),
              let limit = number(quota["total"]),
              limit > 0 else {
            throw QoderError.noQuota
        }

        let unit = (quota["unit"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = (unit?.isEmpty == false ? unit : nil) ?? "credits"
        // `expiresAt` is epoch milliseconds — the instant the quota window refills.
        let resetsAt = (usage["expiresAt"] as? NSNumber)
            .map { Date(timeIntervalSince1970: $0.doubleValue / 1_000) }
        let roundedUsed = (used * 100).rounded() / 100

        let line = MetricLine.progress(
            label: "Plan Credits",
            used: roundedUsed,
            limit: limit,
            format: .count(suffix: suffix),
            resetsAt: resetsAt,
            periodDurationMs: monthlyPeriodMs
        )
        return (prettifyPlan(usage["userType"] as? String), [line])
    }

    /// `personal_professional_trial` → "Personal Professional Trial".
    static func prettifyPlan(_ userType: String?) -> String? {
        guard let userType, !userType.isEmpty else { return nil }
        return userType
            .split(whereSeparator: { $0 == "_" || $0 == "-" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private static func number(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { return n.doubleValue }
        return nil
    }
}
