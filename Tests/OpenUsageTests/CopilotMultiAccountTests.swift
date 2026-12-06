import XCTest
@testable import OpenUsage

/// A Keychain that keeps one secret per (service, account), like the real one, and records the
/// accounts it was asked about.
private final class AccountKeychain: KeychainAccessing, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: String]
    private var asked: [String] = []

    init(_ items: [String: String] = [:]) { self.items = items }

    var accountsAsked: [String] { lock.withLock { asked } }

    static func entry(service: String, account: String) -> String { "\(service)|\(account)" }

    static func wrapped(_ token: String) -> String { "go-keyring-base64:" + Data(token.utf8).base64EncodedString() }

    func readGenericPassword(service: String) throws -> String? {
        lock.withLock { items.first { $0.key.hasPrefix(service + "|") }?.value }
    }

    func readGenericPassword(service: String, account: String) throws -> String? {
        lock.withLock {
            asked.append(account)
            return items[Self.entry(service: service, account: account)]
        }
    }

    func writeGenericPassword(service: String, value: String) throws {}
}

private let twoUserHosts = """
github.com:
    git_protocol: ssh
    users:
        ux-nghia:
        nnnghia98:
            oauth_token: gho_inline_nnnghia98
    user: nnnghia98
    oauth_token: gho_host_level
"""

final class CopilotMultiAccountAuthTests: XCTestCase {
    private func store(_ files: [String: String] = [:], keychain: AccountKeychain = AccountKeychain()) -> CopilotAuthStore {
        CopilotAuthStore(files: FakeFiles(files), keychain: keychain)
    }

    func testGhHostsParserReadsEveryUserAndScopesTheHostLevelToken() {
        let hosts = GhHostsFile.parse(twoUserHosts)

        XCTAssertEqual(hosts.count, 1)
        XCTAssertEqual(hosts[0].name, "github.com")
        XCTAssertEqual(hosts[0].activeUser, "nnnghia98")
        XCTAssertEqual(hosts[0].activeToken, "gho_host_level")
        XCTAssertEqual(hosts[0].users.map(\.login), ["ux-nghia", "nnnghia98"])
        XCTAssertNil(hosts[0].users[0].token)
        XCTAssertEqual(hosts[0].users[1].token, "gho_inline_nnnghia98")
    }

    func testInlineTokenAndKeychainAccountsAreBothDiscoveredActiveUserFirst() {
        let keychain = AccountKeychain([
            AccountKeychain.entry(service: "gh:github.com", account: "ux-nghia"): AccountKeychain.wrapped("gho_keychain_ux")
        ])
        let accounts = store([CopilotAuthStore.ghHostsPath: twoUserHosts], keychain: keychain).discoverAccounts()

        XCTAssertEqual(accounts.map { $0.login ?? "" }, ["nnnghia98", "ux-nghia"])
        XCTAssertEqual(accounts.map(\.value), ["gho_inline_nnnghia98", "gho_keychain_ux"])
        XCTAssertEqual(keychain.accountsAsked, ["ux-nghia"])
    }

    func testActiveUsersHostLevelTokenIsNeverUsedForAnotherUser() {
        // Neither user has an inline token and the Keychain has no item for `ux-nghia`: the host-level
        // token belongs to the active user, so `ux-nghia` must come back empty, not borrow it.
        let hosts = """
        github.com:
            users:
                ux-nghia:
                nnnghia98:
            user: nnnghia98
            oauth_token: gho_host_level
        """
        let store = store([CopilotAuthStore.ghHostsPath: hosts])

        XCTAssertEqual(store.loadToken(for: .init(host: "github.com", login: "nnnghia98"))?.value, "gho_host_level")
        XCTAssertNil(store.loadToken(for: .init(host: "github.com", login: "ux-nghia")))
        XCTAssertEqual(store.discoverAccounts().map { $0.login ?? "" }, ["nnnghia98"])
    }

    func testLoadTokenForAccountReadsOnlyThatAccount() {
        let keychain = AccountKeychain([
            AccountKeychain.entry(service: "gh:github.com", account: "ux-nghia"): AccountKeychain.wrapped("gho_keychain_ux")
        ])
        let store = store([CopilotAuthStore.ghHostsPath: twoUserHosts], keychain: keychain)

        XCTAssertEqual(store.loadToken(for: .init(host: "github.com", login: "nnnghia98"))?.value, "gho_inline_nnnghia98")
        XCTAssertTrue(keychain.accountsAsked.isEmpty)
        XCTAssertEqual(store.loadToken(for: .init(host: "github.com", login: "ux-nghia"))?.value, "gho_keychain_ux")
    }

