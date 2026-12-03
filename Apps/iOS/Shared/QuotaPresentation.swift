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
        case .normal: .blue
        case .warning: .yellow
        case .critical: .red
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

    init(key: String, resource: LimitsSnapshot.Resource) {
        id = key
        title = Self.title(from: key)
        isBalance = resource.kind == .balance
        fractionUsed = resource.utilization.map { min(1, max(0, $0)) }
        severity = QuotaSeverity(utilization: resource.utilization)
        resetsAt = resource.resetsAt
        if let utilization = resource.utilization {
            headline = "\(Int(((1 - min(1, max(0, utilization))) * 100).rounded()))% left"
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

    static func format(_ value: Double, unit: String) -> String {
        switch unit {
        case "usd": value.formatted(.currency(code: "USD"))
        case "percent": "\(Int(value.rounded()))%"
        default: "\(value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
        }
    }

    var resetText: String? {
        guard let resetsAt else { return nil }
        let seconds = resetsAt.timeIntervalSinceNow
        guard seconds > 0 else { return "Resetting" }
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "Resets in \(max(1, minutes))m" }
        if minutes < 24 * 60 { return "Resets in \(minutes / 60)h \(minutes % 60)m" }
        return "Resets in \(minutes / (24 * 60))d \(minutes % (24 * 60) / 60)h"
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
}

extension LimitsSnapshot {
    /// Claude, Codex, Cursor first, then everything else alphabetically (same order as the Mac app).
    var providerRows: [ProviderRows] {
        let pinned = ["claude", "codex", "cursor"]
        return providers.map { id, provider in
            let rows = provider.resources
                .sorted { lhs, rhs in
                    let (l, r) = (lhs.value.windowSeconds ?? .infinity, rhs.value.windowSeconds ?? .infinity)
                    return l == r ? lhs.key < rhs.key : l < r
                }
                .map { QuotaRow(key: $0.key, resource: $0.value) }
            return ProviderRows(id: id, name: provider.displayName, plan: provider.plan, stale: provider.stale, rows: rows)
        }
        .sorted { lhs, rhs in
            let (l, r) = (pinned.firstIndex(of: lhs.id), pinned.firstIndex(of: rhs.id))
            switch (l, r) {
            case let (l?, r?): return l < r
            case (_?, nil): return true
            case (nil, _?): return false
            default: return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }
}

struct QuotaBar: View {
    let row: QuotaRow

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.fill.tertiary)
                Capsule().fill(row.fractionUsed == nil ? Color.gray : row.severity.color)
                    .frame(width: proxy.size.width * (1 - (row.fractionUsed ?? 1)))
            }
        }
        .frame(height: 6)
    }
}

struct QuotaRing: View {
    let row: QuotaRow
    var lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle().stroke(row.fractionUsed ?? 0 >= 1 ? row.severity.color.opacity(0.35) : Color.gray.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: 1 - (row.fractionUsed ?? 1))
                .stroke(row.severity.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}
