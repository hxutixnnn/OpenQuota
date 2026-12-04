import SwiftUI
import WidgetKit

struct QuotaWidgetView: View {
    let entry: QuotaEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .systemMedium, entry.provider == nil, !entry.providers.isEmpty {
            allProviders
        } else if let provider = entry.provider ?? entry.providers.first, let primary = provider.primary {
            switch family {
            case .accessoryCircular: circular(provider, primary)
            case .accessoryRectangular: rectangular(provider)
            case .systemMedium: medium(provider)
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                ProviderIcon(id: provider.id, size: 14).widgetAccentable()
                Text(provider.name).font(.footnote.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                WidgetRefreshButton()
            }
            ZStack {
                QuotaRing(row: primary, lineWidth: 8).widgetAccentable()
                VStack(spacing: 0) {
                    Text(primary.percentLeft.map { "\($0)%" } ?? primary.headline)
                        .font(.system(size: 17, weight: .bold).monospacedDigit()).minimumScaleFactor(0.6)
                        .foregroundStyle(primary.isDepleted ? AnyShapeStyle(primary.severity.color) : AnyShapeStyle(.primary))
                    if primary.fractionUsed != nil {
                        Text(primary.isDepleted ? "empty" : "left").font(.system(size: 9)).foregroundStyle(.secondary)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity)
            Text(primary.resetText ?? primary.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                .minimumScaleFactor(0.8).frame(maxWidth: .infinity)
        }
    }

    private func medium(_ provider: ProviderRows) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                ProviderIcon(id: provider.id, size: 14).widgetAccentable()
                Text(provider.name).font(.footnote.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                freshness
                WidgetRefreshButton()
            }
            let ranked = provider.rows.sorted { ($0.fractionUsed ?? -1) > ($1.fractionUsed ?? -1) }
            ForEach(ranked.prefix(3)) { row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(row.title).font(.caption2).lineLimit(1)
                        Spacer()
                        Text(row.headline).font(.caption2.monospacedDigit())
                            .foregroundStyle(row.isDepleted ? AnyShapeStyle(row.severity.color) : AnyShapeStyle(.secondary))
                    }
                    if row.fractionUsed != nil { QuotaBar(row: row).widgetAccentable() }
                }
            }
            if ranked.count > 3 { Text("+\(ranked.count - 3) more").font(.caption2).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
    }

    private var allProviders: some View {
        let shown = Array(entry.providers.prefix(4))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text("All Providers").font(.footnote.weight(.semibold))
                Spacer(minLength: 0)
                freshness
                WidgetRefreshButton()
            }
            Grid(horizontalSpacing: 14, verticalSpacing: 10) {
                ForEach(0..<(shown.count + 1) / 2, id: \.self) { rowIndex in
                    GridRow {
                        ForEach(shown[(rowIndex * 2)..<min(rowIndex * 2 + 2, shown.count)]) { cell($0) }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func cell(_ provider: ProviderRows) -> some View {
        let primary = provider.primary
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                ProviderIcon(id: provider.id, size: 12).widgetAccentable()
                Text(provider.name).font(.caption2.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if let primary {
                    Text(primary.percentLeft.map { "\($0)%" } ?? primary.headline)
                        .font(.caption2.weight(.bold).monospacedDigit()).lineLimit(1)
                        .foregroundStyle(primary.isDepleted ? AnyShapeStyle(primary.severity.color) : AnyShapeStyle(.primary))
                }
            }
            if let primary {
                if primary.fractionUsed != nil { QuotaBar(row: primary, height: 5).widgetAccentable() }
                Text(primary.resetText ?? primary.title)
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var freshness: some View {
        if let loaded = entry.loaded {
            Text(loaded.freshnessText).font(.caption2).foregroundStyle(loaded.isCached ? Color.orange : Color.secondary).lineLimit(1)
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
