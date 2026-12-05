import Foundation

enum QoderUsageMapper {
    static let monthlyPeriodMs = 30 * 24 * 60 * 60 * 1_000

    /// Maps the daemon's `daemon.get_usage_info` payload (`{usage: {...}}`) to its credit meters.
    ///
    /// The account has two independent pools: the plan quota (`userQuota`) and the personal resource
    /// packs (`addOnQuota`, campaigns or purchases aggregated by the CLI). Either can be absent or
    /// drained while the other still holds credits, so each bucket is mapped on its own instead of
    /// failing the whole provider when the plan allowance reads zero.
    static func map(_ body: Data) throws -> (plan: String?, lines: [MetricLine]) {
        guard let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let usage = root["usage"] as? [String: Any] else {
            throw QoderError.invalidResponse
        }

        var lines: [MetricLine] = []
        if let quota = usage["userQuota"] as? [String: Any],
           let used = number(quota["used"]),
           let limit = number(quota["total"]), limit > 0 {
            // `expiresAt` is epoch milliseconds — the instant the quota window refills.
            let resetsAt = (usage["expiresAt"] as? NSNumber)
                .map { Date(timeIntervalSince1970: $0.doubleValue / 1_000) }
            lines.append(.progress(
                label: "Plan Credits",
                used: rounded(used),
                limit: limit,
                format: .count(suffix: suffix(quota)),
                resetsAt: resetsAt,
                periodDurationMs: monthlyPeriodMs
            ))
        }
        // The payload aggregates every pack into one bucket and carries no per-pack expiry, so the
        // row has no reset instant to count down to.
        if let addOn = usage["addOnQuota"] as? [String: Any],
           let used = number(addOn["used"]),
           let limit = number(addOn["total"]), limit > 0 {
            lines.append(.progress(
                label: "Pack Credits",
                used: rounded(used),
                limit: limit,
                format: .count(suffix: suffix(addOn))
            ))
        }
        guard !lines.isEmpty else { throw QoderError.noQuota }
        return (prettifyPlan(usage["userType"] as? String), lines)
    }

    private static func suffix(_ quota: [String: Any]) -> String {
        let unit = (quota["unit"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (unit?.isEmpty == false ? unit : nil) ?? "credits"
    }

    private static func rounded(_ value: Double) -> Double {
        (value * 100).rounded() / 100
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
