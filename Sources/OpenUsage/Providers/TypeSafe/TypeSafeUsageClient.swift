import Foundation

struct TypeSafeUsageClient: Sendable {
    static let modelsURL = "https://api.typesafe.ai/v1/models"

    var http: any HTTPClient

    init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// Available models visible to this key. The endpoint doubles as the key-health check because
    /// TypeSafe exposes no public billing or balance endpoint.
    func fetchModels(apiKey: String) async throws -> HTTPResponse {
        guard let url = URL(string: Self.modelsURL) else {
            throw TypeSafeUsageError.invalidResponse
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

enum TypeSafeUsageError: Error, LocalizedError, Equatable {
    case connectionFailed
    case invalidResponse
    case requestFailed(Int)

    var errorDescription: String? {
        switch self {
        case .connectionFailed:
            return "Couldn't reach TypeSafe. Check your connection."
        case .invalidResponse:
            return "TypeSafe model data unavailable. Try again later."
        case .requestFailed(let status):
            return "TypeSafe request failed (HTTP \(status))."
        }
    }
}
