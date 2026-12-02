extension MetricChartPoint {
    /// The hover readout for this day: the producer's pre-formatted label, or a compact token count as a
    /// fallback. One definition so the inline sparkline and the detail popover never format it differently.
    var readout: String {
        valueLabel ?? (MetricFormatter.number(value, kind: .count, style: .row) + " tokens")
    }
}
