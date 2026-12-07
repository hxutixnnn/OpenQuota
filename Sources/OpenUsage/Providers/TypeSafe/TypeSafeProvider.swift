import Foundation

@MainActor
final class TypeSafeProvider: ProviderRuntime {
    let provider = Provider(
        id: "typesafe",
        displayName: "TypeSafe",
        icon: .providerMark("typesafe"),
        links: [
            ProviderLink(label: "Dashboard", url: "https://console.typesafe.ai"),
            ProviderLink(label: "Usage", url: "https://console.typesafe.ai")
        ]
    )

    let authStore: TypeSafeAuthStore
    let usageClient: TypeSafeUsageClient
    let now: @Sendable () -> Date

    init(
        authStore: TypeSafeAuthStore = TypeSafeAuthStore(),
        usageClient: TypeSafeUsageClient = TypeSafeUsageClient(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.authStore = authStore
        self.usageClient = usageClient
        self.now = now
    }

    var widgetDescriptors: [WidgetDescriptor] {
        [
            .values(id: "typesafe.models", provider: provider, title: "Models",
                    metricLabel: "Models", selection: .kind(.count)),
            .badge(id: "typesafe.status", provider: provider, title: "API Status",
                   metricLabel: "API Status")
        ]
    }

    func hasLocalCredentials() async -> Bool {
        // Same source as `refresh()`: a stored or environment-exported API key.
        await loadOffMainActor { [authStore] in authStore.loadAPIKey() } != nil
    }

    func refresh() async -> ProviderSnapshot {
        guard let auth = await loadOffMainActor({ [authStore] in authStore.loadAPIKey() }) else {
            return ProviderSnapshot.error(provider: provider, error: TypeSafeAuthError.missingKey)
        }

        let result = await load { try await usageClient.fetchModels(apiKey: auth.apiKey) }
        switch result {
        case .success(let body):
            guard let lines = TypeSafeUsageMapper.lines(from: body) else {
                return ProviderSnapshot.error(provider: provider, error: TypeSafeUsageError.invalidResponse)
            }
            return ProviderSnapshot.make(provider: provider, plan: nil, lines: lines, refreshedAt: now())
        case .authFailure:
            return ProviderSnapshot.error(provider: provider, error: TypeSafeAuthError.invalidKey)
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

extension TypeSafeProvider: APIKeyManaging {
    var apiKeyStatus: APIKeyStatus { authStore.keyStatus() }
    func currentAPIKey() -> String? { authStore.currentAPIKey() }
    func saveAPIKey(_ key: String) throws { try authStore.saveAPIKey(key) }
    func deleteAPIKey() throws { try authStore.deleteAPIKey() }
}

private enum EndpointResult {
    case success(Data)
    case authFailure
    case failed(TypeSafeUsageError)
}
