import AppIntents
import SwiftUI
import WidgetKit

@main
struct OpenQuotaWidgetBundle: WidgetBundle {
    var body: some Widget { OpenQuotaWidget() }
}

struct ProviderEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Provider"
    static let defaultQuery = ProviderQuery()

    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProviderQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [ProviderEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [ProviderEntity] {
        (LimitsClient.cached()?.snapshot.providerRows ?? []).map { ProviderEntity(id: $0.id, name: $0.name) }
    }
}

struct SelectProviderIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Provider"
    static let description = IntentDescription("Choose which provider this widget shows.")

    @Parameter(title: "Provider") var provider: ProviderEntity?
}

struct QuotaEntry: TimelineEntry {
    let date: Date
    let provider: ProviderRows?
    let loaded: LoadedSnapshot?
    let error: LimitsError?
}

struct QuotaProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> QuotaEntry {
        QuotaEntry(date: .now, provider: nil, loaded: nil, error: nil)
    }

    func snapshot(for configuration: SelectProviderIntent, in context: Context) async -> QuotaEntry {
        if context.isPreview, let cached = LimitsClient.cached() {
            return entry(for: configuration, loaded: cached, error: nil)
        }
        return await liveEntry(for: configuration)
    }

    func timeline(for configuration: SelectProviderIntent, in context: Context) async -> Timeline<QuotaEntry> {
        Timeline(entries: [await liveEntry(for: configuration)], policy: .after(.now.addingTimeInterval(15 * 60)))
    }

    private func liveEntry(for configuration: SelectProviderIntent) async -> QuotaEntry {
        let (loaded, error) = await LimitsClient.loadPreferringLive()
        return entry(for: configuration, loaded: loaded, error: error)
    }

    private func entry(for configuration: SelectProviderIntent, loaded: LoadedSnapshot?, error: LimitsError?) -> QuotaEntry {
        let providers = loaded?.snapshot.providerRows ?? []
        let chosen = providers.first { $0.id == configuration.provider?.id } ?? providers.first
        return QuotaEntry(date: .now, provider: chosen, loaded: loaded, error: error)
    }
}

struct OpenQuotaWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "OpenQuotaWidget", intent: SelectProviderIntent.self, provider: QuotaProvider()) { entry in
            QuotaWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("OpenQuota")
        .description("Your AI quota at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct QuotaWidgetView: View {
    let entry: QuotaEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let provider = entry.provider, let primary = provider.primary {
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
            Text(provider.name).font(.caption.weight(.semibold)).lineLimit(1)
            ForEach(provider.rows.prefix(2)) { row in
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
            header(provider)
            ZStack {
                QuotaRing(row: primary, lineWidth: 8)
                VStack(spacing: 0) {
                    if primary.severity == QuotaSeverity.critical { Image(systemName: "flame.fill").font(.caption).foregroundStyle(.red) }
                    Text(primary.headline.replacingOccurrences(of: " left", with: ""))
                        .font(.title3.weight(.semibold).monospacedDigit()).minimumScaleFactor(0.6)
                        .foregroundStyle(primary.severity == QuotaSeverity.critical ? Color.red : Color.primary)
                    if primary.fractionUsed != nil { Text("left").font(.caption2).foregroundStyle(.secondary) }
                }
            }
            .padding(.horizontal, 14)
            Text(primary.resetText ?? primary.title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                .minimumScaleFactor(0.8).frame(maxWidth: .infinity)
        }
    }

    private func medium(_ provider: ProviderRows) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            header(provider)
            let ranked = provider.rows.sorted { ($0.fractionUsed ?? -1) > ($1.fractionUsed ?? -1) }
            ForEach(ranked.prefix(3)) { row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(row.title).font(.caption2).lineLimit(1)
                        Spacer()
                        Text(row.headline).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if row.fractionUsed != nil { QuotaBar(row: row) }
                }
            }
            if ranked.count > 3 { Text("+\(ranked.count - 3) more").font(.caption2).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
    }

    private func header(_ provider: ProviderRows) -> some View {
        HStack(spacing: 4) {
            Text(provider.name).font(.footnote.weight(.semibold)).lineLimit(1)
            Spacer(minLength: 0)
            if entry.loaded?.isCached == true { Image(systemName: "wifi.slash").font(.caption2).foregroundStyle(.secondary) }
        }
    }
}
