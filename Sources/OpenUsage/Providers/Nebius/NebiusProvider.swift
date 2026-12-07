import Foundation

@MainActor
final class NebiusProvider: ProviderRuntime {
    let provider = Provider(
        id: "nebius",
        displayName: "Nebius Token Factory",
        icon: .providerMark("nebius"),
        links: [
            ProviderLink(label: "Usage", url: "https://tokenfactory.nebius.com/organization/usage"),
            ProviderLink(label: "API Keys", url: "https://tokenfactory.nebius.com/api-keys")
        ]
    )

    let authStore: NebiusAuthStore
    let usageClient: NebiusUsageClient
    let now: @Sendable () -> Date

    init(
        authStore: NebiusAuthStore = NebiusAuthStore(),
        usageClient: NebiusUsageClient = NebiusUsageClient(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.authStore = authStore
        self.usageClient = usageClient
        self.now = now
    }

    var widgetDescriptors: [WidgetDescriptor] {
        [
            .values(id: "nebius.models", provider: provider, title: "Models",
                    metricLabel: "Models", selection: .kind(.count)),
            .badge(id: "nebius.status", provider: provider, title: "API Status",
                   metricLabel: "API Status")
        ]
    }

    func hasLocalCredentials() async -> Bool {
        // Same source as `refresh()`: a stored or environment-exported API key.
        await loadOffMainActor { [authStore] in authStore.loadAPIKey() } != nil
    }

    func refresh() async -> ProviderSnapshot {
        guard let auth = await loadOffMainActor({ [authStore] in authStore.loadAPIKey() }) else {
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.missingKey)
        }

        let result = await load { try await usageClient.fetchModels(apiKey: auth.apiKey) }
        switch result {
        case .success(let body):
            guard let lines = NebiusUsageMapper.lines(from: body) else {
                return ProviderSnapshot.error(provider: provider, error: NebiusUsageError.invalidResponse)
            }
            return ProviderSnapshot.make(provider: provider, plan: nil, lines: lines, refreshedAt: now())
        case .authFailure:
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.invalidKey)
        case .failed(let error):
            return ProviderSnapshot.error(provider: provider, error: error)
        }
    }

    /// Run the models call and classify the outcome: the raw body on 2xx, an auth failure on
    /// 401/403, or a typed failure for any other non-2xx or transport error.
    private func load(_ call: () async throws -> HTTPResponse) async -> EndpointResult {
        do {
            let response = try await call()
            if response.statusCode == 401 || response.statusCode == 403 { return .authFailure }
            guard (200..<300).contains(response.statusCode) else {
                return .failed(.requestFailed(response.statusCode))
            }
            return .success(response.body)
        } catch {
            return .failed(.connectionFailed)
        }
    }
}

extension NebiusProvider: APIKeyManaging {
    var apiKeyStatus: APIKeyStatus { authStore.keyStatus() }
    func currentAPIKey() -> String? { authStore.currentAPIKey() }
    func saveAPIKey(_ key: String) throws { try authStore.saveAPIKey(key) }
    func deleteAPIKey() throws { try authStore.deleteAPIKey() }
}

private enum EndpointResult {
    case success(Data)
    case authFailure
    case failed(NebiusUsageError)
}
