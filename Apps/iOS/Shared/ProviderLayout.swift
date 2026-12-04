import Foundation

/// The user's provider order, hidden providers and collapsed cards, shared by the app and widgets.
struct ProviderLayout: Equatable, Sendable {
    var order: [String]
    var hidden: Set<String>
    var collapsed: Set<String>

    static var stored: ProviderLayout {
        ProviderLayout(order: SharedStore.providerOrder, hidden: SharedStore.hiddenProviders, collapsed: SharedStore.collapsedProviders)
    }

    func save() {
        SharedStore.providerOrder = order
        SharedStore.hiddenProviders = hidden
        SharedStore.collapsedProviders = collapsed
    }

    /// Every provider in the custom order; providers the user never placed keep the default order after it.
    func arranged(_ rows: [ProviderRows]) -> [ProviderRows] {
        let position = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.enumerated()
            .sorted { lhs, rhs in
                let (l, r) = (position[lhs.element.id] ?? Int.max, position[rhs.element.id] ?? Int.max)
                return l == r ? lhs.offset < rhs.offset : l < r
            }
            .map(\.element)
    }

    func visible(_ rows: [ProviderRows]) -> [ProviderRows] {
        arranged(rows).filter { !hidden.contains($0.id) }
    }
}
