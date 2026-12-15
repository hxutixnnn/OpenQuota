import Foundation

@MainActor
final class NebiusProvider: ProviderRuntime {
    let provider = Provider(
        id: "nebius",
        displayName: "Nebius Token Factory",
        icon: .providerMark("nebius"),
        links: [
            ProviderLink(label: "Usage", url: "https://tokenfactory.nebius.com/organization/usage"),
            ProviderLink(label: "Credits", url: "https://tokenfactory.nebius.com/organization/payments")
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
            .values(id: "nebius.balance", provider: provider, title: "Balance",
                    metricLabel: "Balance", selection: .kind(.dollars))
        ]
    }

    func hasLocalCredentials() async -> Bool {
        // Same source as `refresh()`: a stored or environment-exported console capture.
        await loadOffMainActor { [authStore] in authStore.hasCaptureMaterial() }
    }

    func refresh() async -> ProviderSnapshot {
        let loadResult = await loadOffMainActor { [authStore] in authStore.loadSession() }
        switch loadResult {
        case .none:
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.missingCapture)
        case .invalid:
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.invalidCapture)
        case .browserPermissionRequired:
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.browserPermissionRequired)
        case .session(let resolved):
            return await readBalance(session: resolved)
        case .browserCookies(let browser):
            let snapshot = await readBrowserBalance(browser)
            // A browser's stored cookie can outlive the server-side session: the jar still holds an
            // unexpired __Host-app_session that the gateway has already retired. When the browser
            // is rejected, retry with a saved fresh paste instead of telling the user to sign in.
            guard snapshot.errorCategory == .authInvalid else { return snapshot }
            guard let pasted = await loadOffMainActor({ [authStore] in authStore.loadPastedSession() }) else {
                return snapshot
            }
            return await readBalance(session: pasted)
        }
    }

    /// Resolve the browser cookie jar into a full session, then read its balance. The tenant comes
    /// from the signed session payload; the CSRF token comes from the double-submit cookie or, when
    /// the page is unreachable but the jar is fresh, the console bootstrap page.
    private func readBrowserBalance(_ browser: NebiusBrowserCookies) async -> ProviderSnapshot {
        // The tenant is never in any server-rendered page — the scan of the signed session payload
        // either found it or the browser path cannot complete the chain at all.
        guard let tenant = browser.tenantId else {
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.invalidCapture)
        }
        var csrf = browser.csrfToken
        let bootstrapResult = await classify { try await usageClient.fetchBootstrap(cookieHeader: browser.cookieHeader) }
        switch bootstrapResult {
        case .success(let body):
            if let html = String(data: body, encoding: .utf8),
               let parsed = NebiusUsageMapper.csrfToken(fromHTML: html) {
                csrf = parsed
            }
        case .authFailure:
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.sessionExpired)
        case .failed(let error):
            if csrf == nil {
                return ProviderSnapshot.error(provider: provider, error: error)
            }
        }
        guard let csrf else {
            // A signed-out browser answers with the login page — no token anywhere.
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.sessionExpired)
        }
        return await readBalance(session: NebiusSession(cookieHeader: browser.cookieHeader, csrfToken: csrf, tenantId: tenant))
    }

    /// Chain: tenant → billing entities (contract) → contract balance. The entities response parses
    /// at the boundary; a malformed one fails loudly instead of silently skipping the card.
    private func readBalance(session: NebiusSession) async -> ProviderSnapshot {
        let entitiesResult = await classify { try await usageClient.fetchBillingEntities(session: session) }
        let entitiesBody: Data
        switch entitiesResult {
        case .success(let body):
            entitiesBody = body
        case .authFailure:
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.sessionExpired)
        case .failed(let error):
            return ProviderSnapshot.error(provider: provider, error: error)
        }

        guard let contractId = NebiusUsageMapper.contractID(fromEntitiesBody: entitiesBody) else {
            return ProviderSnapshot.error(provider: provider, error: NebiusUsageError.invalidResponse)
        }

        let balanceResult = await classify { try await usageClient.fetchBalance(session: session, contractId: contractId) }
        switch balanceResult {
        case .success(let body):
            guard let lines = NebiusUsageMapper.lines(fromBalanceBody: body) else {
                return ProviderSnapshot.error(provider: provider, error: NebiusUsageError.invalidResponse)
            }
            return ProviderSnapshot.make(provider: provider, plan: nil, lines: lines, refreshedAt: now())
        case .authFailure:
            return ProviderSnapshot.error(provider: provider, error: NebiusAuthError.sessionExpired)
        case .failed(let error):
            return ProviderSnapshot.error(provider: provider, error: error)
        }
    }

    /// Classify one call: the raw body on 2xx (the gateway answers 201), an auth failure on
    /// 401/403 (expired session or CSRF), or a typed failure for any other non-2xx or transport error.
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

extension NebiusProvider: APIKeyManaging {
    var apiKeySectionTitle: String { "Console Session" }
    var apiKeyPlaceholder: String { "Paste a billing request copied as cURL" }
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
