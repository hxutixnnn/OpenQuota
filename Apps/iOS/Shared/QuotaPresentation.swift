import Foundation
import OpenQuotaCore
import SwiftUI

enum QuotaSeverity {
    case normal, warning, critical

    init(utilization: Double?) {
        switch utilization ?? 0 {
        case 0.9...: self = .critical
        case 0.75...: self = .warning
        default: self = .normal
        }
    }

    var color: Color {
        switch self {
        case .normal: Color(uiColor: .systemBlue)
        case .warning: Color(uiColor: .systemYellow)
        case .critical: Color(uiColor: .systemRed)
        }
    }

    var wireName: String {
        switch self {
        case .normal: "normal"
        case .warning: "warning"
        case .critical: "critical"
        }
    }
}

struct QuotaRow: Identifiable {
    let id: String
    let title: String
    let headline: String
    let fractionUsed: Double?
    let severity: QuotaSeverity
    let resetsAt: Date?
    let isBalance: Bool
    let percentLeft: Int?
    /// The bare number of a count or dollar row ("12,076"), nil when the row is a percentage.
    let countValue: String?
    /// What the number counts ("Credits used"), nil when the row is a percentage.
    let countCaption: String?

    var isDepleted: Bool { percentLeft == 0 }

    init(key: String, resource: LimitsSnapshot.Resource) {
        id = key
        title = Self.title(from: key)
        isBalance = resource.kind == .balance
        fractionUsed = resource.utilization.map { min(1, max(0, $0)) }
        severity = QuotaSeverity(utilization: resource.utilization)
        resetsAt = resource.resetsAt
        percentLeft = resource.utilization.map { Int(((1 - min(1, max(0, $0))) * 100).rounded()) }
        let counted = percentLeft == nil ? (resource.available ?? resource.used) : nil
        countValue = counted.map { Self.bareNumber($0, unit: resource.unit) }
        countCaption = counted.map { _ in Self.caption(unit: resource.unit, isAvailable: resource.available != nil) }
        if let left = percentLeft {
            headline = "\(left)% left"
        } else if let value = resource.available ?? resource.used {
            headline = Self.format(value, unit: resource.unit)
        } else {
            headline = "—"
        }
    }

    static func title(from key: String) -> String {
        var result = ""
        for character in key {
            if character.isUppercase, !result.isEmpty { result.append(" ") }
            result.append(result.isEmpty ? Character(character.uppercased()) : character)
        }
        return result
    }

    private static func bareNumber(_ value: Double, unit: String) -> String {
        switch unit {
        case "usd": value.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
        case "percent": "\(Int(value.rounded()))%"
        default: value.formatted(.number.precision(.fractionLength(0...1)))
        }
    }

    private static func caption(unit: String, isAvailable: Bool) -> String {
        switch unit {
        case "usd": isAvailable ? "Balance" : "Spent"
        case "count", "percent": isAvailable ? "Left" : "Used"
        default: "\(unit.capitalized) \(isAvailable ? "left" : "used")"
        }
    }

    static func format(_ value: Double, unit: String) -> String {
        switch unit {
        case "usd": value.formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
        case "percent": "\(Int(value.rounded()))%"
        default: "\(value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
        }
    }

    var resetText: String? {
        guard let resetsAt else { return nil }
        let seconds = resetsAt.timeIntervalSinceNow
        return seconds > 0 ? "Resets in \(Self.duration(seconds))" : "Resetting"
    }

    /// Countdown without the "Resets in" prefix, for tight spots.
    var shortReset: String? {
        guard let resetsAt else { return nil }
        let seconds = resetsAt.timeIntervalSinceNow
        return seconds > 0 ? Self.duration(seconds) : "now"
    }

    /// Local wall-clock time of the reset, with the weekday when it is not today.
    var resetClock: String? {
        guard let resetsAt, resetsAt.timeIntervalSinceNow > 0 else { return nil }
        return Calendar.current.isDateInToday(resetsAt)
            ? resetsAt.formatted(date: .omitted, time: .shortened)
            : resetsAt.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    private static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(max(1, minutes))m" }
        if minutes < 24 * 60 { return "\(minutes / 60)h \(minutes % 60)m" }
        return "\(minutes / (24 * 60))d \(minutes % (24 * 60) / 60)h"
    }
}

