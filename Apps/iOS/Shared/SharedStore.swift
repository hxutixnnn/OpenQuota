import Foundation

/// Pairing and the last good snapshot, shared between the app and the widget through an App Group.
enum SharedStore {
    static let groupID = "group.com.hxutixnnn.openquota"
    private static let pairingKey = "pairing"
    private static let snapshotKey = "snapshot"
    private static let fetchedAtKey = "fetchedAt"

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

    static func cache(_ data: Data, at date: Date = .now) {
        defaults.set(data, forKey: snapshotKey)
        defaults.set(date, forKey: fetchedAtKey)
    }

    static func clearSnapshot() {
        defaults.removeObject(forKey: snapshotKey)
        defaults.removeObject(forKey: fetchedAtKey)
    }
}
