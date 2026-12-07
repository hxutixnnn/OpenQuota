import Foundation

/// Talks to the Nebius Token Factory console billing gateway — the same endpoints the web console
/// uses, because no public API-key billing endpoint exists. The chain to an account balance is two
/// POSTs: resolve the tenant to its billing entities (customer + contract), then read the contract's
/// balance. Success responses come back as HTTP 201, not 200.
struct NebiusUsageClient: Sendable {
    static let entitiesURL = "https://tokenfactory.nebius.com/api-mfe/billing/gateway/root/customers/getBillingEntitiesCreationStatus"
    static let balanceURL = "https://tokenfactory.nebius.com/api-mfe/billing/gateway/root/customers/getBalance"
    /// The console page whose server-rendered bootstrap carries the CSRF token and the active
    /// organization tenant id — the exact two values the SPA itself starts with.
    static let bootstrapURL = "https://tokenfactory.nebius.com/organization/payments"

    var http: any HTTPClient

    init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// Reads the console bootstrap page with nothing but the session cookies — the same GET the
    /// browser makes. The HTML answers with the CSRF token embedded in the bootstrap JSON and the
    /// active tenant rendered in the billing details.
    func fetchBootstrap(cookieHeader: String) async throws -> HTTPResponse {
        guard let url = URL(string: Self.bootstrapURL) else { throw NebiusUsageError.invalidResponse }
        return try await http.send(HTTPRequest(
            method: "GET",
            url: url,
            headers: [
                "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                "Cookie": cookieHeader,
                "Referer": "https://tokenfactory.nebius.com/organization/payments"
            ],
            body: nil,
            timeout: 15
        ))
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
                "Origin": "https://tokenfactory.nebius.com",
                "Referer": "https://tokenfactory.nebius.com/organization/payments",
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
