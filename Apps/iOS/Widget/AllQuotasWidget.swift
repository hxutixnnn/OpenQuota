import SwiftUI
import WidgetKit

/// One row of the large widget: a single always-visible metric, tagged with the provider it belongs to
/// and whether it opens that provider's group.
struct AllQuotasLine: Identifiable {
    let id: String
    let provider: ProviderRows
    let row: QuotaRow
    let startsProvider: Bool
}

struct AllQuotasEntry: TimelineEntry {
    let date: Date
    let providers: [ProviderRows]
    let loaded: LoadedSnapshot?
    let error: LimitsError?

    /// Every quota the Mac reports, grouped by enabled provider in the Mac's order.
    var lines: [AllQuotasLine] {
        providers.flatMap { provider in
            provider.rows.enumerated().map { index, row in
                AllQuotasLine(
                    id: "\(provider.id).\(row.id)", provider: provider, row: row, startsProvider: index == 0
                )
            }
        }
    }
}

/// The large widget has no configuration: it shows every quota the Mac reports for each enabled
/// provider, so the Mac's Customize screen stays the place that decides which providers are on.
struct AllQuotasProvider: TimelineProvider {
    func placeholder(in context: Context) -> AllQuotasEntry {
        AllQuotasEntry(date: .now, providers: [], loaded: nil, error: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (AllQuotasEntry) -> Void) {
        if context.isPreview, let cached = LimitsClient.cached() {
            completion(Self.entry(loaded: cached, error: nil))
            return
        }
        Task { completion(await Self.liveEntry()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<AllQuotasEntry>) -> Void) {
        Task {
            let entry = await Self.liveEntry()
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(15 * 60))))
        }
    }

    private static func liveEntry() async -> AllQuotasEntry {
        let (loaded, error) = await LimitsClient.loadPreferringLive()
        return entry(loaded: loaded, error: error)
    }

    private static func entry(loaded: LoadedSnapshot?, error: LimitsError?) -> AllQuotasEntry {
        let layout = loaded?.snapshot.layout ?? SharedStore.cachedLayout
        let providers = loaded?.snapshot.widgetProviders(layout: layout) ?? []
        return AllQuotasEntry(date: .now, providers: providers, loaded: loaded, error: error)
    }
}

struct OpenQuotaAllQuotasWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OpenQuotaAllQuotasWidget", provider: AllQuotasProvider()) { entry in
            AllQuotasWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("OpenQuota All Quotas")
        .description("Every quota from every visible provider on one large widget, with a bar for each.")
        .supportedFamilies([.systemLarge])
    }
}

struct AllQuotasWidgetView: View {
    let entry: AllQuotasEntry

    /// A large widget fits twelve readable lines. Anything past that is counted in the footer instead of
    /// shrinking the text below a glanceable size.
    private static let lineLimit = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("All Quotas").font(.footnote.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                freshness
                WidgetRefreshButton()
            }
            if entry.lines.isEmpty {
                empty
            } else {
                lines
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private var lines: some View {
        let all = entry.lines
        let limit = all.count > Self.lineLimit ? Self.lineLimit - 1 : Self.lineLimit
        let shown = Array(all.prefix(limit))
        let hidden = all.count - shown.count
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(shown) { line in self.line(line) }
            if hidden > 0 {
                Text("+\(hidden) more · open OpenQuota")
                    .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    /// A provider's first metric carries its icon and name; the rest of its metrics sit under that name,
    /// so a nine-row list still reads as five groups.
    private func line(_ line: AllQuotasLine) -> some View {
        HStack(spacing: 6) {
            if line.startsProvider {
                ProviderIcon(id: line.provider.id, size: 11).widgetAccentable()
                Text(line.provider.name)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text("·").font(.system(size: 12)).foregroundStyle(.tertiary)
            } else {
                Color.clear.frame(width: 17, height: 1)
            }
            Text(line.row.title)
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text(value(line.row))
                .font(.system(size: 12, weight: .bold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(tint(line.row))
            bar(line.row).frame(width: 52)
        }
    }

    private func value(_ row: QuotaRow) -> String {
        row.percentLeft.map { "\($0)%" } ?? row.headline
    }

    private func tint(_ row: QuotaRow) -> Color {
        row.severity == .normal ? .primary : row.severity.color
    }

    @ViewBuilder private func bar(_ row: QuotaRow) -> some View {
        if row.fractionUsed != nil {
            QuotaBar(row: row, height: 4).widgetAccentable()
        } else {
            DashedBar(height: 4)
        }
    }

    @ViewBuilder private var freshness: some View {
        if let loaded = entry.loaded {
            Text(loaded.freshnessText).font(.caption2)
                .foregroundStyle(loaded.isCached ? Color.orange : Color.secondary)
                .lineLimit(1)
        }
    }

    private var empty: some View {
        VStack(spacing: 4) {
            Image(systemName: entry.error == .notPaired ? "qrcode.viewfinder" : "wifi.exclamationmark")
            Text(entry.error == .notPaired ? "Open OpenQuota to pair" : "No data yet").font(.caption)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