    func testEditorConfigAndGhAccountsAreDeduplicatedAndEditorAccountComesFirst() {
        let editor = #"{ "github.com:Iv1.abc": { "user": "ux-nghia", "oauth_token": "gho_editor_ux" } }"#
        let hosts = """
        github.com:
            users:
                ux-nghia:
                    oauth_token: gho_editor_ux
                nnnghia98:
                    oauth_token: gho_inline_nnnghia98
            user: nnnghia98
        """
        let accounts = store([
            CopilotAuthStore.editorAppsPath: editor,
            CopilotAuthStore.ghHostsPath: hosts
        ]).discoverAccounts()

        XCTAssertEqual(accounts.map { $0.login ?? "" }, ["ux-nghia", "nnnghia98"])
    }

    func testNamelessEditorTokenMergesIntoTheMatchingGhAccount() {
        let editor = #"{ "github.com": { "oauth_token": "gho_same" } }"#
        let hosts = """
        github.com:
            users:
                octocat:
                    oauth_token: gho_same
            user: octocat
        """
        let accounts = store([
            CopilotAuthStore.editorHostsPath: editor,
            CopilotAuthStore.ghHostsPath: hosts
        ]).discoverAccounts()

        XCTAssertEqual(accounts.count, 1)
        XCTAssertEqual(accounts.first?.login, "octocat")
    }

    func testSingleTokenWithoutUsernameStaysUsable() {
        let editor = #"{ "github.com": { "oauth_token": "gho_lonely" } }"#
        let store = store([CopilotAuthStore.editorAppsPath: editor])

        XCTAssertEqual(store.loadToken()?.value, "gho_lonely")
        XCTAssertEqual(store.discoverAccounts().count, 1)
        XCTAssertNil(store.discoverAccounts().first?.identity)
    }

    func testEnterpriseCloudHostIsDiscoveredAndRoutedToItsOwnAPI() {
        let hosts = """
        github.com:
            user: octocat
            oauth_token: gho_dotcom
        acme.ghe.com:
            users:
                alice:
                    oauth_token: gho_acme
            user: alice
        ghes.corp.example:
            user: bob
            oauth_token: gho_ghes
        """
        let accounts = store([CopilotAuthStore.ghHostsPath: hosts]).discoverAccounts()

        XCTAssertEqual(accounts.map { "\($0.host)/\($0.login ?? "")" }, ["github.com/octocat", "acme.ghe.com/alice"])
        XCTAssertEqual(CopilotUsageClient.usageURL(host: "acme.ghe.com"), "https://api.acme.ghe.com/copilot_internal/user")
        XCTAssertEqual(CopilotUsageClient.usageURL(host: "github.com"), CopilotUsageClient.usageURL)
        XCTAssertEqual(CopilotOrgBillingClient.usageSummaryURL(org: "acme", apiBase: CopilotHost.apiBase(for: "acme.ghe.com"))?.absoluteString,
                       "https://api.acme.ghe.com/orgs/acme/settings/billing/usage/summary")
    }

    func testEditorEnterpriseEntryKeepsItsHost() {
        let editor = #"{ "acme.ghe.com:Iv1.x": { "user": "alice", "oauth_token": "gho_acme" } }"#
        let accounts = store([CopilotAuthStore.editorAppsPath: editor]).discoverAccounts()

        XCTAssertEqual(accounts.first?.host, "acme.ghe.com")
        XCTAssertEqual(accounts.first?.identity?.key, "acme.ghe.com/alice")
    }

    func testTokenDescriptionNeverContainsTheSecret() {
        let token = CopilotToken(value: "gho_secret_value", host: "github.com", login: "octocat")

        XCTAssertFalse("\(token)".contains("gho_secret_value"))
        XCTAssertFalse(String(reflecting: token).contains("gho_secret_value"))
    }
}

@MainActor
final class CopilotMultiAccountAssemblyTests: XCTestCase {
    private let alice = CopilotAccountIdentity(host: "github.com", login: "alice")
    private let bob = CopilotAccountIdentity(host: "github.com", login: "bob")

    private func scratchDefaults() -> UserDefaults {
        let suiteName = "OpenUsageTests.CopilotMultiAccount.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }
        return defaults
    }

