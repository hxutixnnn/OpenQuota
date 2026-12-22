import Foundation

@MainActor
final class OpenAIPlatformProvider: ProviderRuntime {
    let provider = Provider(
        id: "openai",
        displayName: "OpenAI Platform",
        icon: .providerMark("openai"),
        links: [
            ProviderLink(label: "Usage", url: "https://platform.openai.com/usage"),
            ProviderLink(label: "Admin Keys", url: "https://platform.openai.com/settings/organization/admin-keys")
        ]
    )

    let authStore: OpenAIPlatformAuthStore
    let usageClient: OpenAIPlatformUsageClient
    let now: @Sendable () -> Date

    init(
        authStore: OpenAIPlatformAuthStore = OpenAIPlatformAuthStore(),
        usageClient: OpenAIPlatformUsageClient = OpenAIPlatformUsageClient(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.authStore = authStore
        self.usageClient = usageClient
        self.now = now
    }

    var widgetDescriptors: [WidgetDescriptor] {
        [
            .values(id: "openai.month", provider: provider, title: "This Month",
                    metricLabel: "This Month", selection: .kind(.dollars), isUsagePeriod: true),
            .usageTrend(provider: provider),
            .values(id: "openai.today", provider: provider, title: "Today",
                    metricLabel: "Today", selection: .kind(.dollars), isUsagePeriod: true),
            .values(id: "openai.week", provider: provider, title: "This Week",
                    metricLabel: "This Week", selection: .kind(.dollars), isUsagePeriod: true)
        ]
    }

    func hasLocalCredentials() async -> Bool {
        // Same source as `refresh()`: a stored or environment-exported Admin key.
        await loadOffMainActor { [authStore] in authStore.loadAPIKey() } != nil
    }

    func refresh() async -> ProviderSnapshot {
        guard let apiKey = await loadOffMainActor({ [authStore] in authStore.loadAPIKey() }) else {
            return ProviderSnapshot.error(provider: provider, error: OpenAIPlatformAuthError.missingKey)
        }

        let refreshedAt = now()
        do {
            let costs = try await usageClient.fetchDailyCosts(
                apiKey: apiKey,
                startTime: OpenAIPlatformUsageMapper.costsStartTime(now: refreshedAt),
                limit: OpenAIPlatformUsageMapper.costsLimit(now: refreshedAt)
            )
            let lines = OpenAIPlatformUsageMapper.metricLines(from: costs, now: refreshedAt)
            return ProviderSnapshot.make(provider: provider, plan: nil, lines: lines, refreshedAt: refreshedAt)
        } catch let error as OpenAIPlatformAuthError {
            return ProviderSnapshot.error(provider: provider, error: error)
        } catch let error as OpenAIPlatformUsageError {
            return ProviderSnapshot.error(provider: provider, error: error)
        } catch {
            return ProviderSnapshot.error(provider: provider, error: OpenAIPlatformUsageError.connectionFailed)
        }
    }
}

extension OpenAIPlatformProvider: APIKeyManaging {
    var apiKeyStatus: APIKeyStatus { authStore.keyStatus() }
    var apiKeySectionTitle: String { "Admin API Key" }
    var apiKeyPlaceholder: String { "sk-admin-…" }
    func currentAPIKey() -> String? { authStore.currentAPIKey() }
    func saveAPIKey(_ key: String) throws { try authStore.saveAPIKey(key) }
    func deleteAPIKey() throws { try authStore.deleteAPIKey() }
}
