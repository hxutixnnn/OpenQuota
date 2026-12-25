import Foundation

struct FireworksAuthStore: Sendable {
    var openCode = OpenCodeAuthStore()

    func key() -> String? {
        let sql = """
            SELECT json_extract(value, '$.key') FROM credential
            WHERE integration_id = 'fireworks-ai' AND (active IS NULL OR active = 1)
            AND json_extract(value, '$.type') = 'key'
            ORDER BY active DESC, time_updated DESC, id DESC LIMIT 1
            """
        guard let key = try? openCode.sqlite.queryValue(path: openCode.dataDirectory + "/opencode.db", sql: sql),
              key.hasPrefix("fw_"), key.count > 3 else { return nil }
        return key
    }
}

@MainActor
final class FireworksProvider: ProviderRuntime {
    let provider = Provider(id: "fireworks", displayName: "Fireworks AI", icon: .providerMark("fireworks"),
                            links: [ProviderLink(label: "Dashboard", url: "https://app.fireworks.ai")])
    let authStore = FireworksAuthStore()
    let client = FireworksUsageClient()

    var widgetDescriptors: [WidgetDescriptor] {
        [.values(id: "fireworks.balance", provider: provider, title: "Balance",
                 metricLabel: "Balance", selection: .kind(.dollars))]
    }

    func hasLocalCredentials() async -> Bool {
        await loadOffMainActor { [authStore] in authStore.key() != nil }
    }

    func refresh() async -> ProviderSnapshot {
        guard let key = await loadOffMainActor({ [authStore] in authStore.key() }) else {
            return .error(provider: provider, error: FireworksError.missingKey)
        }
        let funded = UserDefaults.standard.object(forKey: "fireworksFundedUSD") as? Double ?? 6
        do {
            let balance = try await client.balance(key: key, funded: funded, now: Date())
            return .make(provider: provider, plan: "Estimated", lines: [
                .values(label: "Balance", values: [MetricValue(number: balance, kind: .dollars)])
            ], refreshedAt: Date())
        } catch {
            return .error(provider: provider, error: error as? FireworksError ?? FireworksError.unavailable)
        }
    }
}

enum FireworksError: LocalizedError {
    case missingKey, unavailable, rejected

    var errorDescription: String? {
        switch self {
        case .missingKey: "Connect Fireworks AI in OpenCode."
        case .unavailable: "Fireworks billing summary unavailable."
        case .rejected: "Check your Fireworks API key and billing permissions in OpenCode."
        }
    }
}