    private func assemble(_ accounts: [CopilotAccountIdentity], store: ProviderAccountsStore) -> ProviderAccountAssembly {
        var assembly = ProviderAccountAssembly(identityKeysByCard: [:])
        assembly.applyCopilot(accounts, accountsStore: store)
        return assembly
    }

    func testLoneAccountStaysOnThePlainCardButOwnsTheBareRecord() {
        let store = ProviderAccountsStore(defaults: scratchDefaults())
        let assembly = assemble([alice], store: store)

        XCTAssertTrue(assembly.copilotCards.isEmpty)
        XCTAssertTrue(assembly.identityKeysByCard.isEmpty)
        XCTAssertEqual(store.records.map(\.id), ["copilot"])
    }

    func testTwoAccountsGetSeparateCardsAndFirstKeepsTheBareId() {
        let store = ProviderAccountsStore(defaults: scratchDefaults())
        let assembly = assemble([alice, bob], store: store)

        XCTAssertEqual(assembly.copilotCards.count, 2)
        XCTAssertEqual(assembly.copilotCards[0].id, "copilot")
        XCTAssertEqual(assembly.copilotCards[1].id, ProviderAccountID.make(family: "copilot", identityKey: bob.key))
        XCTAssertEqual(assembly.copilotCards.map(\.displayName), ["Copilot: alice", "Copilot: bob"])
        XCTAssertEqual(assembly.identityKeysByCard["copilot"], "github.com/alice")
        XCTAssertEqual(ProviderAccountID.family(of: assembly.copilotCards[1].id), "copilot")
    }

    func testCardIdsStayPutWhenDiscoveryOrderChanges() {
        let defaults = scratchDefaults()
        let first = assemble([alice, bob], store: ProviderAccountsStore(defaults: defaults))
        let second = assemble([bob, alice], store: ProviderAccountsStore(defaults: defaults))

        XCTAssertEqual(second.copilotCards.map(\.id), first.copilotCards.map(\.id))
        XCTAssertEqual(second.copilotCards.map(\.identity), [alice, bob])
    }

    func testEnterpriseAccountLabelNamesItsHost() {
        let enterprise = CopilotAccountIdentity(host: "acme.ghe.com", login: "carol")
        let assembly = assemble([alice, enterprise], store: ProviderAccountsStore(defaults: scratchDefaults()))

        XCTAssertEqual(assembly.copilotCards.last?.displayName, "Copilot: carol (acme.ghe.com)")
    }

    func testCatalogBuildsOneProviderPerCardAndKeepsTheDefaultOrderOtherwise() {
        let assembly = assemble([alice, bob], store: ProviderAccountsStore(defaults: scratchDefaults()))
        let providers = ProviderCatalog.make(defaults: scratchDefaults(), copilotCards: assembly.copilotCards)
        let ids = providers.map(\.provider.id)

        XCTAssertEqual(ids.filter { ProviderAccountID.family(of: $0) == "copilot" }.count, 2)
        XCTAssertTrue(ids.contains("copilot"))
        XCTAssertEqual(providers.first { $0.provider.id == "copilot" }?.provider.displayName, "Copilot: alice")
        let plain = ProviderCatalog.make(defaults: scratchDefaults())
        XCTAssertEqual(plain.first { $0.provider.id == "copilot" }?.provider.displayName, "Copilot")
    }

    func testAccountCardsGetTheirOwnMetricIDsAndInheritDefaults() {
        let card = CopilotProvider(provider: CopilotProvider.makeProvider(id: "copilot@ab12cd34", displayName: "Copilot: bob"))
        XCTAssertTrue(card.widgetDescriptors.allSatisfy { $0.id.hasPrefix("copilot@ab12cd34.") })

        let expanded = DefaultLayout.expandingAccounts(["copilot.premium"], providerIDs: ["copilot", "copilot@ab12cd34"])
        XCTAssertEqual(expanded, ["copilot.premium", "copilot@ab12cd34.premium"])
    }
}

private func orgManagedBody() -> Data {
    let bucket: [String: Any] = ["entitlement": 0, "remaining": 0, "unlimited": true, "overage_permitted": false, "overage_count": 0]
    let body: [String: Any] = [
        "copilot_plan": "business", "token_based_billing": true,
        "quota_snapshots": ["chat": bucket, "completions": bucket, "premium_interactions": bucket]
    ]
    return try! JSONSerialization.data(withJSONObject: body)
}

