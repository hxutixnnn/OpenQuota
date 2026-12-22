import Foundation

/// One UTC calendar day of organization spend, already summed across every cost line in the bucket.
struct OpenAIPlatformDailyCost: Hashable, Sendable {
    /// `yyyy-MM-dd` in UTC — the bucket's start day.
    var day: String
    var amountUSD: Double
}

/// The parts of one `GET /v1/organization/costs` page the provider needs to paginate.
struct OpenAIPlatformCostPage: Sendable {
    var costs: [OpenAIPlatformDailyCost]
    var hasMore: Bool
    var nextPage: String?
}

enum OpenAIPlatformUsageError: Error, LocalizedError, Equatable {
    case connectionFailed
    case invalidResponse
    case malformedPage(String)
    case requestFailed(Int)
    case rateLimited
    case serverError(Int)
    case paginationLimit

    var errorDescription: String? {
        switch self {
        case .connectionFailed:
            return "Couldn't reach OpenAI. Check your connection."
        case .invalidResponse:
            return "OpenAI usage data unavailable. Try again later."
        case .malformedPage(let reason):
            return "OpenAI returned an unexpected cost response (\(reason)). Try again later."
        case .requestFailed(let status):
            return "OpenAI cost request failed (HTTP \(status))."
        case .rateLimited:
            return "OpenAI is rate-limiting usage requests. Try again in a minute."
        case .serverError(let status):
            return "OpenAI's usage service is having trouble (HTTP \(status)). Try again later."
        case .paginationLimit:
            return "OpenAI returned too many cost pages in one refresh. Try again later."
        }
    }
}

/// Calls OpenAI's Organization Costs API with an Organization Admin key (`sk-admin-…`). The endpoint
/// returns one daily bucket per page section and can paginate, so this client follows `next_page` until
/// `has_more` is false, with a page cap and a repeated-page guard so a bad response can't spin forever.
struct OpenAIPlatformUsageClient: Sendable {
    static let costsURL = "https://api.openai.com/v1/organization/costs"
    static let bucketWidth = "1d"
    static let pageSize = 31
    static let pageCap = 4

    var http: any HTTPClient

    init(http: any HTTPClient = URLSessionHTTPClient()) {
        self.http = http
    }

    /// Every daily bucket from `startTime` onward, merged across pages. Throws a typed error for a
    /// rejected key, a missing scope, rate limiting, server trouble, or a malformed page.
    func fetchDailyCosts(
        apiKey: String,
        startTime: Date,
        limit: Int = OpenAIPlatformUsageClient.pageSize,
        maxPages: Int = OpenAIPlatformUsageClient.pageCap
    ) async throws -> [OpenAIPlatformDailyCost] {
        var all: [OpenAIPlatformDailyCost] = []
        var page: String?
        var seenPages = Set<String>()

        for _ in 0..<max(1, maxPages) {
            let response: HTTPResponse
            do {
                response = try await http.send(HTTPRequest(
                    method: "GET",
                    url: try Self.makeCostsURL(startTime: startTime, limit: limit, page: page),
                    headers: [
                        "Authorization": "Bearer \(apiKey)",
                        "Accept": "application/json"
                    ],
                    timeout: 15
                ))
            } catch let error as OpenAIPlatformUsageError {
                throw error
            } catch let error as OpenAIPlatformAuthError {
                throw error
            } catch {
                throw OpenAIPlatformUsageError.connectionFailed
            }

            try Self.validate(response)
            let parsed = try OpenAIPlatformUsageMapper.costPage(from: response.body)
            all.append(contentsOf: parsed.costs)
            guard parsed.hasMore else { return all }

            guard let next = parsed.nextPage, !next.isEmpty else {
                throw OpenAIPlatformUsageError.malformedPage("has_more is true but next_page is missing")
            }
            // A page token that repeats would loop forever; treat it as a malformed response.
            guard seenPages.insert(next).inserted else {
                throw OpenAIPlatformUsageError.malformedPage("pagination cursor repeated")
            }
            page = next
        }

        throw OpenAIPlatformUsageError.paginationLimit
    }

    private static func makeCostsURL(startTime: Date, limit: Int, page: String?) throws -> URL {
        guard var components = URLComponents(string: costsURL) else {
            throw OpenAIPlatformUsageError.invalidResponse
        }
        var query = [
            URLQueryItem(name: "start_time", value: String(Int(startTime.timeIntervalSince1970))),
            URLQueryItem(name: "bucket_width", value: bucketWidth),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let page {
            query.append(URLQueryItem(name: "page", value: page))
        }
        components.queryItems = query
        guard let url = components.url else {
            throw OpenAIPlatformUsageError.invalidResponse
        }
        return url
    }

    private static func validate(_ response: HTTPResponse) throws {
        switch response.statusCode {
        case 200..<300:
            return
        case 401:
            throw OpenAIPlatformAuthError.invalidKey
        case 403:
            throw OpenAIPlatformAuthError.insufficientPermissions
        case 429:
            throw OpenAIPlatformUsageError.rateLimited
        case 500..<600:
            throw OpenAIPlatformUsageError.serverError(response.statusCode)
        default:
            throw OpenAIPlatformUsageError.requestFailed(response.statusCode)
        }
    }
}
