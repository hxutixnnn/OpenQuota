import Foundation

/// A provider-neutral per-day token/cost series — the shared carrier every spend-tracking provider
/// funnels through `SpendTileMapper` (the Today / Yesterday / Last 30 Days tiles and the Usage Trend
/// chart).
///
/// Sources build it from very different inputs and hand `SpendTileMapper` the same shape so the tiles
/// render identically regardless of origin: Claude/Codex/Grok from their native log scanners, Cursor
/// from its usage history.
///
/// These are internal types with no serialization impact: the local HTTP API serializes `MetricLine`,
/// not these.
package struct DailyUsageEntry: Hashable, Sendable, Codable {
    package var date: String
    package var totalTokens: Int
    package var costUSD: Double?

    package init(date: String, totalTokens: Int, costUSD: Double? = nil) {
        self.date = date
        self.totalTokens = totalTokens
        self.costUSD = costUSD
    }
}

package struct DailyUsageSeries: Hashable, Sendable, Codable {
    package var daily: [DailyUsageEntry]

    package init(daily: [DailyUsageEntry]) {
        self.daily = daily
    }
}

/// Token/cost totals for one model before a period collapses it into a spend row. Costs stay unrounded
/// here; `SpendTileMapper` snaps them to cents once for the displayed Today / Yesterday / Last 30 Days
/// breakdown, matching the spend-row totals.
///
/// `variants` carries the raw slugs folded into this entry when a provider groups by base model —
/// Cursor's thinking-effort/fast model slugs (`claude-opus-4-8-thinking-max` under `claude-opus-4-8`) —
/// and the models rolled into the `Other` row. Nil when the entry is exactly one raw model (the log
/// scanners' entries), so the hover panel knows there is no finer breakdown to offer.
package struct ModelUsageEntry: Hashable, Sendable, Codable {
    package static let unattributedModelName = "Unattributed"
    package static let otherModelName = "Other"

    package var model: String
    package var totalTokens: Int
    package var costUSD: Double?
    package var variants: [ModelUsageVariant]?

    package init(model: String, totalTokens: Int, costUSD: Double? = nil, variants: [ModelUsageVariant]? = nil) {
        self.model = model
        self.totalTokens = totalTokens
        self.costUSD = costUSD
        self.variants = variants
    }
}

/// One raw slug inside a grouped `ModelUsageEntry` — the "per thinking effort" line of the hover
/// panel's row tooltip.
package struct ModelUsageVariant: Hashable, Sendable, Codable {
    package var model: String
    package var totalTokens: Int
    package var costUSD: Double?

    package init(model: String, totalTokens: Int, costUSD: Double? = nil) {
        self.model = model
        self.totalTokens = totalTokens
        self.costUSD = costUSD
    }
}

package struct DailyModelUsageEntry: Hashable, Sendable, Codable {
    package var date: String
    package var models: [ModelUsageEntry]

    package init(date: String, models: [ModelUsageEntry]) {
        self.date = date
        self.models = models
    }
}

package struct ModelUsageSeries: Hashable, Sendable, Codable {
    package var daily: [DailyModelUsageEntry]

    package init(daily: [DailyModelUsageEntry]) {
        self.daily = daily
    }
}

/// The presentation-free daily history retained on a provider snapshot. The same normalized values
/// feed the local spend rows and, when explicitly classified as machine-local by the provider's
/// descriptor, the private iCloud sync file.
package struct ProviderUsageHistory: Hashable, Sendable, Codable {
    package var series: DailyUsageSeries
    package var modelUsage: ModelUsageSeries?
    package var unknownModelsByDay: [String: Set<String>]
    /// Optional for compatibility with histories saved before fallback estimation existed.
    package var fallbackPricingModelsByDay: [String: Set<String>]?

    package init(
        series: DailyUsageSeries,
        modelUsage: ModelUsageSeries? = nil,
        unknownModelsByDay: [String: Set<String>] = [:],
        fallbackPricingModelsByDay: [String: Set<String>]? = nil
    ) {
        self.series = series
        self.modelUsage = modelUsage
        self.unknownModelsByDay = unknownModelsByDay
        self.fallbackPricingModelsByDay = fallbackPricingModelsByDay
    }
}

/// A period-scoped, UI-ready breakdown attached to the same `.values` line as the spend row it explains.
/// The header total mirrors that row's values; individual model costs are rounded at this display boundary.
package struct ModelUsageBreakdown: Hashable, Sendable, Codable {
    package var totalTokens: Int
    package var totalCostUSD: Double?
    package var models: [ModelUsageEntry]
    package var sourceNote: String

    package init(totalTokens: Int, totalCostUSD: Double? = nil, models: [ModelUsageEntry], sourceNote: String) {
        self.totalTokens = totalTokens
        self.totalCostUSD = totalCostUSD
        self.models = models
        self.sourceNote = sourceNote
    }
}
