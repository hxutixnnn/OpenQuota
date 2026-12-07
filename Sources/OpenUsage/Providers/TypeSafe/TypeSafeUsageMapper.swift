import Foundation

/// Builds metric lines from the TypeSafe console billing payload. `GET /api/billing/balance`
/// answers `{"balanceCents":499}`; cents convert to the dollars figure the console shows as
/// available credits. A missing or malformed `balanceCents` returns `nil` so the provider fails
/// loudly instead of showing a wrong zero.
enum TypeSafeUsageMapper {
    static func lines(from body: Data) -> [MetricLine]? {
        guard let root = ProviderParse.jsonObject(body),
              let cents = ProviderParse.number(root["balanceCents"])
        else {
            return nil
        }

        return [
            .values(
                label: "Balance",
                values: [MetricValue(number: cents / 100, kind: .dollars)]
            )
        ]
    }
}
