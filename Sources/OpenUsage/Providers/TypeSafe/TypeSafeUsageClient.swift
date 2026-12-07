import Foundation

/// Talks to the TypeSafe console API — the same endpoints the web console uses, because no public
/// API-key billing endpoint exists. Auth is the session cookie alone; the balance endpoint is a
/// plain GET and answers `{"balanceCents":499}` for the session's active organization (the console
/// keeps the org selection in the cookies, so a capture tracks the org it was copied from).
struct TypeSafeUsageClient: Sendable {
    static let balanceURL = "https://console.typesafe.ai/api/billing/balance"

    var http: any HTTPClient

    init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// The active organization's credit balance in cents.
    func fetchBalance(session: TypeSafeSession) async throws -> HTTPResponse {
        guard let url = URL(string: Self.balanceURL) else {
            throw TypeSafeUsageError.invalidResponse
        }

        return try await http.send(HTTPRequest(
            method: "GET",
            url: url,
            headers: [
                "Accept": "application/json",
                "Cookie": session.cookieHeader,
                // The console API refuses cross-origin-shaped calls (403 'Cross-origin request
                // refused') — the browser always sends these, so the client must too.
                "Origin": "https://console.typesafe.ai",
                "Referer": "https://console.typesafe.ai/"
            ],
            timeout: 15
        ))
    }
}

enum TypeSafeUsageError: Error, LocalizedError, Equatable {
    case connectionFailed
    case invalidResponse
    case requestFailed(Int)

    var errorDescription: String? {
        switch self {
        case .connectionFailed:
            return "Couldn't reach TypeSafe. Check your connection."
        case .invalidResponse:
            return "TypeSafe balance data unavailable. Try again later."
        case .requestFailed(let status):
            return "TypeSafe request failed (HTTP \(status))."
        }
    }
}
