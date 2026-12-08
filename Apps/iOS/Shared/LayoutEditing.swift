import Foundation
import OpenQuotaCore

/// Where a dragged metric should land: a section, and the row it goes before (`nil` = end of section).
struct RowDrop: Equatable {
    var placement: LimitsLayout.Row.Placement
    var before: String?
}

/// Pure layout edits. The Mac owns the layout; these only change the mutable parts the contract
/// allows (provider order, enablement, open state, row order/placement, pins, settings) and never
/// touch the Mac-resolved copy on a row.
extension LimitsLayout {
    var enabledProviders: [Provider] { providers.filter(\.enabled) }

    func provider(id: String) -> Provider? { providers.first { $0.id == id } }

    @discardableResult
    mutating func setEnabled(_ enabled: Bool, for providerID: String) -> Bool {
        guard let index = providers.firstIndex(where: { $0.id == providerID }),
              providers[index].enabled != enabled else { return false }
        providers[index].enabled = enabled
        return true
    }

    /// Drag-to-reorder for the provider list. `targetID` is the provider the dragged one goes above;
    /// nil drops it at the end.
    @discardableResult
    mutating func moveProvider(_ providerID: String, before targetID: String?) -> Bool {
        guard providerID != targetID,
              let from = providers.firstIndex(where: { $0.id == providerID }) else { return false }
        var reordered = providers
        let provider = reordered.remove(at: from)
        if let targetID, let to = reordered.firstIndex(where: { $0.id == targetID }) {
            reordered.insert(provider, at: to)
        } else {
            reordered.append(provider)
        }
        guard reordered.map(\.id) != providers.map(\.id) else { return false }
        providers = reordered
        return true
    }

    /// Drag-to-reorder from a SwiftUI `List` `onMove`.
    @discardableResult
    mutating func moveProviders(fromOffsets source: IndexSet, toOffset destination: Int) -> Bool {
        let reordered = Self.reordered(providers, fromOffsets: source, toOffset: destination)
        guard reordered.map(\.id) != providers.map(\.id) else { return false }
        providers = reordered
        return true
    }

    /// Moves a metric within its section or across the Always Visible / On Demand divider. The flat
    /// `rows` array stays the single order; sections are projections of it, exactly like the Mac.
    @discardableResult
    mutating func moveRow(
        _ rowID: String, in providerID: String, to drop: RowDrop
    ) -> Bool {
        guard let providerIndex = providers.firstIndex(where: { $0.id == providerID }),
              let rowIndex = providers[providerIndex].rows.firstIndex(where: { $0.id == rowID }),
              drop.before != rowID else { return false }
        var row = providers[providerIndex].rows.remove(at: rowIndex)
        row.placement = drop.placement
        if let before = drop.before,
           let target = providers[providerIndex].rows.firstIndex(where: { $0.id == before }) {
            providers[providerIndex].rows.insert(row, at: target)
        } else {
            providers[providerIndex].rows.append(row)
        }
        return true
    }

    @discardableResult
    mutating func setPinned(_ pinned: Bool, rowID: String, in providerID: String) -> Bool {
        guard let providerIndex = providers.firstIndex(where: { $0.id == providerID }),
              let rowIndex = providers[providerIndex].rows.firstIndex(where: { $0.id == rowID }),
              providers[providerIndex].rows[rowIndex].pinned != pinned else { return false }
        providers[providerIndex].rows[rowIndex].pinned = pinned
        return true
    }

    /// Turns one metric on or off on the shared dashboard. Like the Mac's Customize switch: a metric
    /// that is off stays in this list (and in the Mac's), so it can be turned back on from either side.
    @discardableResult
    mutating func setRowEnabled(_ enabled: Bool, rowID: String, in providerID: String) -> Bool {
        guard let providerIndex = providers.firstIndex(where: { $0.id == providerID }),
              let rowIndex = providers[providerIndex].rows.firstIndex(where: { $0.id == rowID }),
              providers[providerIndex].rows[rowIndex].isOnDashboard != enabled else { return false }
        providers[providerIndex].rows[rowIndex].enabled = enabled
        return true
    }

    func pinnedCount(in providerID: String) -> Int {
        provider(id: providerID)?.rows.filter(\.pinned).count ?? 0
    }

    /// A Mac that predates the layout contract publishes no `layout`. Keep those phones usable with a
    /// plain alphabetical, all-enabled render instead of a blank screen; this path never reorders or
    /// hides anything the user customized on the phone.
    static func legacy(from snapshot: LimitsSnapshot) -> LimitsLayout {
        let providers = snapshot.providerRows.map { rows in
            Provider(
                id: rows.id,
                displayName: rows.name,
                enabled: true,
                expanded: false,
                rows: rows.rows.map { row in
                    let used = row.fractionUsed
                    return Row(
                        id: "\(rows.id).\(row.id)",
                        title: row.title,
                        placement: .always,
                        pinned: false,
                        kind: used == nil ? .text : .meter,
                        fill: used.map { 1 - $0 },
                        severity: row.severity.wireName,
                        headline: row.headline,
                        trailing: used == nil ? nil : row.resetText
                    )
                }
            )
        }
        return LimitsLayout(
            revision: 0,
            settings: Settings(meterStyle: "remaining", resetDisplay: "relative", alwaysShowPacing: false),
            providers: providers
        )
    }

    private static func reordered<T>(_ items: [T], fromOffsets source: IndexSet, toOffset destination: Int) -> [T] {
        let indexes = source.sorted()
        guard !indexes.isEmpty else { return items }
        let moving = indexes.map { items[$0] }
        var rest = items
        for index in indexes.reversed() { rest.remove(at: index) }
        let removedBefore = indexes.filter { $0 < destination }.count
        let insertAt = max(0, min(rest.count, destination - removedBefore))
        rest.insert(contentsOf: moving, at: insertAt)
        return rest
    }
}

extension LimitsSnapshot {
    /// The dashboard's provider order, and the enabled set, as the Mac published them. Used by the
    /// widgets and the offline render.
    func widgetProviders(layout: LimitsLayout?) -> [ProviderRows] {
        let all = providerRows
        guard let layout else { return all }
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return layout.providers.filter(\.enabled).compactMap { byID[$0.id] }
    }
}
