import Foundation

struct FireworksUsageClient: Sendable {
    var http: any HTTPClient = URLSessionHTTPClient()

    private struct Accounts: Decodable {
        struct Account: Decodable {
            let name: String
            let createTime: String
        }
        let accounts: [Account]
    }

    private struct Summary: Decodable {
        struct Item: Decodable {
            struct Money: Decodable {
                let currencyCode: String
                let units: String?
                let nanos: Int?
            }
            let totalCost: Money
        }
        let lineItems: [Item]
    }

    func balance(key: String, funded: Double, now: Date) async throws -> Double {
        let base = URL(string: "https://api.fireworks.ai/v1/accounts")!
        let accounts = try await get(Accounts.self, url: base, key: key)
        guard let account = accounts.accounts.first,
              account.name.range(of: #"^accounts/[a-zA-Z0-9_-]+$"#, options: .regularExpression) != nil,
              let created = (try? Date(account.createTime, strategy: .iso8601.time(includingFractionalSeconds: true)))
                  ?? (try? Date(account.createTime, strategy: .iso8601)),
              funded.isFinite, funded >= 0 else { throw FireworksError.unavailable }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let end = calendar.startOfDay(for: now).addingTimeInterval(86400)
        let url = base.appendingPathComponent(String(account.name.dropFirst(9)))
            .appendingPathComponent("billing/summary")
            .appending(queryItems: [
                URLQueryItem(name: "startTime", value: created.ISO8601Format()),
                URLQueryItem(name: "endTime", value: end.ISO8601Format())
            ])
        let summary = try await get(Summary.self, url: url, key: key)
        let spend = try summary.lineItems.reduce(0.0) { sum, item in
            let cost = item.totalCost
            guard cost.currencyCode == "USD", let units = Int64(cost.units ?? "0"),
                  (-999999999...999999999).contains(cost.nanos ?? 0) else { throw FireworksError.unavailable }
            return sum + Double(units) + Double(cost.nanos ?? 0) / 1e9
        }
        return max(0, funded - spend)
    }

    private func get<T: Decodable>(_ type: T.Type, url: URL, key: String) async throws -> T {
        let response = try await http.send(HTTPRequest(method: "GET", url: url,
            headers: ["Authorization": "Bearer " + key], timeout: 40))
        if [401, 403].contains(response.statusCode) { throw FireworksError.rejected }
        guard (200..<300).contains(response.statusCode) else { throw FireworksError.unavailable }
        return try JSONDecoder().decode(type, from: response.body)
    }
}
