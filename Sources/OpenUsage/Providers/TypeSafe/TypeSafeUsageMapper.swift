import Foundation

/// Builds metric lines from the TypeSafe `/v1/models` payload. The OpenAPI schema is
/// `ModelMetadataList`: `{ "models": [{ "name": "jev-latest", "description": "...",
/// "release_date": "2026-09-15" }] }`. Only entries with a non-empty string `name` count as models;
/// a missing or non-array `models` field is malformed and returns `nil` so the provider fails loudly.
enum TypeSafeUsageMapper {
    static func lines(from body: Data) -> [MetricLine]? {
        guard let root = ProviderParse.jsonObject(body),
              let entries = root["models"] as? [[String: Any]]
        else {
            return nil
        }

        let models = entries.compactMap { entry -> String? in
            guard let name = (entry["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty
            else {
                return nil
            }
            return name
        }

        return [
            .values(
                label: "Models",
                values: [MetricValue(
                    number: Double(models.count),
                    kind: .count,
                    label: models.count == 1 ? "model" : "models"
                )]
            ),
            .badge(label: "API Status", text: "Connected")
        ]
    }
}
