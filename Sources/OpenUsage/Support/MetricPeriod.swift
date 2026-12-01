import Foundation

/// Canonical usage-window lengths in milliseconds, defined once and shared by the providers so the
/// same window (5h session, 1 day, 7 days, 30-day billing cycle) isn't re-spelled as a magic number
/// in each mapper.
enum MetricPeriod {
    static let sessionMs = 5 * 60 * 60 * 1000
    static let dayMs = 24 * 60 * 60 * 1000
    static let weekMs = 7 * dayMs
    static let monthMs = 30 * dayMs

    /// A calendar week: a 7-day window with a day's slack either side, so a provider that reports
    /// 6d23h or 7d1h still reads as weekly.
    static func isWeek(_ ms: Int) -> Bool { ms >= 6 * dayMs && ms <= 8 * dayMs }

    /// A calendar month: 28–31 days plus a day's slack, because providers report the real month length
    /// rather than a flat 30 days (Mistral sends 31, for one). Nothing between a week and a month
    /// matches either test.
    static func isMonth(_ ms: Int) -> Bool { ms >= 27 * dayMs && ms <= 32 * dayMs }
}
