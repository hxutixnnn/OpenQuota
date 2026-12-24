import Foundation

/// The dashboard layout the Mac publishes alongside `/v1/limits`, plus the rows each provider shows,
/// already carrying the copy the Mac renders ("62% left", "~86% left at reset", "Resets in 24d 14h").
///
/// The phone is a renderer, not a second implementation: pace verdicts, meter wording, reset formats,
/// and the Used/Left and countdown/exact settings all resolve on the Mac and arrive finished. One
/// `LimitsLayout` round-trips both ways — the phone decodes it, edits the mutable parts, and sends the
/// same object back to `PUT /v1/layout`.
public struct LimitsLayout: Codable, Hashable, Sendable {
    /// Bumped on every layout change, on either side. A write carrying a stale revision is refused
    /// (409) so a phone that has been sitting on its snapshot cannot overwrite newer Mac edits.
    public var revision: Int
    public var settings: Settings
    /// Every provider this install knows, in dashboard order — enabled or not, so the phone can list
    /// the ones it may turn back on.
    public var providers: [Provider]

    public init(revision: Int, settings: Settings, providers: [Provider]) {
        self.revision = revision
        self.settings = settings
        self.providers = providers
    }

    /// The three display preferences that change what a row says. The phone may flip them; the Mac
    /// owns the values and restamps every row on the next publish.
    public struct Settings: Codable, Hashable, Sendable {
        /// `WidgetDisplayMode`: "used" or "remaining".
        public var meterStyle: String
        /// `ResetDisplayMode`: "relative" or "absolute".
        public var resetDisplay: String
        public var alwaysShowPacing: Bool

        public init(meterStyle: String, resetDisplay: String, alwaysShowPacing: Bool) {
            self.meterStyle = meterStyle
            self.resetDisplay = resetDisplay
            self.alwaysShowPacing = alwaysShowPacing
        }
    }

    public struct Provider: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var displayName: String
        public var enabled: Bool
        /// Whether the Mac's card caret is open. The phone mirrors it and may toggle it.
        public var expanded: Bool
        public var rows: [Row]

        public init(id: String, displayName: String, enabled: Bool, expanded: Bool, rows: [Row]) {
            self.id = id
            self.displayName = displayName
            self.enabled = enabled
            self.expanded = expanded
            self.rows = rows
        }

        /// The rows the Mac's dashboard draws above the caret.
        public var alwaysVisible: [Row] { rows(in: .always).filter(\.isOnDashboard) }
        /// The rows the Mac's dashboard draws behind the caret.
        public var onDemand: [Row] { rows(in: .onDemand).filter(\.isOnDashboard) }

        /// Every row in one section, hidden metrics included — what Customize lists and edits. The
        /// dashboard uses `alwaysVisible`/`onDemand`; a metric hidden on the Mac must never draw on
        /// the phone, but it still has to appear in both Customize screens so it can be turned back
        /// on.
        public func rows(in placement: Row.Placement) -> [Row] {
            rows.filter { $0.placement == placement }
        }
    }

    /// One dashboard row. `kind` decides the anatomy; the strings are exactly what the Mac shows.
    public struct Row: Codable, Hashable, Sendable, Identifiable {
        public enum Placement: String, Codable, Hashable, Sendable {
            /// Above the card's caret.
            case always
            /// Behind the card's caret.
            case onDemand
        }

        public enum Kind: String, Codable, Hashable, Sendable {
            /// Label line, capsule meter, then the reading pair.
            case meter
            /// Label on the left, a single right-aligned value (+ optional subtitle).
            case text
            /// The Usage Trend sparkline.
            case chart
        }

        /// The descriptor ID — stable across refreshes, and what a write refers to.
        public var id: String
        /// The `/v1/limits` resource keys this row draws, so a surface built from the snapshot's
        /// resources (the widgets) can put the same rows in the order the dashboard shows them. Absent
        /// from Macs that predate the field and from metrics that export no limits.
        public var resourceKeys: [String]?
        public var title: String
        public var placement: Placement
        public var pinned: Bool
        /// Whether the Mac draws this metric on its dashboard (`LayoutStore.isMetricEnabled`). A
        /// hidden metric still travels so the phone's Customize can list it and turn it back on.
        /// Absent from Macs that predate the flag, which only ever published rows they drew.
        public var enabled: Bool?
        public var kind: Kind
        /// Meter fill, already mode-aware (Used view fills from used, Left view from remaining).
        public var fill: Double?
        /// "normal" | "warning" | "critical"; drives the bar color.
        public var severity: String?
        /// Even-pace tick position on the bar, same framing as `fill`. Absent when hidden.
        public var tick: Double?
        /// The reading on the left of the row's last line ("62% left", "$5.17 · 9.2M tokens").
        public var headline: String?
        /// The right-aligned warning slot ("~86% left at reset", "Limit in 9d 22h").
        public var warning: String?
        /// True when the warning wears the flame (limit reached, or projected to run out).
        public var warningFlame: Bool
        /// The reading on the right ("Resets in 24d 14h", "Not started").
        public var trailing: String?
        /// Secondary line under a text row's value ("on-device estimate").
        public var subtitle: String?
        /// Sparkline points, oldest first, for `.chart` rows.
        public var points: [ChartPoint]?
        /// Source note under a sparkline.
        public var note: String?

        /// True when the Mac draws this row on its dashboard. A Mac that predates `enabled` only ever
        /// published rows it drew, so a missing flag reads as shown.
        public var isOnDashboard: Bool { enabled ?? true }

        public init(
            id: String, title: String, placement: Placement, pinned: Bool, enabled: Bool? = nil,
            resourceKeys: [String]? = nil, kind: Kind,
            fill: Double? = nil, severity: String? = nil, tick: Double? = nil,
            headline: String? = nil, warning: String? = nil, warningFlame: Bool = false,
            trailing: String? = nil, subtitle: String? = nil,
            points: [ChartPoint]? = nil, note: String? = nil
        ) {
            self.id = id
            self.resourceKeys = resourceKeys
            self.title = title
            self.placement = placement
            self.pinned = pinned
            self.enabled = enabled
            self.kind = kind
            self.fill = fill
            self.severity = severity
            self.tick = tick
            self.headline = headline
            self.warning = warning
            self.warningFlame = warningFlame
            self.trailing = trailing
            self.subtitle = subtitle
            self.points = points
            self.note = note
        }
    }

    public struct ChartPoint: Codable, Hashable, Sendable {
        public var value: Double
        public var label: String
        public var valueLabel: String?

        public init(value: Double, label: String, valueLabel: String? = nil) {
            self.value = value
            self.label = label
            self.valueLabel = valueLabel
        }
    }
}
