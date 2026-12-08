import SwiftUI
import WidgetKit

struct QuotaWidgetView: View {
    let entry: QuotaEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content.dynamicTypeSize(...DynamicTypeSize.large)
    }

    @ViewBuilder private var content: some View {
        if let provider = entry.provider ?? entry.providers.first, let primary = provider.primary {
            switch family {
            case .accessoryCircular: circular(provider, primary)
            case .accessoryRectangular: rectangular(provider)
            default: small(provider, primary)
            }
        } else {
            empty
        }
    }

    private var empty: some View {
        VStack(spacing: 4) {
            Image(systemName: entry.error == .notPaired ? "qrcode.viewfinder" : "wifi.exclamationmark")
            if family != .accessoryCircular {
                Text(entry.error == .notPaired ? "Open OpenQuota to pair" : "No data yet")
                    .font(.caption).multilineTextAlignment(.center)
            }
        }
    }

    private func circular(_ provider: ProviderRows, _ primary: QuotaRow) -> some View {
        Gauge(value: 1 - (primary.fractionUsed ?? 1)) {
            Text(String(provider.name.prefix(2)))
        } currentValueLabel: {
            Text(primary.headline.replacingOccurrences(of: " left", with: ""))
                .minimumScaleFactor(0.5)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .widgetAccentable()
    }

    private func rectangular(_ provider: ProviderRows) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                ProviderIcon(id: provider.id, size: 12).widgetAccentable()
                Text(provider.name).font(.caption.weight(.semibold)).lineLimit(1)
            }
            ForEach(provider.rows.filter { $0.fractionUsed != nil }.sorted { ($0.fractionUsed ?? 0) > ($1.fractionUsed ?? 0) }.prefix(2)) { row in
                if let used = row.fractionUsed {
                    Gauge(value: 1 - used) {
                        Text(row.title).lineLimit(1)
                    } currentValueLabel: {
                        Text(row.headline.replacingOccurrences(of: " left", with: ""))
                    }
                    .gaugeStyle(.accessoryLinearCapacity)
                    .font(.caption2)
                }
            }
        }
        .widgetAccentable()
    }

    private func small(_ provider: ProviderRows, _ primary: QuotaRow) -> some View {
        let rows = provider.trackers(limit: entry.trackers)
        return VStack(alignment: .leading, spacing: rows.count > 1 ? 8 : 6) {
            HStack(spacing: 4) {
                ProviderIcon(id: provider.id, size: 13).widgetAccentable()
                Text(provider.name).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                WidgetRefreshButton()
            }
            if rows.count > 1 { bars(rows) } else { ring(rows.first ?? primary) }
        }
    }

    private func ring(_ row: QuotaRow) -> some View {
        VStack(spacing: 6) {
            ZStack {
                QuotaRing(row: row, lineWidth: 8).widgetAccentable()
                VStack(spacing: 0) {
                    Text(row.percentLeft.map { "\($0)%" } ?? row.headline)
                        .font(.system(size: 17, weight: .bold).monospacedDigit()).minimumScaleFactor(0.6)
                        .foregroundStyle(row.isDepleted ? AnyShapeStyle(row.severity.color) : AnyShapeStyle(.primary))
                    if row.fractionUsed != nil {
                        Text(row.isDepleted ? "empty" : "left").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            Text(row.resetText ?? row.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                .minimumScaleFactor(0.8).frame(maxWidth: .infinity)
        }
    }

    /// Two trackers carry a reset countdown each; three drop it so all of them breathe.
    private func bars(_ rows: [QuotaRow]) -> some View {
        VStack(alignment: .leading, spacing: rows.count == 2 ? 10 : 8) {
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(row.title).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 2)
                        Text(row.percentLeft.map { "\($0)%" } ?? row.countValue ?? row.headline)
                            .font(.caption.weight(.bold).monospacedDigit()).lineLimit(1)
                            .foregroundStyle(row.fractionUsed == nil || row.severity == .normal && !row.isDepleted
                                ? AnyShapeStyle(.primary) : AnyShapeStyle(row.severity.color))
                    }
                    if row.fractionUsed != nil { QuotaBar(row: row, height: 5).widgetAccentable() } else { DashedBar() }
                    if rows.count == 2, let reset = row.resetText {
                        Text(reset).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct WidgetRefreshButton: View {
    var body: some View {
        Button(intent: RefreshQuotaIntent()) {
            Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .padding(6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(-6)
    }
}
