import Foundation

struct NebiusUsageClient: Sendable {
    static let modelsURL = "https://api.tokenfactory.nebius.com/v1/models"

    var http: any HTTPClient

    init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// Available models visible to this key. The endpoint doubles as the key-health check because
    /// Nebius Token Factory exposes no public billing or balance endpoint.
    func fetchModels(apiKey: String) async throws -> HTTPResponse {
        guard let url = URL(string: Self.modelsURL) else {
            throw NebiusUsageError.invalidResponse
        }

        return try await http.send(HTTPRequest(
            method: "GET",
            url: url,
            headers: [
                "Authorization": "Bearer \(apiKey)",
                "Accept": "application/json"
            ],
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
            return "Nebius Token Factory model data unavailable. Try again later."
        case .requestFailed(let status):
            return "Nebius Token Factory request failed (HTTP \(status))."
        }
    }
}
