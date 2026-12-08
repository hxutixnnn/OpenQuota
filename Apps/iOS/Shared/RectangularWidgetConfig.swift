import Foundation

/// Settings for the Home Screen rectangular (medium) widget. It has no Edit Widget sheet: everything
/// is chosen in the app and read from the App Group.
struct RectangularWidgetConfig: Codable, Equatable, Sendable {
    enum Mode: String, Codable, Sendable { case combine, focus }

    static let maxCombined = 4
    /// `focusTrackers` value meaning "as many as fit cleanly".
    static let allTrackers = 0
    private static let allTrackersLimit = 4

    var mode: Mode = .combine
    /// Provider ids shown in Combine mode, nil while the automatic pick is in use.
    var combineProviders: [String]?
    /// The Focus provider, nil follows the first enabled provider.
    var focusProvider: String?
    var focusTrackers = 3
    var showReset = true

    /// Combine mode: the explicit pick, or automatically the first four providers that have a
    /// percentage meter (topped up with the rest), always in the user's order.
    func combined(from providers: [ProviderRows]) -> [ProviderRows] {
        if let ids = combineProviders {
            let wanted = Set(ids)
            return Array(providers.filter { wanted.contains($0.id) }.prefix(Self.maxCombined))
        }
        var chosen = providers.filter(\.hasPercentMeter).prefix(Self.maxCombined).map(\.id)
        for provider in providers where chosen.count < Self.maxCombined && !chosen.contains(provider.id) {
            chosen.append(provider.id)
        }
        return providers.filter { chosen.contains($0.id) }
    }

    func focused(from providers: [ProviderRows]) -> ProviderRows? {
        providers.first { $0.id == focusProvider } ?? providers.first
    }

    func focusRows(of provider: ProviderRows) -> [QuotaRow] {
        provider.trackers(limit: focusTrackers == Self.allTrackers ? Self.allTrackersLimit : focusTrackers)
    }
}
