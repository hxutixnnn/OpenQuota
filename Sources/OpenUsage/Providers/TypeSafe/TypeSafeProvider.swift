import Foundation

@MainActor
final class TypeSafeProvider: ProviderRuntime {
    let provider = Provider(
        id: "typesafe",
        displayName: "TypeSafe",
        icon: .providerMark("typesafe"),
        links: [
            ProviderLink(label: "Dashboard", url: "https://console.typesafe.ai/home"),
            ProviderLink(label: "Credits", url: "https://console.typesafe.ai/billing")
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
            .values(id: "typesafe.balance", provider: provider, title: "Balance",
                    metricLabel: "Balance", selection: .kind(.dollars))
        ]
    }

    func hasLocalCredentials() async -> Bool {
        // Same source as `refresh()`: a stored or environment-exported console capture.
        await loadOffMainActor { [authStore] in authStore.hasCaptureMaterial() }
    }

    func refresh() async -> ProviderSnapshot {
        let loadResult = await loadOffMainActor { [authStore] in authStore.loadSession() }
        let session: TypeSafeSession
        switch loadResult {
        case .none:
            return ProviderSnapshot.error(provider: provider, error: TypeSafeAuthError.missingCapture)
        case .invalid:
            return ProviderSnapshot.error(provider: provider, error: TypeSafeAuthError.invalidCapture)
        case .browserPermissionRequired:
            return ProviderSnapshot.error(provider: provider, error: TypeSafeAuthError.browserPermissionRequired)
        case .session(let resolved):
            session = resolved
        }

        let result = await classify { try await usageClient.fetchBalance(session: session) }
        switch result {
        case .success(let body):
            guard let lines = TypeSafeUsageMapper.lines(from: body) else {
                return ProviderSnapshot.error(provider: provider, error: TypeSafeUsageError.invalidResponse)
            }
            return ProviderSnapshot.make(provider: provider, plan: nil, lines: lines, refreshedAt: now())
        case .authFailure:
            return ProviderSnapshot.error(provider: provider, error: TypeSafeAuthError.sessionExpired)
        case .failed(let error):
            return ProviderSnapshot.error(provider: provider, error: error)
        }
    }

    /// Classify one call: the raw body on 2xx, an auth failure on 401/403 (expired session), or a
    /// typed failure for any other non-2xx or transport error.
    private func classify(_ call: () async throws -> HTTPResponse) async -> EndpointResult {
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
    var apiKeySectionTitle: String { "Console Session" }
    var apiKeyPlaceholder: String { "Paste a console request copied as cURL" }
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
