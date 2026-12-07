import Foundation

/// The versioned, credential-free quota payload returned by `/v1/limits`.
public struct LimitsSnapshot: Sendable {
    package static let currentSchema = "openusage.limits.v1"

    public let schema: String
    public let generatedAt: Date
    public let providers: [String: Provider]
    public let errors: [ProviderError]
    /// Present when the publisher can describe the dashboard layout. Older Macs omit it.
    public let layout: LimitsLayout?

    package init(
        generatedAt: Date, providers: [String: Provider], errors: [ProviderError],
        layout: LimitsLayout? = nil
    ) {
        schema = Self.currentSchema
        self.generatedAt = generatedAt
        self.providers = providers
        self.errors = errors
        self.layout = layout
    }

    /// Reads the same fractional-second ISO 8601 timestamps that the Mac publishes.
    public static func decode(from data: Data) throws -> Self {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let timestamp = try container.decode(String.self)
            guard let date = OpenUsageISO8601.date(from: timestamp) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid limits timestamp")
            }
            return date
        }
        let snapshot = try decoder.decode(WireSnapshot.self, from: data)
        guard snapshot.schema == currentSchema else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: [WireSnapshot.CodingKeys.schema], debugDescription: "Unsupported limits schema"
            ))
        }
        return Self(
            generatedAt: snapshot.generatedAt, providers: snapshot.providers,
            errors: snapshot.errors, layout: snapshot.layout
        )
    }

    package func encode() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(OpenUsageISO8601.string(from: date))
        }
        return try encoder.encode(WireSnapshot(
            schema: schema, generatedAt: generatedAt, providers: providers,
            errors: errors, layout: layout
        ))
    }

    private struct WireSnapshot: Codable {
        let schema: String
        let generatedAt: Date
        let providers: [String: Provider]
        let errors: [ProviderError]
        let layout: LimitsLayout?

        enum CodingKeys: String, CodingKey {
            case schema, generatedAt, providers, errors, layout
        }
    }

    public struct ProviderError: Codable, Sendable {
        public let providerID: String
        public let message: String

        package init(providerID: String, message: String) {
            self.providerID = providerID
            self.message = message
        }

        enum CodingKeys: String, CodingKey {
            case providerID = "providerId"
            case message
        }
    }

    public struct Provider: Codable, Sendable {
        public let displayName: String
        public let plan: String?
        public let fetchedAt: Date
        public let expiresAt: Date
        public let stale: Bool
        public let resources: [String: Resource]

        package init(
            displayName: String, plan: String?, fetchedAt: Date, expiresAt: Date,
            stale: Bool, resources: [String: Resource]
        ) {
            self.displayName = displayName
            self.plan = plan
            self.fetchedAt = fetchedAt
            self.expiresAt = expiresAt
            self.stale = stale
            self.resources = resources
        }
    }

    public struct Resource: Codable, Sendable {
        public enum Kind: String, Hashable, Codable, Sendable {
            case consumption
            case balance
        }

        public let kind: Kind
        public let unit: String
        public package(set) var used: Double?
        public package(set) var available: Double?
        public package(set) var limit: Double?
        public package(set) var remaining: Double?
        public package(set) var utilization: Double?
        public package(set) var resetsAt: Date?
        public package(set) var windowSeconds: Double?
        public package(set) var expiresAt: [Date]?
        public package(set) var estimated: Bool?

        package init(kind: Kind, unit: String) {
            self.kind = kind
            self.unit = unit
        }
    }
}