private func orgSummary() -> Data {
    try! JSONSerialization.data(withJSONObject: [
        "usageItems": [["product": "Copilot", "sku": "copilot_ai_unit", "unitType": "ai-units", "grossQuantity": 10.0, "netAmount": 0.0]]
    ])
}


@MainActor
final class CopilotMultiAccountProviderTests: XCTestCase {
    private func http() -> RoutingHTTPClient {
        RoutingHTTPClient { request in
            let url = request.url.absoluteString
            let token = request.headers["Authorization"] ?? ""
            func ok(_ body: Data) -> HTTPResponse { HTTPResponse(statusCode: 200, headers: [:], body: body) }
            if url.contains("/copilot_internal/user") { return ok(orgManagedBody()) }
            if url.contains("/user/orgs") {
                let org = token.hasSuffix("gho_alice") ? "alice-org" : "bob-org"
                return ok(try! JSONSerialization.data(withJSONObject: [["login": org]]))
            }
            if url.contains("/settings/billing/usage/summary") { return ok(orgSummary()) }
            return HTTPResponse(statusCode: 404, headers: [:], body: Data())
        }
    }

    private func card(_ id: String, name: String, login: String, host: String = "github.com",
                      http: RoutingHTTPClient, defaults: UserDefaults) -> CopilotProvider {
        let hosts = """
        \(host):
            users:
                alice:
                    oauth_token: gho_alice
                bob:
                    oauth_token: gho_bob
                carol:
                    oauth_token: gho_carol
            user: alice
        """
        return CopilotProvider(
            provider: CopilotProvider.makeProvider(id: id, displayName: name),
            account: CopilotAccountIdentity(host: host, login: login),
            authStore: CopilotAuthStore(files: FakeFiles([CopilotAuthStore.ghHostsPath: hosts]), keychain: AccountKeychain()),
            usageClient: CopilotUsageClient(http: http),
            orgBillingClient: CopilotOrgBillingClient(http: http),
            defaults: defaults
        )
    }

    private func freshDefaults() -> UserDefaults {
        let suiteName = "CopilotMultiAccountProviderTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }
        return defaults
    }

    func testEachCardUsesItsOwnAccountsTokenAndCachesItsOwnBillingOrg() async {
        let http = http()
        let defaults = freshDefaults()
        let alice = card("copilot", name: "Copilot: alice", login: "alice", http: http, defaults: defaults)
        let bob = card("copilot@ab12cd34", name: "Copilot: bob", login: "bob", http: http, defaults: defaults)

        let aliceSnapshot = await alice.refresh()
        let bobSnapshot = await bob.refresh()

        XCTAssertNil(aliceSnapshot.errorCategory)
        XCTAssertNil(bobSnapshot.errorCategory)
        XCTAssertEqual(defaults.string(forKey: CopilotProvider.billingOrgDefaultsKey), "alice-org")
        XCTAssertEqual(defaults.string(forKey: "\(CopilotProvider.billingOrgDefaultsKey).copilot@ab12cd34"), "bob-org")
        let usageTokens = http.requests.filter { $0.url.path == "/copilot_internal/user" }.compactMap { $0.headers["Authorization"] }
        XCTAssertEqual(usageTokens, ["token gho_alice", "token gho_bob"])
    }

    func testCardWhoseTokenIsGoneReportsNotLoggedIn() async {
        let provider = card("copilot@ab12cd34", name: "Copilot: dave", login: "dave", http: http(), defaults: freshDefaults())

        let snapshot = await provider.refresh()
        let hasCredentials = await provider.hasLocalCredentials()

        XCTAssertEqual(snapshot.errorCategory, .notLoggedIn)
        XCTAssertFalse(hasCredentials)
    }

    func testHasLocalCredentialsIsScopedToTheCardsAccount() async {
        let provider = card("copilot@ab12cd34", name: "Copilot: bob", login: "bob", http: http(), defaults: freshDefaults())

        let hasCredentials = await provider.hasLocalCredentials()

        XCTAssertTrue(hasCredentials)
    }

    func testEnterpriseCardCallsItsOwnAPIHost() async {
        let http = http()
        let provider = card("copilot@ab12cd34", name: "Copilot: carol (acme.ghe.com)", login: "carol",
                            host: "acme.ghe.com", http: http, defaults: freshDefaults())

        _ = await provider.refresh()

        XCTAssertEqual(http.requests.first?.url.host, "api.acme.ghe.com")
        XCTAssertTrue(http.requests.allSatisfy { $0.url.host == "api.acme.ghe.com" })
    }
}
