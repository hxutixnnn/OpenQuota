import Foundation

/// Whether a provider's daily spend history may be added across Macs. Every provider with shared
/// spend tiles declares this explicitly so a future account-wide source cannot silently double-count.
package struct UsageHistoryDescriptor: Hashable, Sendable {
    package enum Scope: String, Hashable, Sendable {
        case machineLocal
        case accountWide
    }

    package let scope: Scope
    package let estimatedCost: Bool
    package let sourceNote: String

    package init(scope: Scope, estimatedCost: Bool, sourceNote: String) {
        self.scope = scope
        self.estimatedCost = estimatedCost
        self.sourceNote = sourceNote
    }
}
