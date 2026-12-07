import Foundation

/// Builds metric lines from the Nebius Token Factory `/v1/models` payload. The OpenAPI schema is
/// `ListModelResponse`: `{ "object": "list", "data": [{ "id": "meta-llama/Llama-3.3-70B-Instruct",
/// "object": "model", ... }] }`. Only entries with a non-empty string `id` count as models; a missing
/// or non-array `data` field is malformed and returns `nil` so the provider fails loudly.
enum NebiusUsageMapper {
    static func lines(from body: Data) -> [MetricLine]? {
        guard let root = ProviderParse.jsonObject(body),
              let entries = root["data"] as? [[String: Any]]
        else {
            return nil
        }

        let models = entries.compactMap { entry -> String? in
            guard let id = (entry["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !id.isEmpty
            else {
                return nil
            }
            return id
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
