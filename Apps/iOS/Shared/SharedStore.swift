import Foundation
import OpenQuotaCore

/// Pairing, the last good snapshot and the last published layout, shared between the app and the
/// widget through an App Group.
///
/// The layout is cached on its own next to the snapshot: a phone edit returns a fresh layout without a
/// new snapshot, and the widget must be able to order providers from it while offline.
enum SharedStore {
    static let groupID = "group.com.hxutixnnn.openquota"
    private static let pairingKey = "pairing"
    private static let snapshotKey = "snapshot"
    private static let fetchedAtKey = "fetchedAt"
    private static let routeKey = "lastLiveRoute"
    private static let layoutKey = "layout"
    private static let expandedProvidersKey = "expandedProviders"
    private static let rectangularKey = "rectangularWidget"

    // UserDefaults is thread-safe; the suite is only nil when the entitlement is missing.
    nonisolated(unsafe) private static let defaults = UserDefaults(suiteName: groupID) ?? .standard

    static var pairing: Pairing? {
        get { defaults.data(forKey: pairingKey).flatMap { try? JSONDecoder().decode(Pairing.self, from: $0) } }
        set {
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: pairingKey)
            if newValue == nil { clearSnapshot() }
        }
    }

    static var cachedSnapshotData: (data: Data, fetchedAt: Date)? {
        guard let data = defaults.data(forKey: snapshotKey),
              let date = defaults.object(forKey: fetchedAtKey) as? Date else { return nil }
        return (data, date)
    }

    /// How the last live snapshot arrived (Wi-Fi or Tailscale), kept next to the cached data.
    static var lastLiveRoute: FetchRoute? {
        defaults.string(forKey: routeKey).flatMap(FetchRoute.init(rawValue:))
    }

    static func cache(_ data: Data, route: FetchRoute, at date: Date = .now) {
        defaults.set(data, forKey: snapshotKey)
        defaults.set(date, forKey: fetchedAtKey)
        defaults.set(route.rawValue, forKey: routeKey)
    }

    /// The last layout the Mac published or accepted, so an offline render and the widgets keep the
    /// Mac's order, enabled set, placement and expanded state.
    static var cachedLayout: LimitsLayout? {
        defaults.data(forKey: layoutKey).flatMap { try? JSONDecoder().decode(LimitsLayout.self, from: $0) }
    }

    static func cacheLayout(_ layout: LimitsLayout) {
        defaults.set(try? JSONEncoder().encode(layout), forKey: layoutKey)
    }

    /// Which cards the phone has open, by provider id. Card expansion is a per-device preference: the
    /// Mac's caret state is the Mac's, so this never travels with a layout write.
    static var expandedProviders: [String: Bool] {
        get {
            defaults.data(forKey: expandedProvidersKey)
                .flatMap { try? JSONDecoder().decode([String: Bool].self, from: $0) } ?? [:]
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: expandedProvidersKey) }
    }

    /// How the Home Screen rectangular (medium) widget looks; edited only inside the app.
    static var rectangularWidget: RectangularWidgetConfig {
        get {
            defaults.data(forKey: rectangularKey).flatMap { try? JSONDecoder().decode(RectangularWidgetConfig.self, from: $0) } ?? .init()
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: rectangularKey) }
    }

    static func clearSnapshot() {
        defaults.removeObject(forKey: snapshotKey)
        defaults.removeObject(forKey: fetchedAtKey)
        defaults.removeObject(forKey: routeKey)
        defaults.removeObject(forKey: layoutKey)
    }
}
