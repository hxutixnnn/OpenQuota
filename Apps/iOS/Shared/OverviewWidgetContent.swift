import SwiftUI
import WidgetKit

/// The rectangular (medium) widget's content, shared by the widget and the live preview in the app.
/// `refresh` is the refresh control: an interactive App Intent button in the widget, a plain icon in
/// the preview.
struct OverviewWidgetContent<Refresh: View>: View {
    let providers: [ProviderRows]
    let config: RectangularWidgetConfig
    let loaded: LoadedSnapshot?
    @ViewBuilder let refresh: () -> Refresh

    var body: some View {
        Group {
            if config.mode == .focus, let provider = config.focused(from: providers) {
                focus(provider)
            } else {
                combine
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    // MARK: Combine

    private var combine: some View {
        let shown = config.combined(from: providers)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("All Providers").font(.footnote.weight(.semibold)).lineLimit(1)
                if providers.count > shown.count {
                    Text("\(shown.count) of \(providers.count)")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.fill.tertiary, in: Capsule())
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                freshness
                refresh()
            }
            if shown.isEmpty {
                Text("No providers selected").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Grid(horizontalSpacing: 14, verticalSpacing: 10) {
                ForEach(0..<(shown.count + 1) / 2, id: \.self) { rowIndex in
                    GridRow {
                        ForEach(shown[(rowIndex * 2)..<min(rowIndex * 2 + 2, shown.count)]) { cell($0) }
                        if shown.count - rowIndex * 2 == 1 { Color.clear }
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
                Text(provider.name).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                Spacer(minLength: 2)
                if let primary { value(primary).font(.caption.weight(.bold).monospacedDigit()).layoutPriority(1) }
            }
            if let primary {
                meter(primary, height: 5)
                Text(subtitle(primary)).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text("No data").font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func subtitle(_ row: QuotaRow) -> String {
        if row.fractionUsed == nil { return row.countCaption ?? row.title }
        return row.shortReset.map { "\(row.title) · \($0)" } ?? row.title
    }

    // MARK: Focus

    private func focus(_ provider: ProviderRows) -> some View {
        let rows = config.focusRows(of: provider)
        let compact = rows.count > 3
        let barHeight: CGFloat = compact ? 4 : 5
        return VStack(alignment: .leading, spacing: compact ? 4 : 10) {
            HStack(spacing: 6) {
                ProviderIcon(id: provider.id, size: 16).widgetAccentable()
                Text(provider.name).font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                if let plan = provider.plan {
                    Text(plan)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.fill.tertiary, in: Capsule())
                        .foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                freshness
                refresh()
            }
            if rows.isEmpty {
                Text("No data").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: compact ? 2 : 3) {
                    HStack(spacing: 6) {
                        Text(row.title).font(.caption.weight(.medium)).lineLimit(1)
                        Spacer(minLength: 4)
                        if config.showReset, let reset = row.resetText {
                            Text(reset).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                        value(row).font(.caption.weight(.bold).monospacedDigit()).layoutPriority(1)
                    }
                    meter(row, height: barHeight)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Pieces

    @ViewBuilder private func value(_ row: QuotaRow) -> some View {
        let text = row.percentLeft.map { "\($0)%" } ?? row.countValue ?? row.headline
        Text(text).lineLimit(1).minimumScaleFactor(0.7)
            .foregroundStyle(row.isDepleted ? AnyShapeStyle(row.severity.color) : AnyShapeStyle(row.fractionUsed == nil ? Color.primary : severityTint(row)))
    }

    private func severityTint(_ row: QuotaRow) -> Color {
        row.severity == .normal ? .primary : row.severity.color
    }

    @ViewBuilder private func meter(_ row: QuotaRow, height: CGFloat) -> some View {
        if row.fractionUsed != nil {
            QuotaBar(row: row, height: height).widgetAccentable()
        } else {
            DashedBar(height: height)
        }
    }

    @ViewBuilder private var freshness: some View {
        if let loaded {
            Text(loaded.freshnessText).font(.caption2)
                .foregroundStyle(loaded.isCached ? Color.orange : Color.secondary).lineLimit(1)
        }
    }
}

/// A neutral dashed track for rows that count something but have no percentage to fill.
struct DashedBar: View {
    var height: CGFloat = 5

    var body: some View {
        Capsule()
            .fill(.clear)
            .overlay {
                GeometryReader { proxy in
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: proxy.size.height / 2))
                        path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height / 2))
                    }
                    .stroke(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: height, dash: [5, 3]))
                }
            }
            .frame(height: height)
            .clipShape(Capsule())
    }
}
