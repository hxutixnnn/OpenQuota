import Foundation
import OpenQuotaCore

/// Projects the live dashboard into the `layout` half of `/v1/limits`: provider order, enablement,
/// open cards, every row's placement and pin, and the copy that row already renders.
///
/// The phone draws these strings as-is. Pace verdicts, used/left wording, reset formats, and the
/// even-pace tick all resolve here — through the same `WidgetData` the Mac's own rows read — so the
/// two surfaces cannot print different words for the same meter.
@MainActor
enum LocalLayoutAPI {
    static func layout(
        store: LayoutStore,
        data: WidgetDataStore,
        now: Date = Date()
    ) -> LimitsLayout {
        LimitsLayout(
            revision: store.layoutRevision,
            settings: LimitsLayout.Settings(
                meterStyle: data.meterStyle.rawValue,
                resetDisplay: data.resetDisplayMode.rawValue,
                alwaysShowPacing: data.alwaysShowPacing
            ),
            providers: store.customizeProviderRows.map { row in
                let provider = row.provider
                let expanded = store.isProviderExpanded(provider.id)
                return LimitsLayout.Provider(
                    id: provider.id,
                    displayName: provider.displayName,
                    enabled: row.isEnabled,
                    expanded: expanded,
                    rows: store.orderedSupportedMetrics(for: provider.id).map { descriptor in
                        self.row(
                            descriptor: descriptor,
                            data: data.data(for: descriptor),
                            placement: store.expandedMetricIDs.contains(descriptor.id) ? .onDemand : .always,
                            pinned: store.isPinned(descriptor.id),
                            enabled: store.isMetricEnabled(descriptor.id),
                            now: now
                        )
                    }
                )
            }
        )
    }

    private static func row(
        descriptor: WidgetDescriptor,
        data: WidgetData,
        placement: LimitsLayout.Row.Placement,
        pinned: Bool,
        enabled: Bool,
        now: Date
    ) -> LimitsLayout.Row {
        let keys = descriptor.limitResources.map(\.key)
        var row = LimitsLayout.Row(
            id: descriptor.id,
            title: data.title,
            placement: placement,
            pinned: pinned,
            enabled: enabled,
            resourceKeys: keys.isEmpty ? nil : keys,
            kind: .text
        )

        if data.isChart, data.hasData, !data.chartPoints.isEmpty {
            row.kind = .chart
            row.points = data.chartPoints.map {
                LimitsLayout.ChartPoint(value: $0.value, label: $0.label, valueLabel: $0.valueLabel)
            }
            row.note = data.chartNote
            return row
        }

        if data.isBounded {
            let state = data.meterState(now: now)
            let warning = state.warning(alwaysShowPacing: data.alwaysShowPacing)
            row.kind = .meter
            row.fill = data.fraction
            row.severity = state.severity.map(Self.wireName)
            row.tick = data.paceTick(for: state, now: now)
            row.headline = data.headline
            row.warning = warning.text
            row.warningFlame = warning.flame
            row.trailing = data.boundedTrailingText(now: now)
            return row
        }

        row.headline = data.unboundedDetail
        row.subtitle = data.unboundedSubtitle
        return row
    }

    private static func wireName(_ severity: WidgetData.MeterSeverity) -> String {
        switch severity {
        case .normal: return "normal"
        case .warning: return "warning"
        case .critical: return "critical"
        }
    }
}
