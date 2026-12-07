import Foundation

/// A provider metric's identity and presentation template. Live provider lines supply the values;
/// `sample` carries stable display metadata such as title, icon, kind, and descriptor opt-ins.
package struct WidgetDescriptor: Identifiable, Hashable {
    package let id: String                 // "claude.session"
    package let providerID: String
    package let metricLabel: String
    package let sample: WidgetData
    /// Whether this widget can be pinned to the menu-bar strip. False for tiles the tray can't render as
    /// a value — the Usage Trend chart — so the pin affordance never offers a pin that would read "0".
    package var pinnable: Bool
    /// True only for the `SpendTileMapper`-backed spend-history tiles (see `WidgetDescriptor.spendTiles`).
    /// The Total Spend card keys on this to decide which providers feed the ring — a title match would
    /// wrongly rope in look-alike rows like OpenRouter's API-spend "Today".
    package var isSpendTile: Bool
    /// Opt-in to the Spend Started notification: unbounded overage metrics (Copilot Org Spend /
    /// Extra Usage) whose zero-to-positive crossing means the included pool or allowance is used up.
    /// Without this flag no unbounded metric ever enters the notification pass.
    package var alertsOnSpend: Bool
    /// Stable scalar resources exported by `/v1/limits`. Empty for UI-only/history widgets.
    package var limitResources: [LimitResourceDescriptor]
    /// Explicit aggregation semantics for this provider's normalized daily history. Exactly one
    /// descriptor carries it for every provider that exposes the shared spend tiles.
    package var historyResource: UsageHistoryDescriptor?

    /// The metric's single display name.
    package var title: String { sample.title }

    package init(
        id: String, providerID: String, metricLabel: String, sample: WidgetData, pinnable: Bool = true,
        isSpendTile: Bool = false, alertsOnSpend: Bool = false, limitResources: [LimitResourceDescriptor] = [],
        historyResource: UsageHistoryDescriptor? = nil
    ) {
        self.id = id
        self.providerID = providerID
        self.metricLabel = metricLabel
        self.sample = sample
        self.pinnable = pinnable
        self.isSpendTile = isSpendTile
        self.alertsOnSpend = alertsOnSpend
        self.limitResources = limitResources
        self.historyResource = historyResource
    }

    package static func == (lhs: WidgetDescriptor, rhs: WidgetDescriptor) -> Bool { lhs.id == rhs.id }
    package func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
