import AppIntents
import SwiftUI
import WidgetKit

@main
struct OpenQuotaWidgetBundle: WidgetBundle {
    var body: some Widget {
        OpenQuotaWidget()
        OpenQuotaOverviewWidget()
        OpenQuotaAllQuotasWidget()
    }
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
        guard let cached = LimitsClient.cached() else { return [] }
        let layout = cached.snapshot.layout ?? SharedStore.cachedLayout
        return cached.snapshot.widgetProviders(layout: layout)
            .map { ProviderEntity(id: $0.id, name: $0.name) }
    }
}

enum TrackerCount: Int, AppEnum {
    case one = 1, two, three

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Trackers"
    static let caseDisplayRepresentations: [TrackerCount: DisplayRepresentation] = [
        .one: DisplayRepresentation(title: "1 Tracker", subtitle: "Circle Ring"),
        .two: DisplayRepresentation(title: "2 Trackers", subtitle: "Bars"),
        .three: DisplayRepresentation(title: "3 Trackers", subtitle: "Bars (Max)")
    ]
}

struct SelectProviderIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Provider"
    static let description = IntentDescription("Choose which provider this widget shows.")

    @Parameter(title: "Provider", description: "Leave empty to show the first provider.") var provider: ProviderEntity?
    @Parameter(title: "Trackers", description: "A provider with one tracker always shows a ring.", default: .one) var trackers: TrackerCount
}

struct RefreshQuotaIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh Quota"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        _ = await LimitsClient.loadPreferringLive()
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct QuotaEntry: TimelineEntry {
    let date: Date
    /// The provider the widget was configured for; nil follows the first provider.
    let provider: ProviderRows?
    /// Visible providers in the user's order.
    let providers: [ProviderRows]
    /// How many quota trackers the squared widget shows (1 draws the ring, 2 and 3 draw bars).
    var trackers = 1
    let loaded: LoadedSnapshot?
    let error: LimitsError?
}

struct QuotaProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> QuotaEntry {
        QuotaEntry(date: .now, provider: nil, providers: [], loaded: nil, error: nil)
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
        // Widgets follow the Mac's provider order and enabled set. The separately cached layout covers
        // the case where the snapshot predates the last phone edit and the widget is offline.
        let layout = loaded?.snapshot.layout ?? SharedStore.cachedLayout
        let all = loaded?.snapshot.widgetProviders(layout: layout) ?? []
        let chosen = all.first { $0.id == configuration.provider?.id }
        return QuotaEntry(date: .now, provider: chosen, providers: all, trackers: configuration.trackers.rawValue, loaded: loaded, error: error)
    }
}

struct OpenQuotaWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "OpenQuotaWidget", intent: SelectProviderIntent.self, provider: QuotaProvider()) { entry in
            QuotaWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("OpenQuota")
        .description("One provider's quota on a square or lock screen widget. Choose 1 to 3 trackers.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}
