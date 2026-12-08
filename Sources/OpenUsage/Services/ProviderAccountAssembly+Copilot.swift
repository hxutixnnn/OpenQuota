import Foundation

extension ProviderAccountAssembly {
    /// Records every named GitHub account in the registry, in discovery order, so the account the
    /// plain card used before keeps the bare `copilot` id. Cards appear once a second account is
    /// found; a lone account stays on the plain card and no cache identity is stamped for it.
    mutating func applyCopilot(_ accounts: [CopilotAccountIdentity], accountsStore: ProviderAccountsStore) {
        guard !accounts.isEmpty else { return }
        let records = accountsStore.reconcile(with: accounts.map { account in
            ProviderAccountsStore.Observation(
                family: "copilot", identityKey: account.key, label: account.login,
                // Copilot has no default-home concept; the anchor only records where the login was found.
                sources: [ProviderAccountSource(kind: .defaultHome, anchor: "gh:\(account.host)", holdsDefaultSource: false)]
            )
        })
        guard accounts.count > 1 else { return }
        copilotCards = records.compactMap { record in
            guard record.family == "copilot", !record.removedTombstone,
                  let account = accounts.first(where: { $0.key == record.identityKey })
            else { return nil }
            return CopilotAccountCard(id: record.id, identity: account, displayName: "Copilot: \(account.label)")
        }
        for card in copilotCards { setIdentityKey(card.identity.key, forCard: card.id) }
    }
}
