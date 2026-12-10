import Foundation

/// DeepSeek's peak clock for its hosted models (V4.1 Flash and V4 Pro): token prices double during
/// peak hours and halve off-peak, so on OpenCode Go a DeepSeek request burns twice the allowance at
/// peak. Peak is 01:00-04:00 and 06:00-10:00 UTC, Monday through Friday; every other hour —
/// including weekends — is off-peak. DeepSeek also excludes Chinese public holidays, which this
/// weekday clock does not model (no holiday calendar ships with the app).
enum DeepSeekPeakHours {
    /// The badge line's label, shared with the `opencode.peak` widget descriptor so the two can't drift.
    static let lineLabel = "DeepSeek Peak"

    /// Peak windows as UTC hour ranges [start, end).
    private static let peakWindowsUTC: [(start: Int, end: Int)] = [(1, 4), (6, 10)]

    private static var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    static func isPeak(at date: Date) -> Bool {
        let calendar = utcCalendar
        let weekday = calendar.component(.weekday, from: date)
        // Calendar weekday: 1 = Sunday … 7 = Saturday, so Monday-Friday is 2...6.
        guard (2...6).contains(weekday) else { return false }
        let hour = calendar.component(.hour, from: date)
        return peakWindowsUTC.contains { hour >= $0.start && hour < $0.end }
    }

    /// The first instant after `date` where the peak state flips: the next window boundary on a
    /// UTC weekday. Scanning eight days always reaches a Monday-Friday boundary.
    static func nextTransition(after date: Date) -> Date {
        let calendar = utcCalendar
        let dayStart = calendar.startOfDay(for: date)
        for dayOffset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: dayStart) else { continue }
            let weekday = calendar.component(.weekday, from: day)
            guard (2...6).contains(weekday) else { continue }
            let boundaries = peakWindowsUTC.flatMap { [$0.start, $0.end] }.sorted()
            for hour in boundaries {
                guard let candidate = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                      candidate > date
                else { continue }
                return candidate
            }
        }
        // Unreachable: any eight-day span contains a weekday boundary after `date`.
        return date.addingTimeInterval(24 * 60 * 60)
    }

    /// The status row for the OpenCode card: the current state with its Go burn multiplier, and a
    /// countdown to the next flip. Baked at refresh time like other badge copy; the 5-minute
    /// refresh cadence keeps the countdown honest.
    static func line(at date: Date) -> MetricLine {
        let peak = isPeak(at: date)
        let transition = nextTransition(after: date)
        let countdown = Formatters.compactDuration(transition.timeIntervalSince(date))
        let subtitle = countdown.map { peak ? "Ends in \($0)" : "Starts in \($0)" }
        return .badge(
            label: lineLabel,
            text: peak ? "Peak · 2×" : "Off-peak · 1×",
            colorHex: peak ? "#F59E0B" : "#A3A3A3",
            subtitle: subtitle
        )
    }
}
