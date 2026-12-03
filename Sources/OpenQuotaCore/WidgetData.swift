import Foundation

/// Everything a tile needs to render one metric.
///
/// A metric with a `limit` has a beginning and an end, so it renders as a capsule meter row.
/// Without a `limit` it's an unbounded amount → a single right-aligned text line.
package struct WidgetData: Hashable {
    /// Hover note for locally-estimated spend tiles (Codex/Claude/Grok Today / Yesterday / Last 30
    /// Days), whose dollars are imputed from token counts rather than billed.
    package static let localEstimateNote = "Estimated locally, so it may be off"
    /// Hover note for Cursor spend tiles, whose spend comes from Cursor's usage-history export.
    package static let cursorUsageHistoryNote = "From your Cursor usage history."
    /// Headline shown on a placed tile with no real backing metric (em dash, U+2014).
    package static let noDataHeadline = "—"
    /// Subtitle shown on a placed tile with no real backing metric. Copy is intentionally exact.
    package static let noDataSubtitle = "No data"

    package let title: String          // "Claude 5h", "Cursor credits"
    package let icon: IconSource
    package let kind: MetricKind
    package let used: Double
    package var limit: Double?         // nil => unbounded (number tile); cleared when a .values line resolves
    package var countSuffix: String?   // e.g. "credits", "requests"
    package var valuePrefix: String?   // e.g. "~" for forecasts
    package var displayMode: WidgetDisplayMode
    /// Global relative/absolute reset display, stamped by `WidgetDataStore` (like `displayMode`).
    package var resetDisplayMode: ResetDisplayMode
    /// Global "always show pacing" opt-in, stamped by `WidgetDataStore` (like `displayMode`). When on,
    /// the blue/healthy row also shows the even-pace tick and its projection copy. Yellow and red rows
    /// always show the tick when a reset window exists; this toggle only adds it on blue.
    package var alwaysShowPacing: Bool
    package var resetsAt: Date?
    /// Zero or more future expiry instants surfaced in the row's hover tooltip (Codex rate-limit-reset
    /// credits — one entry per still-available credit). Empty for every other row. Kept as raw `Date`s so
    /// the tooltip formats live and follows the global relative/absolute mode (see `expiryTooltip`).
    package var expiriesAt: [Date]
    /// Descriptor opt-in marking this as the Codex rate-limit-reset-credits row. When set, the value
    /// column reveals the resets popover on hover (a timeline of each credit's expiry, or an empty
    /// state when none are available) and lights up like the spend rows — so it stays reachable even
    /// at "0 available", where `expiriesAt` is empty. Off for every other row.
    package var showsResetExpiries: Bool
    /// Names of models this period's spend used that have no known price. Their usage is excluded
    /// unless a fallback estimate is enabled; either way the missing-price warning stays visible.
    /// Drives the label warning triangle and its hover list. Empty for every other row.
    package var unknownModels: [String]
    /// Period-scoped model spend/tokens for the Today / Yesterday / Last 30 Days hover popover. Nil for
    /// non-spend rows and for periods where the provider has no model-level data.
    package var modelBreakdown: ModelUsageBreakdown?
    package var periodDurationMs: Int?
    package var valueTextOverride: String?
    package var subtitleOverride: String?
    package var limitNoun: String?     // word after a dollar limit, e.g. "$100 limit" (defaults to "limit")
    /// Fixed trailing word for an unbounded row, e.g. "left" for an extra balance or "spent" for a
    /// spend estimate. When set it replaces the global left/used mode word.
    package var unboundedValueWord: String?
    /// Optional source/disclaimer note for locally-estimated tiles. Rendered on the value-side hover,
    /// not beside the left label, so labels stay inert.
    package var infoNote: String?
    /// Optional source note for value rows such as Cursor spend history.
    package var valueTooltipNote: String?
    /// False when no real provider metric backs this tile. The view then shows a "No data" state
    /// instead of the descriptor's placeholder template numbers. True for real data and direct fixtures.
    package var hasData: Bool
    /// Raw numbers for an unbounded `.values` row (empty for meters). The view
    /// formats these at render time instead of reading a baked string — see `unboundedDetail`.
    package var values: [MetricValue]
    /// Which of `values` this widget renders — cost-only, tokens-only, or the combined `.all`. Set by
    /// the descriptor factory, so one provider row can back several tiles and the mapper stays oblivious.
    package var selection: ValueSelection
    /// True only for the Today / Yesterday / Last 30 Days spend tiles, where the row's values accumulate
    /// over a time window so an all-zero reading means "nothing was used." Balance/availability rows
    /// (Codex Rate Limit Resets, an exhausted Extra Usage credit) read zero when *depleted*, not idle, so
    /// they leave this false and never get the "No usage in this period" note. Set by the spend-tile
    /// factory; rides the descriptor sample through `WidgetDataStore.resolve`.
    package var isUsagePeriod: Bool
    /// A tray-only unit word appended after this tile's menu-bar value for an unbounded count (e.g. Codex
    /// Rate Limit Resets → "2 resets"). Set by the descriptor, so renaming the tile can't silently drop
    /// the suffix — replaces matching on the tile's title. `nil` for tiles that show the bare value.
    package var traySuffix: String?
    /// Session-window meters (Claude/OpenCode rolling 5-hour pools, Antigravity's pools) that read
    /// "Not started" while the window hasn't begun — the value names the signal that detects that state,
    /// because the providers report fresh windows differently (see `SessionStartSignal`). Set by those
    /// descriptors and carried through `WidgetDataStore.resolve`, so the treatment is a descriptor
    /// opt-in rather than a hardcoded widget-ID list in the model. `nil` for every other row.
    package var sessionStartSignal: SessionStartSignal?

    /// How a session-window meter tells a not-yet-started window from an in-flight one.
    package enum SessionStartSignal: Hashable {
        /// Zero usage is the fresh signal. Antigravity reports a reset instant even for an untouched
        /// window and its mapper rounds the fresh pool's fraction-derived percent to 0, so `used == 0`
        /// is what marks the window as fresh.
        case zeroUsage
        /// A missing reset date is the fresh signal: by the time a row carries one, a reset instant
        /// means the window started. Claude's five-hour block is created by the first message, so it
        /// simply reports no `resets_at` until then; OpenCode does report a placeholder for an untouched
        /// window, which `OpenCodeUsageMapper` drops at capture time. Zero usage is NOT trusted here:
        /// both APIs report utilization in whole percents, so an in-flight window under 1% also reads
        /// 0 (#1160) — the reset date is what tells the two apart.
        case missingResetDate
    }
    /// Per-day points for a Usage Trend row (empty for every other tile). Set true `isChart` flags the
    /// row so the view draws the sparkline instead of the value layout; `chartNote` is the source line
    /// shown on hover (e.g. "From your Claude usage history (estimated)").
    package var isChart: Bool
    package var chartPoints: [MetricChartPoint]
    package var chartNote: String?

    package init(
        title: String, icon: IconSource, kind: MetricKind, used: Double, limit: Double? = nil,
        countSuffix: String? = nil, valuePrefix: String? = nil, displayMode: WidgetDisplayMode = .used,
        resetDisplayMode: ResetDisplayMode = .relative, alwaysShowPacing: Bool = false,
        resetsAt: Date? = nil, expiriesAt: [Date] = [], showsResetExpiries: Bool = false,
        unknownModels: [String] = [], modelBreakdown: ModelUsageBreakdown? = nil,
        periodDurationMs: Int? = nil, valueTextOverride: String? = nil, subtitleOverride: String? = nil,
        limitNoun: String? = nil, unboundedValueWord: String? = nil, infoNote: String? = nil,
        valueTooltipNote: String? = nil, hasData: Bool = true, values: [MetricValue] = [],
        selection: ValueSelection = .all, isUsagePeriod: Bool = false, traySuffix: String? = nil,
        sessionStartSignal: SessionStartSignal? = nil, isChart: Bool = false,
        chartPoints: [MetricChartPoint] = [], chartNote: String? = nil
    ) {
        self.title = title
        self.icon = icon
        self.kind = kind
        self.used = used
        self.limit = limit
        self.countSuffix = countSuffix
        self.valuePrefix = valuePrefix
        self.displayMode = displayMode
        self.resetDisplayMode = resetDisplayMode
        self.alwaysShowPacing = alwaysShowPacing
        self.resetsAt = resetsAt
        self.expiriesAt = expiriesAt
        self.showsResetExpiries = showsResetExpiries
        self.unknownModels = unknownModels
        self.modelBreakdown = modelBreakdown
        self.periodDurationMs = periodDurationMs
        self.valueTextOverride = valueTextOverride
        self.subtitleOverride = subtitleOverride
        self.limitNoun = limitNoun
        self.unboundedValueWord = unboundedValueWord
        self.infoNote = infoNote
        self.valueTooltipNote = valueTooltipNote
        self.hasData = hasData
        self.values = values
        self.selection = selection
        self.isUsagePeriod = isUsagePeriod
        self.traySuffix = traySuffix
        self.sessionStartSignal = sessionStartSignal
        self.isChart = isChart
        self.chartPoints = chartPoints
        self.chartNote = chartNote
    }

    package var isBounded: Bool { limit != nil }

    package var hasModelBreakdown: Bool {
        hasData && isUsagePeriod && !(modelBreakdown?.models.isEmpty ?? true)
    }

    /// `values` projected through `selection` — exactly what this tile shows.
    package var selectedValues: [MetricValue] { selection.apply(to: values) }

    package var displayedValue: Double {
        guard displayMode == .remaining, let limit else { return used }
        return max(0, limit - used)
    }

    /// Remaining share of the limit, 0...1, independent of the used/remaining display mode. Quota
    /// notifications use this for the "under 10% remaining" rule so the alert always reflects actual
    /// remaining, whether the headline shows used or remaining.
    package var remainingFraction: Double {
        guard let limit, limit > 0 else { return 0 }
        return min(max((limit - used) / limit, 0), 1)
    }
}