struct ProviderRows: Identifiable {
    let id: String
    let name: String
    let plan: String?
    let stale: Bool
    let rows: [QuotaRow]

    /// The tightest consumption quota, shown as the provider's headline ring.
    var primary: QuotaRow? {
        rows.filter { $0.fractionUsed != nil }.max { ($0.fractionUsed ?? 0) < ($1.fractionUsed ?? 0) } ?? rows.first
    }

    /// The same rows in the order the app's dashboard draws them: the layout rows shown on the
    /// dashboard (Always Visible, then On Demand), then anything the layout doesn't name (an older Mac,
    /// a hidden metric, a metric that exports no limits) where it already was.
    func ordered(by provider: LimitsLayout.Provider) -> ProviderRows {
        let order = (provider.alwaysVisible + provider.onDemand)
            .flatMap { $0.resourceKeys ?? [] }
        guard !order.isEmpty else { return self }
        let rank = Dictionary(
            order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first }
        )
        let rows = self.rows.enumerated().sorted { lhs, rhs in
            let (l, r) = (rank[lhs.element.id] ?? Int.max, rank[rhs.element.id] ?? Int.max)
            return l == r ? lhs.offset < rhs.offset : l < r
        }.map(\.element)
        return ProviderRows(id: id, name: name, plan: plan, stale: stale, rows: rows)
    }

    var isDepleted: Bool { rows.contains { $0.isDepleted } }

    var hasPercentMeter: Bool { rows.contains { $0.fractionUsed != nil } }

    /// Up to `limit` quota rows for a widget: the tightest ones when there are more than fit, shown in
    /// their natural order. Providers with no percentage meter fall back to their count rows.
    func trackers(limit: Int) -> [QuotaRow] {
        let metered = rows.filter { $0.fractionUsed != nil }
        let pool = metered.isEmpty ? rows : metered
        guard pool.count > limit else { return pool }
        let tightest = Set(pool.sorted { ($0.fractionUsed ?? 0) > ($1.fractionUsed ?? 0) }.prefix(limit).map(\.id))
        return pool.filter { tightest.contains($0.id) }
    }
}

extension LimitsSnapshot {
    /// Resource-derived rows for the widgets and the layout-less fallback. The dashboard never uses
    /// this ordering: the Mac's `layout` decides provider order, visibility and the Always/On Demand
    /// split. This is alphabetical only so the fallback is deterministic.
    var providerRows: [ProviderRows] {
        providers.map { id, provider in
            let rows = provider.resources
                .sorted { lhs, rhs in
                    let (l, r) = (lhs.value.windowSeconds ?? .infinity, rhs.value.windowSeconds ?? .infinity)
                    return l == r ? lhs.key < rhs.key : l < r
                }
                .map { QuotaRow(key: $0.key, resource: $0.value) }
            return ProviderRows(id: id, name: provider.displayName, plan: provider.plan, stale: provider.stale, rows: rows)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

struct QuotaBar: View {
    let row: QuotaRow
    var height: CGFloat = 6
    var animated = false
    @State private var filled = false

    private var remaining: Double { 1 - (row.fractionUsed ?? 1) }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(row.isDepleted ? AnyShapeStyle(row.severity.color.opacity(0.22)) : AnyShapeStyle(.fill.tertiary))
                Capsule().fill(row.fractionUsed == nil ? Color.gray : row.severity.color)
                    .frame(width: proxy.size.width * (animated && !filled ? 0 : remaining))
            }
        }
        .frame(height: height)
        .animation(.smooth(duration: 0.6), value: row.fractionUsed)
        .onAppear { if animated { withAnimation(.smooth(duration: 0.6)) { filled = true } } }
    }
}

struct QuotaRing: View {
    let row: QuotaRow
    var lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle().stroke(row.isDepleted ? row.severity.color.opacity(0.3) : Color.gray.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: 1 - (row.fractionUsed ?? 1))
                .stroke(row.severity.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
    }
}
