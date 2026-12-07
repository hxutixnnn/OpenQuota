extension WidgetData {
    /// The row's warning slot, resolved from the meter state in one place so the Mac view and the
    /// published phone payload can never print different copy. `text == nil` with `flame == true` is
    /// the float edge where the run-out time is unknowable: the flame shows alone.
    struct MeterWarning: Hashable {
        var text: String?
        var flame: Bool

        static let none = MeterWarning(text: nil, flame: false)
    }

    /// Severity bands for the meter fill color (see `MeterState.severity`).
    enum MeterSeverity: Hashable {
        case normal, warning, critical
    }

    /// The meter's full visual state, derived once (`meterState(now:)`) so the bar color, the
    /// tick (`paceTick(for:)`), and the label-line warning copy can never contradict each other.
    /// Precedence, highest first: no data → spent → live pace verdict → absolute level bands.
    enum MeterState: Hashable {
        /// No real metric backs the tile — gray, empty track, no copy.
        case noData
        /// Spent to nothing the user can see: a real zero, or a remainder so small it rounds to
        /// "0" at the headline's precision ("0% left", "$0.00", "0 credits"). Red, flame + "Limit
        /// reached". Outranks the pace verdict — a visibly empty bar is never a calmer color.
        case spent
        /// Projected to run out before the reset, or to land right at the limit with no cushion to
        /// speak of. Red, flame + the run-out time ("Limit in 3h 45m"). `eta` is `nil` at the float
        /// edge where the run-out lands essentially at the reset, and whenever the projected cushion
        /// rounds to 0%
        /// (≤ limit, so there's no run-out time) — in both cases the flame shows alone rather than a
        /// misleading "0s" or a "~0% spare" amber bar. `projectedFraction` (projected end-of-period
        /// usage ÷ limit) backs the tooltip's overage / "lands at the limit" copy.
        case runningOut(eta: String?, projectedFraction: Double)
        /// Projected to land inside the last 10% — cutting it close — but still with a cushion of at
        /// least 1%. (A cushion that rounds to 0% promotes to `runningOut` instead, so amber never
        /// shows "~0% spare".) Amber, a "~N% spare" note. `projectedFraction` backs the tooltip's
        /// "% used at reset" copy.
        case closeToLimit(spare: String, projectedFraction: Double)
        /// On course to finish with ≥10% to spare. Blue. By default it carries no decoration; when
        /// "always show pacing" is on it surfaces the projection copy ("~N% left at reset").
        /// `projectedFraction` backs the tooltip's "% left at reset" cushion copy.
        case healthy(projectedFraction: Double)
        /// No reset window to pace against: color from absolute level bands on the share used, no copy.
        case level(MeterSeverity)

        /// Bar fill severity, or `nil` for `noData` (the track stays gray).
        var severity: MeterSeverity? {
            switch self {
            case .noData: return nil
            case .spent, .runningOut: return .critical
            case .closeToLimit: return .warning
            case .healthy: return .normal
            case .level(let severity): return severity
            }
        }

        /// Hover-tooltip detail shared by the bar, the spare note, and the flame: a short numeric
        /// projection of where pace lands at reset, adding the one figure the row doesn't already
        /// show. Blue → the projected cushion ("~35% left at reset"); amber → projected usage
        /// ("~92% used at reset"), the complement of the visible "~N% spare"; red → the overage
        /// ("~12% over limit at reset"), or "~100% used at reset" when projected to land right at
        /// the limit (the promoted-onTrack case, ≤ limit, so there's no overage). `nil` where there's
        /// no pace story (no data, or a plain absolute-band level); terminal "Limit reached" when spent.
        var tooltip: String? {
            switch self {
            case .noData, .level: return nil
            case .spent: return "Limit reached"
            case .healthy(let projectedFraction):
                let left = Int(((1 - projectedFraction) * 100).rounded())
                return "~\(left)% left at reset"
            case .closeToLimit(_, let projectedFraction):
                let used = Int((projectedFraction * 100).rounded())
                return "~\(used)% used at reset"
            case .runningOut(_, let projectedFraction):
                guard projectedFraction > 1 else { return "~100% used at reset" }
                // Floored to 1% so a bar projected even slightly over never reads "~0% over limit".
                let over = max(1, Int(((projectedFraction - 1) * 100).rounded()))
                return "~\(over)% over limit at reset"
            }
        }

    }
}

extension WidgetData.MeterState {
    /// The single escalating warning slot's copy, switching exhaustively over the state so the copy
    /// can never contradict the bar. Blue surfaces its projection only when "always show pacing" is on.
    func warning(alwaysShowPacing: Bool) -> WidgetData.MeterWarning {
        switch self {
        case .spent:
            return .init(text: "Limit reached", flame: true)
        case .runningOut(let eta, _):
            return .init(text: eta, flame: true)
        case .closeToLimit(let spare, _):
            return .init(text: spare, flame: false)
        case .healthy:
            return alwaysShowPacing ? .init(text: tooltip, flame: false) : .none
        case .noData, .level:
            return .none
        }
    }
}
