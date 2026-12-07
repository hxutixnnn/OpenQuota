import Foundation

/// Builds metric lines from the Nebius console billing gateway payloads. The gateway answers in
/// proto3 JSON: default-valued fields are omitted, decimals are strings, and success is HTTP 201.
/// A missing or malformed shape returns `nil` so the provider fails loudly instead of showing a
/// wrong zero.
enum NebiusUsageMapper {
    /// The contract id out of `getBillingEntitiesCreationStatus`:
    /// `{"successfullyCreated":true,"billingEntities":{"customerId":"customer-…","contractId":"contract-…"}}`.
    static func contractID(fromEntitiesBody body: Data) -> String? {
        guard let root = ProviderParse.jsonObject(body),
              let entities = root["billingEntities"] as? [String: Any],
              let id = (entities["contractId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !id.isEmpty
        else {
            return nil
        }
        return id
    }

    /// The balance line out of `getBalance`: `{"balance":"24.99","ledgerId":"…","contractId":"…"}`.
    /// The balance is a decimal string in the contract's currency; Nebius bills in USD, matching the
    /// dollar figure the console header shows. Negative balances (overdrawn) pass through — they are
    /// real account states, not parse failures.
    static func lines(fromBalanceBody body: Data) -> [MetricLine]? {
        guard let root = ProviderParse.jsonObject(body),
              let balance = ProviderParse.number(root["balance"])
        else {
            return nil
        }

        return [
            .values(
                label: "Balance",
                values: [MetricValue(number: balance, kind: .dollars)]
            )
        ]
    }
}
