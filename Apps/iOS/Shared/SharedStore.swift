import Foundation

/// Pairing and the last good snapshot, shared between the app and the widget through an App Group.
enum SharedStore {
    static let groupID = "group.com.hxutixnnn.openquota"
    private static let pairingKey = "pairing"
    private static let snapshotKey = "snapshot"
    private static let fetchedAtKey = "fetchedAt"
    private static let routeKey = "lastLiveRoute"
    private static let orderKey = "providerOrder"
    private static let hiddenKey = "hiddenProviders"
    private static let collapsedKey = "collapsedProviders"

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

    static var providerOrder: [String] {
        get { defaults.stringArray(forKey: orderKey) ?? [] }
        set { defaults.set(newValue, forKey: orderKey) }
    }

    static var hiddenProviders: Set<String> {
        get { Set(defaults.stringArray(forKey: hiddenKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: hiddenKey) }
    }

    static var collapsedProviders: Set<String> {
        get { Set(defaults.stringArray(forKey: collapsedKey) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: collapsedKey) }
    }

    static func clearSnapshot() {
        defaults.removeObject(forKey: snapshotKey)
        defaults.removeObject(forKey: fetchedAtKey)
        defaults.removeObject(forKey: routeKey)
    }
}
