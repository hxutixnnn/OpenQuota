import Foundation

/// Talks to the Nebius Token Factory console billing gateway — the same endpoints the web console
/// uses, because no public API-key billing endpoint exists. The chain to an account balance is two
/// POSTs: resolve the tenant to its billing entities (customer + contract), then read the contract's
/// balance. Success responses come back as HTTP 201, not 200.
struct NebiusUsageClient: Sendable {
    static let entitiesURL = "https://tokenfactory.nebius.com/api-mfe/billing/gateway/root/customers/getBillingEntitiesCreationStatus"
    static let balanceURL = "https://tokenfactory.nebius.com/api-mfe/billing/gateway/root/customers/getBalance"

    var http: any HTTPClient

    init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// Resolves the session's tenant to its billing entities. Body `{"tenantId":"aitenant-…"}`;
    /// response carries `billingEntities.customerId` and `billingEntities.contractId`.
    func fetchBillingEntities(session: NebiusSession) async throws -> HTTPResponse {
        try await post(Self.entitiesURL, session: session, fields: ["tenantId": session.tenantId])
    }

    /// Reads the contract's current balance. Body `{"contractId":"contract-…"}`; response carries
    /// `balance` as a decimal string ("24.99") in the contract's currency (USD).
    func fetchBalance(session: NebiusSession, contractId: String) async throws -> HTTPResponse {
        try await post(Self.balanceURL, session: session, fields: ["contractId": contractId])
    }

    private func post(_ urlString: String, session: NebiusSession, fields: [String: String]) async throws -> HTTPResponse {
        guard let url = URL(string: urlString),
              let body = try? JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        else {
            throw NebiusUsageError.invalidResponse
        }

        return try await http.send(HTTPRequest(
            method: "POST",
            url: url,
            headers: [
                "Accept": "application/json",
                "Content-Type": "application/json",
                "Cookie": session.cookieHeader,
                "X-CSRF-Token": session.csrfToken,
                "X-Tenant-Id": session.tenantId,
                "X-Requested-With": "XMLHttpRequest"
            ],
            body: body,
            timeout: 15
        ))
    }
}

enum NebiusUsageError: Error, LocalizedError, Equatable {
    case connectionFailed
    case invalidResponse
    case requestFailed(Int)

    var errorDescription: String? {
        switch self {
        case .connectionFailed:
            return "Couldn't reach Nebius Token Factory. Check your connection."
        case .invalidResponse:
            return "Nebius Token Factory balance data unavailable. Try again later."
        case .requestFailed(let status):
            return "Nebius Token Factory request failed (HTTP \(status))."
        }
    }
}
