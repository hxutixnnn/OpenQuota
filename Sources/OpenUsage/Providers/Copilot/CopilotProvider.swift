import Foundation

@MainActor
final class CopilotProvider: ProviderRuntime {
    /// `UserDefaults` key caching the slug of the org whose billing carried Copilot credit usage, so
    /// steady-state refreshes make one billing call instead of re-probing every org.
    static let billingOrgDefaultsKey = "copilot.billingOrg"

    /// The cached-org key for this card: the bare `copilot` card keeps the original key so its cached
    /// org survives the upgrade, and every other account card gets its own.
    var billingOrgKey: String {
        provider.id == "copilot" ? Self.billingOrgDefaultsKey : "\(Self.billingOrgDefaultsKey).\(provider.id)"
    }

    static func makeProvider(id: String = "copilot", displayName: String = "Copilot") -> Provider {
        Provider(
            id: id,
            displayName: displayName,
            icon: .providerMark("copilot"),
            links: [
                .init(label: "Status", url: "https://www.githubstatus.com/"),
                .init(label: "Dashboard", url: "https://github.com/settings/billing")
            ]
        )
    }

    let provider: Provider
    /// The GitHub account this card is bound to; `nil` for the plain card, which uses the first token found.
    let account: CopilotAccountIdentity?
    let authStore: CopilotAuthStore
    let usageClient: CopilotUsageClient
    let orgBillingClient: CopilotOrgBillingClient
    let defaults: UserDefaults
    let now: @Sendable () -> Date

    init(
        provider: Provider = CopilotProvider.makeProvider(),
        account: CopilotAccountIdentity? = nil,
        authStore: CopilotAuthStore = CopilotAuthStore(),
        usageClient: CopilotUsageClient = CopilotUsageClient(),
        orgBillingClient: CopilotOrgBillingClient = CopilotOrgBillingClient(),
        defaults: UserDefaults = .standard,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.provider = provider
        self.account = account
        self.authStore = authStore
        self.usageClient = usageClient
        self.orgBillingClient = orgBillingClient
        self.defaults = defaults
        self.now = now
    }

    var widgetDescriptors: [WidgetDescriptor] {
        [
            .percent(id: "\(provider.id).premium", provider: provider, title: "Credits")
                .exportingLimit("premiumCredits", unit: "credits", source: .progressOrValue(kind: .count)),
            .values(id: "\(provider.id).extra", provider: provider, title: "Extra Usage", selection: .kind(.count))
                .exportingLimit("extraUsage", unit: "count", source: .value(kind: .count))
                .alertingOnSpend(),
            .values(id: "\(provider.id).orgCredits", provider: provider, title: "Org Credits", selection: .kind(.count))
                .exportingLimit("orgCredits", unit: "credits", source: .value(kind: .count, label: "credits")),
            .values(id: "\(provider.id).orgSpend", provider: provider, title: "Org Spend", selection: .kind(.dollars), valueWord: "spent")
                .exportingLimit("orgSpend", unit: "usd", source: .value(kind: .dollars))
                .alertingOnSpend(),
            .percent(id: "\(provider.id).chat", provider: provider, title: "Chat")
                .exportingLimit("chat", unit: "percent"),
            .percent(id: "\(provider.id).completions", provider: provider, title: "Completions")
                .exportingLimit("completions", unit: "percent")
        ]
    }

    func hasLocalCredentials() async -> Bool {
        // Same source as `refresh()`: editor config, gh config, or the gh keychain entry.
        await loadCredential() != nil
    }

