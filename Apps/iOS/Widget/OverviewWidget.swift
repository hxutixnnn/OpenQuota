import SwiftUI
import WidgetKit

struct OverviewEntry: TimelineEntry {
    let date: Date
    let providers: [ProviderRows]
    let config: RectangularWidgetConfig
    let loaded: LoadedSnapshot?
    let error: LimitsError?
}

/// The rectangular widget has no Edit Widget sheet: its mode, providers and trackers come from the
/// settings the app saves in the App Group.
struct OverviewProvider: TimelineProvider {
    func placeholder(in context: Context) -> OverviewEntry {
        OverviewEntry(date: .now, providers: [], config: SharedStore.rectangularWidget, loaded: nil, error: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (OverviewEntry) -> Void) {
        if context.isPreview, let cached = LimitsClient.cached() {
            completion(Self.entry(loaded: cached, error: nil))
            return
        }
        Task { completion(await Self.liveEntry()) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<OverviewEntry>) -> Void) {
        Task {
            let entry = await Self.liveEntry()
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(15 * 60))))
        }
    }

    private static func liveEntry() async -> OverviewEntry {
        let (loaded, error) = await LimitsClient.loadPreferringLive()
        return entry(loaded: loaded, error: error)
    }

    private static func entry(loaded: LoadedSnapshot?, error: LimitsError?) -> OverviewEntry {
        let layout = loaded?.snapshot.layout ?? SharedStore.cachedLayout
        let all = loaded?.snapshot.widgetProviders(layout: layout) ?? []
        return OverviewEntry(date: .now, providers: all, config: SharedStore.rectangularWidget, loaded: loaded, error: error)
    }
}

struct OpenQuotaOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OpenQuotaOverviewWidget", provider: OverviewProvider()) { entry in
            OverviewWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("OpenQuota Overview")
        .description("All your providers, or one provider's bars. Set it up in the OpenQuota app: Customize, then Rectangular Widget.")
        .supportedFamilies([.systemMedium])
    }
}

struct OverviewWidgetView: View {
    let entry: OverviewEntry

    var body: some View {
        if entry.providers.isEmpty {
            VStack(spacing: 4) {
                Image(systemName: entry.error == .notPaired ? "qrcode.viewfinder" : "wifi.exclamationmark")
                Text(entry.error == .notPaired ? "Open OpenQuota to pair" : "No data yet").font(.caption)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            OverviewWidgetContent(providers: entry.providers, config: entry.config, loaded: entry.loaded) {
                WidgetRefreshButton()
            }
        }
    }
}
