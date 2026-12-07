import OpenQuotaCore
import SwiftUI

/// One dashboard row, drawn from the Mac's finished copy. `kind` picks the anatomy:
/// - meter: title + warning (with the flame when the Mac set it), capsule meter with the pace tick,
///   then headline left / trailing right on one baseline.
/// - text: title left, the Mac's value right, optional subtitle beneath it.
/// - chart: title + sparkline from the Mac's points, with its source note.
///
/// Strings are rendered exactly as received: no reformatting, translating or recomputing. `fill` and
/// `tick` arrive already framed by the Mac's Used/Left setting.
struct MetricRowView: View {
    let row: LimitsLayout.Row
    /// True when this text row sits directly under another text row (Mac's condensed cluster rule).
    var condensedTop = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var stacked: Bool { dynamicTypeSize.isAccessibilitySize }
    private var severity: MeterSeverity? { MeterSeverity(wire: row.severity) }

    var body: some View {
        Group {
            switch row.kind {
            case .meter: meterRow
            case .text: textRow
            case .chart: chartRow
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RowMetrics.rowHorizontalPadding)
        .padding(.top, topPadding)
        .padding(.bottom, bottomPadding)
    }

    private var isMeter: Bool { row.kind == .meter }

    private var topPadding: CGFloat {
        if isMeter { return RowMetrics.barRowPadding }
        if row.kind == .text, condensedTop { return RowMetrics.condensedTextRowTopPadding }
        return RowMetrics.textRowPadding
    }

    private var bottomPadding: CGFloat {
        isMeter ? RowMetrics.barRowPadding : RowMetrics.textRowPadding
    }

    // MARK: - Meter

    private var meterRow: some View {
        VStack(alignment: .leading, spacing: RowMetrics.rowInnerSpacing) {
            meterLabelLine
            MeterBar(fill: row.fill, severity: severity, tick: row.tick)
            meterReadingLine
        }
    }

    @ViewBuilder
    private var meterLabelLine: some View {
        if stacked {
            VStack(alignment: .leading, spacing: 2) {
                titleLabel
                warningContent
            }
        } else {
            HStack(spacing: 6) {
                titleLabel
                Spacer(minLength: 8)
                warningContent
            }
        }
    }

    private var titleLabel: some View {
        Text(row.title)
            .rowLabelFont()
            .foregroundStyle(.primary)
            .lineLimit(1)
    }

    @ViewBuilder
    private var warningContent: some View {
        if row.warningFlame || row.warning != nil {
            HStack(spacing: 3) {
                if row.warningFlame {
                    Image(systemName: "flame.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.meterFill(severity))
                        .accessibilityHidden(true)
                }
                if let warning = row.warning {
                    Text(warning)
                        .rowSupportingFont()
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var meterReadingLine: some View {
        if stacked {
            VStack(alignment: .leading, spacing: 2) {
                headlineLabel
                trailingLabel
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                headlineLabel
                Spacer(minLength: 8)
                trailingLabel
            }
            .lineLimit(1)
        }
    }

    @ViewBuilder
    private var headlineLabel: some View {
        if let headline = row.headline {
            Text(headline)
                .rowSupportingFont()
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var trailingLabel: some View {
        if let trailing = row.trailing {
            Text(trailing)
                .rowSupportingFont()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    // MARK: - Text

    @ViewBuilder
    private var textRow: some View {
        if stacked {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title).rowTextLabelFont().foregroundStyle(.primary).lineLimit(1)
                valueColumn
            }
        } else {
            HStack(alignment: .center, spacing: 10) {
                Text(row.title)
                    .rowTextLabelFont()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 12)
                valueColumn
            }
        }
    }

    private var valueColumn: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let headline = row.headline {
                Text(headline)
                    .rowSupportingFont()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            if let subtitle = row.subtitle {
                Text(subtitle)
                    .rowSubtitleFont()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .multilineTextAlignment(.trailing)
    }

    // MARK: - Chart

    private var chartRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(row.title)
                    .rowTextLabelFont()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                LayoutSparkline(points: row.points ?? [], title: row.title)
            }
            if let note = row.note {
                Text(note)
                    .planBadgeFont()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }
}

/// The Mac's full-width capsule meter. The fill is a flat severity color, a non-zero fraction keeps at
/// least one bar-height of width, and the even-pace tick rides in an overlay so it pokes above and
/// below the bar without thickening it.
struct MeterBar: View {
    let fill: Double?
    let severity: MeterSeverity?
    let tick: Double?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                if let fill, fill > 0 {
                    Capsule()
                        .fill(Theme.meterFill(severity))
                        .frame(width: fillWidth(track: proxy.size.width, fraction: fill))
                }
            }
            .overlay(alignment: .leading) {
                if let tick {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(Color.primary.opacity(0.55))
                        .frame(
                            width: RowMetrics.paceTickWidth,
                            height: RowMetrics.meterHeight + RowMetrics.paceTickOverhang
                        )
                        .offset(x: tickOffset(track: proxy.size.width, fraction: tick))
                }
            }
        }
        .frame(height: RowMetrics.meterHeight)
        .accessibilityHidden(true)
    }

    private func fillWidth(track: CGFloat, fraction: Double) -> CGFloat {
        max(RowMetrics.meterHeight, track * min(max(fraction, 0), 1))
    }

    private func tickOffset(track: CGFloat, fraction: Double) -> CGFloat {
        let centered = track * min(max(fraction, 0), 1) - RowMetrics.paceTickWidth / 2
        return min(max(centered, 0), max(track - RowMetrics.paceTickWidth, 0))
    }
}

/// The Usage Trend bars: the Mac's 18pt strip, right-aligned and capped between 90 and 150pt, with a
/// visible floor so a small non-zero day never disappears.
struct LayoutSparkline: View {
    let points: [LimitsLayout.ChartPoint]
    let title: String

    private static let maxChartWidth: CGFloat = 150
    private static let minChartWidth: CGFloat = 90
    private static let minBarWidth: CGFloat = 2

    var body: some View {
        let peak = max(1, points.map(\.value).max() ?? 1)
        HStack(alignment: .bottom, spacing: 1) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(Theme.meterFill(.normal))
                    .frame(minWidth: Self.minBarWidth, maxWidth: .infinity)
                    .frame(height: barHeight(point.value, peak: peak))
            }
        }
        .frame(minWidth: Self.minChartWidth, maxWidth: Self.maxChartWidth)
        .frame(height: RowMetrics.trendChartHeight, alignment: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private func barHeight(_ value: Double, peak: Double) -> CGFloat {
        let height = RowMetrics.trendChartHeight
        guard value > 0 else { return 2 }
        return max(height * 0.18, height * min(1, value / peak))
    }

    private var accessibilityLabel: String {
        guard !points.isEmpty else { return "\(title): no data" }
        let peak = points.max { $0.value < $1.value }
        let range = "\(points[0].label) to \(points[points.count - 1].label)"
        return "\(title): \(points.count) days, \(range), peak \(peak?.valueLabel ?? "")"
    }
}