    func refresh() async -> ProviderSnapshot {
        let token = await loadCredential()
        guard let token else {
            return ProviderSnapshot.error(provider: provider, error: CopilotAuthError.notLoggedIn)
        }

        do {
            let response = try await usageClient.fetchUsage(token: token.value, host: token.host)

            if response.statusCode == 401 || response.statusCode == 403 {
                return ProviderSnapshot.error(provider: provider, error: CopilotAuthError.tokenInvalid)
            }
            guard (200..<300).contains(response.statusCode) else {
                return ProviderSnapshot.error(provider: provider, error: CopilotUsageError.requestFailed(response.statusCode))
            }

            let mapped = try CopilotUsageMapper.map(response)

            // An org-managed (token-based-billing) seat has no per-seat percent meter, so the real
            // usage lives in the org's billing. Look it up there — best-effort: an org admin sees
            // Org Credits / Org Spend, everyone else keeps the plan-only card as before. Gated on
            // the mapper's explicit flag, never on `lines` being empty (issue #839). Appended rather
            // than replacing: `mapped.lines` can already carry the user's own personal Credits count
            // (issue #1094), which must survive alongside whatever the org lookup adds.
            var lines = mapped.lines
            if mapped.isOrgManagedSeat {
                lines += await orgBillingLines(token: token.value, apiBase: CopilotHost.apiBase(for: token.host))
            }

            return ProviderSnapshot.make(provider: provider, plan: mapped.plan, lines: lines, refreshedAt: now())
        } catch let error as CopilotUsageError {
            return ProviderSnapshot.error(provider: provider, error: error)
        } catch {
            return ProviderSnapshot.error(provider: provider, error: CopilotUsageError.connectionFailed)
        }
    }

    private func loadCredential() async -> CopilotToken? {
        await loadOffMainActor { [authStore, account] in
            account.map { authStore.loadToken(for: $0) } ?? authStore.loadToken()
        }
    }

    // MARK: - Org billing lookup

    /// Org-level Copilot billing lines for an org-managed seat. Tries the cached org first, then probes
    /// every org the user belongs to, remembering the first whose billing summary carries Copilot credit
    /// usage. Returns `[]` when nothing is readable — a 403 is the *expected* outcome for a plain org
    /// member (only owners and billing managers can read org billing), so it degrades to today's
    /// plan-only card instead of erroring the provider.
    private func orgBillingLines(token: String, apiBase: String) async -> [MetricLine] {
        if let cached = defaults.string(forKey: billingOrgKey) {
            do {
                if let lines = try await usageLines(org: cached, token: token, apiBase: apiBase) {
                    return lines
                }
                // The cached org answered but no longer shows Copilot usage (left the org, lost the
                // billing role, org stopped using Copilot) — forget it and re-probe from scratch.
                defaults.removeObject(forKey: billingOrgKey)
            } catch {
                // Transient failure: log it and keep the cached org for the next refresh.
                AppLog.warn(LogTag.plugin("copilot"), "org billing lookup failed for the remembered org: \(error.localizedDescription)")
                return []
            }
        }

        let orgs: [String]
        do {
            let response = try await orgBillingClient.fetchUserOrgs(token: token, apiBase: apiBase)
            guard response.statusCode == 200 else {
                // 403 here means the token lacks `read:org` (editor-plugin tokens can) — expected, not
                // an error. Anything else is still worth a diagnostic, never a failed card.
                AppLog.info(LogTag.plugin("copilot"), "org list HTTP \(response.statusCode); skipping org billing lookup")
                return []
            }
            orgs = CopilotOrgBillingMapper.orgLogins(response)
        } catch {
            AppLog.warn(LogTag.plugin("copilot"), "org list fetch failed: \(error.localizedDescription)")
            return []
        }

        for org in orgs {
            do {
                if let lines = try await usageLines(org: org, token: token, apiBase: apiBase) {
                    defaults.set(org, forKey: billingOrgKey)
                    return lines
                }
            } catch {
                // One org's billing having an outage must not hide another org's usage — keep probing.
                AppLog.warn(LogTag.plugin("copilot"), "org billing summary failed for one org; trying the next: \(error.localizedDescription)")
            }
        }
        return []
    }

    /// One org's billing summary → metric lines, or `nil` when this org definitively has nothing to show
    /// (no access — the expected 403 for plain members — or no Copilot credit usage in the summary).
    /// Throws for transient failures (transport errors, 429, 5xx) so callers keep the cached org instead
    /// of treating a brief outage as a stale org.
    private func usageLines(org: String, token: String, apiBase: String) async throws -> [MetricLine]? {
        let response = try await orgBillingClient.fetchUsageSummary(org: org, token: token, apiBase: apiBase)
        guard response.statusCode == 200 else {
            AppLog.debug(LogTag.plugin("copilot"), "org billing summary for one org: HTTP \(response.statusCode)")
            if response.statusCode == 429 || response.statusCode >= 500 {
                throw CopilotUsageError.requestFailed(response.statusCode)
            }
            return nil
        }
        return CopilotOrgBillingMapper.usageLines(response)
    }
}
