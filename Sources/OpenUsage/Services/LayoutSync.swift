import Foundation
import OpenQuotaCore

/// Applies a phone-originated `PUT /v1/layout` to the Mac's live stores.
///
/// Everything the phone can change here is something the Mac's own UI can change: provider order,
/// provider enablement, each metric's on/off switch, its Always Visible / On Demand section, its order,
/// its menu-bar pin, and the three display settings that change a row's wording. A card's open/closed
/// state is deliberately *not* one of them: each device keeps its own carets.
/// The write carries the revision it was based on; a mismatch means the Mac moved on and the phone
/// must refetch instead of clobbering.
@MainActor
enum LayoutSync {
    enum Outcome {
        case applied(LimitsLayout)
        /// The phone's snapshot predates the current layout.
        case stale
        /// A field the Mac cannot honour (an unknown pin count, an invalid setting value).
        case invalid(String)
    }

    static func apply(
        _ write: LimitsLayout,
        layout store: LayoutStore,
        data: WidgetDataStore,
        enablement: ProviderEnablementStore
    ) -> Outcome {
        guard write.revision == store.layoutRevision else { return .stale }

        // Validate before mutating anything: a rejected write must leave the layout untouched.
        let known = Set(store.registry.providers.map(\.id))
        let providers = write.providers.filter { known.contains($0.id) }
        for provider in providers {
            guard provider.rows.filter(\.pinned).count <= LayoutStore.maxPinsPerProvider else {
                return .invalid("too_many_pins")
            }
            let metricIDs = Set(store.registry.descriptors(for: provider.id).map(\.id))
            guard provider.rows.allSatisfy({ metricIDs.contains($0.id) }) else {
                return .invalid("unknown_metric")
            }
        }
        guard let meterStyle = WidgetDisplayMode(rawValue: write.settings.meterStyle),
              let resetDisplay = ResetDisplayMode(rawValue: write.settings.resetDisplay) else {
            return .invalid("unknown_setting")
        }

        store.recordingUndoStep {
            for provider in providers {
                apply(provider, store: store, enablement: enablement)
            }
            if !providers.isEmpty { store.providerOrder = providers.map(\.id) }
            store.persistProviderOrder()
            store.persistMetricOrder()
            store.persistExpanded()
            store.persistPins()
            data.meterStyle = meterStyle
            data.resetDisplayMode = resetDisplay
            data.alwaysShowPacing = write.settings.alwaysShowPacing
            store.bumpLayoutRevision()
        }

        return .applied(LocalLayoutAPI.layout(store: store, data: data))
    }

    private static func apply(
        _ provider: LimitsLayout.Provider,
        store: LayoutStore,
        enablement: ProviderEnablementStore
    ) {
        if enablement.isEnabled(provider.id) != provider.enabled {
            enablement.setEnabled(provider.enabled, for: provider.id)
        }
        let orderedIDs = provider.rows.map(\.id)
        if store.metricOrder(for: provider.id) != orderedIDs {
            store.metricOrderByProvider[provider.id] = orderedIDs
        }

        for row in provider.rows {
            // Enablement first: turning a metric on places it, and the Mac's fresh-metric rule may
            // drop it On Demand, so the phone's own placement for this write is applied after it.
            if store.isMetricEnabled(row.id) != row.isOnDashboard {
                store.setMetricEnabled(row.id, row.isOnDashboard)
            }
            let isOnDemand = store.expandedMetricIDs.contains(row.id)
            switch (row.placement, isOnDemand) {
            case (.onDemand, false): store.expandedMetricIDs.insert(row.id)
            case (.always, true): store.expandedMetricIDs.remove(row.id)
            case (.onDemand, true), (.always, false): break
            }
            if store.isPinned(row.id) != row.pinned {
                store.setPinned(row.pinned, for: row.id)
            }
        }
    }
}
