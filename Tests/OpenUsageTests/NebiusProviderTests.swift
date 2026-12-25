import CommonCrypto
import CryptoKit
import XCTest
@testable import OpenUsage

private let nebiusCapture = "curl 'https://tokenfactory.nebius.com/api-mfe/billing/gateway/root/customers/getBalance' -H 'cookie: sess=abc' -H 'x-csrf-token: csrf123' -H 'x-tenant-id: aitenant-test'"

final class NebiusAuthStoreTests: XCTestCase {
    func testLoadsConfigBeforeEnvironment() {
        let primary = NebiusAuthStore.configPaths[0]
        let store = NebiusAuthStore(
            cookieStore: ChromiumCookieStore(profileOverride: []),
            files: FakeFiles([primary: #"{"apiKey":"nb-file"}"#]),
            environment: FakeEnvironment(["NEBIUS_CONSOLE_SESSION": "nb-env"])
        )
        XCTAssertEqual(store.currentAPIKey(), "nb-file")
    }

    func testFallsBackToEnvironment() {
        let store = NebiusAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: FakeFiles(), environment: FakeEnvironment(["NEBIUS_CONSOLE_SESSION": "nb-env"]))
        XCTAssertEqual(store.currentAPIKey(), "nb-env")
    }

    func testLoadSessionParsesCompleteCapture() {
        let store = NebiusAuthStore(
            cookieStore: ChromiumCookieStore(profileOverride: []),
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"\#(nebiusCapture.replacingOccurrences(of: "\"", with: "\\\""))"}"#]),
            environment: FakeEnvironment()
        )
        guard case .session(let session) = store.loadSession() else {
            return XCTFail("expected session, got \(store.loadSession())")
        }
        XCTAssertEqual(session.cookieHeader, "sess=abc")
        XCTAssertEqual(session.csrfToken, "csrf123")
        XCTAssertEqual(session.tenantId, "aitenant-test")
    }

    func testLoadSessionNoneWhenNoBlob() {
        let store = NebiusAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertEqual(store.loadSession(), .none)
        XCTAssertFalse(store.hasCaptureMaterial())
    }

    func testLoadSessionInvalidWhenBlobUnparsable() {
        let store = NebiusAuthStore(
            cookieStore: ChromiumCookieStore(profileOverride: []),
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"nb-inference-key"}"#]),
            environment: FakeEnvironment()
        )
        XCTAssertEqual(store.loadSession(), .invalid)
        XCTAssertTrue(store.hasCaptureMaterial())
    }

    func testLoadSessionInvalidWhenBareCookiesLackCSRFAndTenant() {
        // Bare cookies parse as a capture but Nebius needs the CSRF token and tenant id too.
        let store = NebiusAuthStore(
            cookieStore: ChromiumCookieStore(profileOverride: []),
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"sess=abc; other=1"}"#]),
            environment: FakeEnvironment()
        )
        XCTAssertEqual(store.loadSession(), .invalid)
    }

    func testSaveWritesTrimmedJSONConfigFile() throws {
        let files = FakeFiles()
        let store = NebiusAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: files, environment: FakeEnvironment())
        try store.saveAPIKey("  nb-new  ")
        XCTAssertEqual(files.files[NebiusAuthStore.configPaths[0]], #"{"apiKey":"nb-new"}"#)
    }

    func testDeleteClearsAllPaths() throws {
        let files = FakeFiles([
            NebiusAuthStore.configPaths[0]: #"{"apiKey":"nb-primary"}"#,
            NebiusAuthStore.configPaths[1]: "nb-alt"
        ])
        let store = NebiusAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: files, environment: FakeEnvironment())
        try store.deleteAPIKey()
        for path in NebiusAuthStore.configPaths { XCTAssertNil(files.files[path], path) }
    }
}

final class NebiusUsageMapperTests: XCTestCase {
    func testExtractsContractIDFromEntitiesBody() {
        let body = Data(#"{"successfullyCreated":true,"billingEntities":{"customerId":"customer-x","contractId":"contract-y","billingGroupId":"bg","tetherId":""},"freeTierEnabled":false}"#.utf8)
        XCTAssertEqual(NebiusUsageMapper.contractID(fromEntitiesBody: body), "contract-y")
    }

    func testContractIDNilWhenMissingOrMalformed() {
        XCTAssertNil(NebiusUsageMapper.contractID(fromEntitiesBody: Data(#"{"currency":1}"#.utf8)))
        XCTAssertNil(NebiusUsageMapper.contractID(fromEntitiesBody: Data(#"{"billingEntities":{"contractId":"  "}}"#.utf8)))
        XCTAssertNil(NebiusUsageMapper.contractID(fromEntitiesBody: Data("not json".utf8)))
    }

    func testMapsBalanceStringToDollars() throws {
        let lines = try XCTUnwrap(NebiusUsageMapper.lines(fromBalanceBody: Data(#"{"balance":"24.99","ledgerId":"ledger-x","contractId":"contract-y"}"#.utf8)))
        guard case .values(let label, let values, _, _, _, _) = lines.first else {
            return XCTFail("expected values line")
        }
        XCTAssertEqual(label, "Balance")
        let dollars = try XCTUnwrap(values.first { $0.kind == .dollars })
        XCTAssertEqual(dollars.number, 24.99, accuracy: 0.0001)
    }

    func testNegativeBalancePassesThrough() throws {
        let lines = try XCTUnwrap(NebiusUsageMapper.lines(fromBalanceBody: Data(#"{"balance":"-3.50"}"#.utf8)))
        guard case .values(_, let values, _, _, _, _) = lines.first else { return XCTFail() }
        XCTAssertEqual(values.first?.number ?? 0, -3.50, accuracy: 0.0001)
    }

    func testZeroBalanceIsARealZero() throws {
        let lines = try XCTUnwrap(NebiusUsageMapper.lines(fromBalanceBody: Data(#"{"balance":"0"}"#.utf8)))
        guard case .values(_, let values, _, _, _, _) = lines.first else { return XCTFail() }
        XCTAssertEqual(values.first?.number ?? -1, 0)
    }

    func testMalformedBalanceReturnsNil() {
        XCTAssertNil(NebiusUsageMapper.lines(fromBalanceBody: Data(#"{"ledgerId":"x"}"#.utf8)))
        XCTAssertNil(NebiusUsageMapper.lines(fromBalanceBody: Data("not json".utf8)))
    }
}

@MainActor
final class NebiusProviderTests: XCTestCase {
    private func makeProvider(
        client: NebiusUsageClient,
        blob: String? = nebiusCapture
    ) -> NebiusProvider {
        var files: [String: String] = [:]
        if let blob {
            files[NebiusAuthStore.configPaths[0]] = #"{"apiKey":"\#(blob.replacingOccurrences(of: "\"", with: "\\\""))"}"#
        }
        return NebiusProvider(
            authStore: NebiusAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: FakeFiles(files), environment: FakeEnvironment()),
            usageClient: client,
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
    }

    private func makeProvider(
        handler: @escaping @Sendable (HTTPRequest) throws -> HTTPResponse,
        blob: String? = nebiusCapture
    ) -> NebiusProvider {
        makeProvider(client: NebiusUsageClient(http: RoutingHTTPClient(handler: handler)), blob: blob)
    }

    private func successHandler() -> @Sendable (HTTPRequest) throws -> HTTPResponse {
        { request in
            if request.url.absoluteString == NebiusUsageClient.entitiesURL {
                return HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"successfullyCreated":true,"billingEntities":{"customerId":"customer-x","contractId":"contract-y"}}"#.utf8))
            }
            return HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"balance":"24.99","ledgerId":"l","contractId":"contract-y"}"#.utf8))
        }
    }

    /// An auth store whose browser jar has one Nebius session cookie, plus an optional paste.
    private func browserAuthStore(pasteBlob: String?, browserSession: String = "stale") throws -> NebiusAuthStore {
        let key = try ChromiumCookieStore.deriveKey(password: "pw")
        let encrypted = try XCTUnwrap(encryptForTest(Data(browserSession.utf8), key: key))
        let rows = "[[\"tokenfactory.nebius.com\",\"__Host-app_session\",\"encrypted:\(encrypted)\"]]"
        let profile = ChromiumBrowserProfile(
            browserName: "Yab", keychainService: "Yab Safe Storage",
            keychainAccount: "Yab", cookiesPath: "/fake/Cookies"
        )
        let sqlite = FakeChromiumSQLite { _, sql in sql.contains("json_group_array") ? rows : "100" }
        let cookieStore = ChromiumCookieStore(
            sqlite: sqlite,
            keyReader: FakeChromiumKeyReader(password: "pw"),
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            profileOverride: [profile],
            keyCache: ChromiumSafeStorageKeyCache()
        )
        var files: [String: String] = [:]
        if let pasteBlob {
            files[NebiusAuthStore.configPaths[0]] = #"{"apiKey":"\#(escape(pasteBlob))"}"#
        }
        return NebiusAuthStore(cookieStore: cookieStore, files: FakeFiles(files), environment: FakeEnvironment())
    }

    private func escape(_ blob: String) -> String {
        blob.replacingOccurrences(of: "\"", with: "\\\"")
    }

    func testRefreshChainsEntitiesThenBalance() async throws {
        let routing = RoutingHTTPClient(handler: successHandler())
        let provider = makeProvider(client: NebiusUsageClient(http: routing))

        let snapshot = await provider.refresh()

        XCTAssertNil(snapshot.errorCategory)
        XCTAssertEqual(routing.requests.map(\.url.absoluteString), [NebiusUsageClient.entitiesURL, NebiusUsageClient.balanceURL])
        guard case .values(let label, let values, _, _, _, _) = snapshot.lines.first else {
            return XCTFail("expected values line")
        }
        XCTAssertEqual(label, "Balance")
        XCTAssertEqual(values.first?.number ?? 0, 24.99, accuracy: 0.0001)
    }

    func testRefreshSendsSessionHeaders() async throws {
        let routing = RoutingHTTPClient { request in
            if request.url.absoluteString == NebiusUsageClient.entitiesURL {
                return HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"billingEntities":{"contractId":"contract-y"}}"#.utf8))
            }
            return HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"balance":"1.00"}"#.utf8))
        }
        let provider = makeProvider(client: NebiusUsageClient(http: routing))

        _ = await provider.refresh()

        let entities = try XCTUnwrap(routing.requests.first { $0.url.absoluteString == NebiusUsageClient.entitiesURL })
        XCTAssertEqual(entities.method, "POST")
        XCTAssertEqual(String(data: entities.body ?? Data(), encoding: .utf8), #"{"tenantId":"aitenant-test"}"#)
        XCTAssertEqual(entities.headers["Cookie"], "sess=abc")
        XCTAssertEqual(entities.headers["X-CSRF-Token"], "csrf123")
        XCTAssertEqual(entities.headers["X-Tenant-Id"], "aitenant-test")
        XCTAssertEqual(entities.headers["Origin"], "https://tokenfactory.nebius.com")
        XCTAssertEqual(entities.headers["Referer"], "https://tokenfactory.nebius.com/organization/payments")
        XCTAssertEqual(entities.headers["X-Requested-With"], "XMLHttpRequest")

        let balance = try XCTUnwrap(routing.requests.first { $0.url.absoluteString == NebiusUsageClient.balanceURL })
        XCTAssertEqual(String(data: balance.body ?? Data(), encoding: .utf8), #"{"contractId":"contract-y"}"#)
    }

    func testRefreshOnAuthFailureReportsExpiredSession() async {
        for status in [401, 403] {
            let provider = makeProvider(handler: { _ in
                HTTPResponse(statusCode: status, headers: [:], body: Data(#"{"code":"EBADCSRFTOKEN"}"#.utf8))
            })

            let snapshot = await provider.refresh()

            XCTAssertEqual(snapshot.errorCategory, .authInvalid, "HTTP \(status)")
        }
    }

    func testRefreshOnServerFailureReportsHTTPError() async {
        let provider = makeProvider(handler: { _ in
            HTTPResponse(statusCode: 500, headers: [:], body: Data("{}".utf8))
        })
        let snapshot = await provider.refresh()
        XCTAssertEqual(snapshot.errorCategory, .http5xx)
    }

    func testRefreshOnTransportFailureReportsNetwork() async {
        let provider = makeProvider(handler: { _ in throw URLError(.notConnectedToInternet) })
        let snapshot = await provider.refresh()
        XCTAssertEqual(snapshot.errorCategory, .network)
    }

    func testRefreshOnMalformedEntitiesReportsError() async {
        let provider = makeProvider(handler: { _ in
            HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"currency":1}"#.utf8))
        })
        let snapshot = await provider.refresh()
        XCTAssertNotNil(snapshot.errorCategory)
        XCTAssertTrue(snapshot.lines.contains { $0.isError })
    }

    func testRefreshWithoutCaptureReportsMissing() async {
        let provider = makeProvider(handler: { _ in fatalError("no network expected") }, blob: nil)
        let snapshot = await provider.refresh()
        XCTAssertNotNil(snapshot.errorCategory)
        XCTAssertTrue(snapshot.lines.contains { $0.isError })
    }

    func testRefreshWithGarbageBlobReportsInvalid() async {
        let provider = makeProvider(handler: { _ in fatalError("no network expected") }, blob: "nb-inference-key")
        let snapshot = await provider.refresh()
        XCTAssertNotNil(snapshot.errorCategory)
    }

    func testDefaultLayoutRegistersBalanceAboveTheFold() {
        XCTAssertTrue(DefaultLayout.metricIDs.contains("nebius.balance"))
        XCTAssertTrue(DefaultLayout.expandedMetricIDs.allSatisfy { !$0.hasPrefix("nebius.") })
        XCTAssertTrue(DefaultLayout.pinnedMetricIDs.allSatisfy { !$0.hasPrefix("nebius.") })
        XCTAssertFalse(DefaultLayout.metricIDs.contains("nebius.models"))
    }

    func testBootstrapRenewalReachesBillingAndNextRefresh() async throws {
        let auth = try browserAuthStore(pasteBlob: nebiusCapture)
        let http = RoutingHTTPClient { request in
            if request.url.absoluteString == NebiusUsageClient.bootstrapURL {
                return HTTPResponse(statusCode: 200, headers: [
                    "set-cookie": "__Host-app_session=renewed; Path=/; Secure; HttpOnly"
                ], body: Data())
            }
            guard request.headers["Cookie"]?.contains("__Host-app_session=renewed") == true else {
                return HTTPResponse(statusCode: 401, headers: [:], body: Data())
            }
            let body = request.url.absoluteString == NebiusUsageClient.entitiesURL
                ? #"{"billingEntities":{"contractId":"contract-y"}}"# : #"{"balance":"21.57"}"#
            return HTTPResponse(statusCode: 201, headers: [:], body: Data(body.utf8))
        }
        let provider = NebiusProvider(authStore: auth, usageClient: NebiusUsageClient(http: http))
        for _ in 0..<2 {
            let result = await provider.refresh()
            XCTAssertNil(result.errorCategory)
        }
        let pages = http.requests.filter { $0.url.absoluteString == NebiusUsageClient.bootstrapURL }
        XCTAssertTrue(pages.last?.headers["Cookie"]?.contains("__Host-app_session=renewed") == true)
    }

    func testRefreshFallsBackToPasteWhenBrowserSessionIsRejected() async throws {
        // Reproduces a jar whose __Host-app_session has not expired client-side but is dead
        // server-side, alongside a fresh paste that still works. The browser used to win and the
        // refresh reported "session expired" even though the paste was valid.
        let authStore = try browserAuthStore(pasteBlob: nebiusCapture)
        let routing = RoutingHTTPClient { request in
            let cookie = request.headers["Cookie"] ?? ""
            if request.url.absoluteString == NebiusUsageClient.bootstrapURL {
                return HTTPResponse(statusCode: cookie.contains("__Host-app_session=stale") ? 401 : 200,
                                    headers: [:], body: Data("<html>login</html>".utf8))
            }
            if cookie.contains("sess=abc") {
                if request.url.absoluteString == NebiusUsageClient.entitiesURL {
                    return HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"billingEntities":{"contractId":"contract-y"}}"#.utf8))
                }
                return HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"balance":"24.99"}"#.utf8))
            }
            return HTTPResponse(statusCode: 401, headers: [:], body: Data("{}".utf8))
        }
        let provider = NebiusProvider(
            authStore: authStore,
            usageClient: NebiusUsageClient(http: routing),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        let snapshot = await provider.refresh()

        XCTAssertNil(snapshot.errorCategory)
        guard case .values(let label, let values, _, _, _, _) = snapshot.lines.first else {
            return XCTFail("expected values line")
        }
        XCTAssertEqual(label, "Balance")
        XCTAssertEqual(values.first?.number ?? 0, 24.99, accuracy: 0.0001)
        XCTAssertTrue(routing.requests.contains { $0.headers["Cookie"]?.contains("__Host-app_session=stale") == true })
        XCTAssertTrue(routing.requests.contains { $0.headers["Cookie"]?.contains("sess=abc") == true },
                      "the paste must be retried after the browser session is rejected")
    }

    func testRefreshFallsBackToPasteWhenBrowserBillingCallIsRejected() async throws {
        // The bootstrap page can still answer while the billing call rejects the stale cookie.
        let authStore = try browserAuthStore(pasteBlob: nebiusCapture)
        let routing = RoutingHTTPClient { request in
            let cookie = request.headers["Cookie"] ?? ""
            if request.url.absoluteString == NebiusUsageClient.bootstrapURL {
                return HTTPResponse(statusCode: 200, headers: [:], body: Data("<html></html>".utf8))
            }
            if cookie.contains("sess=abc") {
                if request.url.absoluteString == NebiusUsageClient.entitiesURL {
                    return HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"billingEntities":{"contractId":"contract-y"}}"#.utf8))
                }
                return HTTPResponse(statusCode: 201, headers: [:], body: Data(#"{"balance":"24.99"}"#.utf8))
            }
            return HTTPResponse(statusCode: 401, headers: [:], body: Data("{}".utf8))
        }
        let provider = NebiusProvider(
            authStore: authStore,
            usageClient: NebiusUsageClient(http: routing),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        let snapshot = await provider.refresh()

        XCTAssertNil(snapshot.errorCategory)
        XCTAssertTrue(routing.requests.contains { request in
            request.url.absoluteString == NebiusUsageClient.entitiesURL
                && request.headers["Cookie"]?.contains("__Host-app_session=stale") == true
        }, "the browser billing call must be attempted first")
        XCTAssertTrue(routing.requests.contains { $0.headers["Cookie"]?.contains("sess=abc") == true },
                      "the paste must be retried after the billing call is rejected")
    }

    func testRefreshReportsExpiredSessionWhenBrowserAndPasteAreBothStale() async throws {
        let stalePaste = "curl 'https://tokenfactory.nebius.com/api-mfe/billing/gateway/root/customers/getBalance' "
            + "-H 'cookie: sess=old' -H 'x-csrf-token: csrfold' -H 'x-tenant-id: aitenant-old'"
        let authStore = try browserAuthStore(pasteBlob: stalePaste)
        let routing = RoutingHTTPClient { _ in
            HTTPResponse(statusCode: 401, headers: [:], body: Data("{}".utf8))
        }
        let provider = NebiusProvider(
            authStore: authStore,
            usageClient: NebiusUsageClient(http: routing),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.errorCategory, .authInvalid)
        XCTAssertTrue(routing.requests.contains { $0.headers["Cookie"]?.contains("sess=old") == true },
                      "the paste must still be retried once")
        XCTAssertTrue(snapshot.lines.contains { $0.isError })
    }

}

final class NebiusBrowserAuthTests: XCTestCase {
    private let profile = ChromiumBrowserProfile(
        browserName: "OpenBot", keychainService: "OpenBot Safe Storage",
        keychainAccount: "OpenBot Key", cookiesPath: "/fake/Cookies"
    )

    private func browserStore(
        sqliteRows: String?,
        probeTimestamp: String? = "100",
        keyPassword: String? = "pw"
    ) -> ChromiumCookieStore {
        let sqlite = FakeChromiumSQLite { _, sql in
            if sql.contains("json_group_array") { return sqliteRows }
            return probeTimestamp  // probe query
        }
        return ChromiumCookieStore(
            sqlite: sqlite,
            keyReader: FakeChromiumKeyReader(password: keyPassword),
            profileOverride: sqliteRows == nil && probeTimestamp == nil ? [] : [profile],
            keyCache: ChromiumSafeStorageKeyCache()
        )
    }

    func testBrowserSessionWinsOverPaste() throws {
        let key = try ChromiumCookieStore.deriveKey(password: "pw")
        let hostHash = Data(SHA256.hash(data: Data("tokenfactory.nebius.com".utf8)))
        let encrypted = try XCTUnwrap(encryptForTest(hostHash + Data("sess".utf8), key: key))
        let rows = "[[\"tokenfactory.nebius.com\",\"__Host-app_session\",\"encrypted:\(encrypted)\"]]"
        let cookieStore = browserStore(sqliteRows: rows)
        let store = NebiusAuthStore(
            cookieStore: cookieStore,
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"curl -H paste"}"#]),
            environment: FakeEnvironment()
        )

        guard case .browserCookies(let browser) = store.loadSession() else {
            return XCTFail("expected browserCookies, got \(store.loadSession())")
        }
        XCTAssertEqual(browser.cookieHeader, "__Host-app_session=sess")
        XCTAssertNil(browser.tenantId)
    }

    func testBrowserCookiesMergeTenantFromPaste() throws {
        // The tenant never rides in any cookie, so a paste supplying it completes the browser
        // session — the hybrid that keeps cookies self-refreshing after one paste.
        let key = try ChromiumCookieStore.deriveKey(password: "pw")
        let encrypted = try XCTUnwrap(encryptForTest(Data("sess".utf8), key: key))
        let rows = "[[\"tokenfactory.nebius.com\",\"__Host-app_session\",\"encrypted:\(encrypted)\"]]"
        let cookieStore = browserStore(sqliteRows: rows)
        let store = NebiusAuthStore(
            cookieStore: cookieStore,
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"curl 'x' -H 'cookie: a=1' -H 'x-csrf-token: pastedcsrf' -H 'x-tenant-id: aitenant-e00hpz5g96wc5es10h'"}"#]),
            environment: FakeEnvironment()
        )
        guard case .browserCookies(let browser) = store.loadSession() else {
            return XCTFail("expected browserCookies, got \(store.loadSession())")
        }
        XCTAssertEqual(browser.tenantId, "aitenant-e00hpz5g96wc5es10h")
        XCTAssertEqual(browser.csrfToken, "pastedcsrf")
    }

    func testBrowserCookiesWithoutTenantAnywhereHaveNone() throws {
        let key = try ChromiumCookieStore.deriveKey(password: "pw")
        let encrypted = try XCTUnwrap(encryptForTest(Data("sess".utf8), key: key))
        let rows = "[[\"tokenfactory.nebius.com\",\"__Host-app_session\",\"encrypted:\(encrypted)\"]]"
        let cookieStore = browserStore(sqliteRows: rows)
        let store = NebiusAuthStore(cookieStore: cookieStore, files: FakeFiles(), environment: FakeEnvironment())
        guard case .browserCookies(let browser) = store.loadSession() else {
            return XCTFail("expected browserCookies, got \(store.loadSession())")
        }
        XCTAssertNil(browser.tenantId)
    }

    func testPasteUsedWhenNoBrowserRows() {
        let cookieStore = browserStore(sqliteRows: nil, probeTimestamp: nil)
        let store = NebiusAuthStore(
            cookieStore: cookieStore,
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"curl 'x' -H 'cookie: a=1' -H 'x-csrf-token: t' -H 'x-tenant-id: ten'"}"#]),
            environment: FakeEnvironment()
        )
        guard case .session = store.loadSession() else {
            return XCTFail("expected pasted session, got \(store.loadSession())")
        }
    }

    func testKeychainDenialFallsBackToPaste() throws {
        let key = try ChromiumCookieStore.deriveKey(password: "pw")
        let encrypted = try XCTUnwrap(encryptForTest(Data("sess".utf8), key: key))
        let rows = "[[\"tokenfactory.nebius.com\",\"__Host-app_session\",\"encrypted:\(encrypted)\"]]"
        let cookieStore = browserStore(sqliteRows: rows, keyPassword: nil)
        let store = NebiusAuthStore(
            cookieStore: cookieStore,
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"curl 'x' -H 'cookie: a=1' -H 'x-csrf-token: t' -H 'x-tenant-id: ten'"}"#]),
            environment: FakeEnvironment()
        )
        guard case .session = store.loadSession() else {
            return XCTFail("denied browser + paste should use paste, got \(store.loadSession())")
        }
    }

    func testKeychainDenialWithoutPasteReportsPermission() throws {
        let key = try ChromiumCookieStore.deriveKey(password: "pw")
        let encrypted = try XCTUnwrap(encryptForTest(Data("sess".utf8), key: key))
        let rows = "[[\"tokenfactory.nebius.com\",\"__Host-app_session\",\"encrypted:\(encrypted)\"]]"
        let cookieStore = browserStore(sqliteRows: rows, keyPassword: nil)
        let store = NebiusAuthStore(cookieStore: cookieStore, files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertEqual(store.loadSession(), .browserPermissionRequired)
    }

    func testBrowserRowsMakeCaptureMaterialWithoutPaste() {
        let cookieStore = browserStore(sqliteRows: nil, probeTimestamp: "100")
        let store = NebiusAuthStore(cookieStore: cookieStore, files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertTrue(store.hasCaptureMaterial())
    }

    func testTenantScanFindsPlaintextTenant() {
        let values = ["x=1", "prefix-aitenant-e00hpz5g96wc5es10h-suffix"]
        XCTAssertEqual(NebiusUsageMapper.embeddedTenantId(inCookieValues: values), "aitenant-e00hpz5g96wc5es10h")
    }

    func testTenantScanSkipsPseudoTenants() {
        let values = ["aitenant-e00nebius aitenant-e00tokenfactory"]
        XCTAssertNil(NebiusUsageMapper.embeddedTenantId(inCookieValues: values))
    }

    func testTenantScanDecodesSignedSessionPayload() {
        // express-session shape: URL-encoded s:<base64url payload>.<signature>, payload embedding
        // the tenant as plain ASCII the way protobuf length-delimited fields carry it.
        let payloadBytes = Data("\n$01a185e2-11b0 x aitenant-e00hpz5g96wc5es10h\u{12}\u{4}APAC".utf8)
        let b64 = payloadBytes.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let value = "s%3A" + b64 + ".sigpart"
        XCTAssertEqual(NebiusUsageMapper.embeddedTenantId(inCookieValues: [value]), "aitenant-e00hpz5g96wc5es10h")
    }

    func testTenantScanIgnoresOpaqueValues() {
        XCTAssertNil(NebiusUsageMapper.embeddedTenantId(inCookieValues: ["sess", "abc123"]))
    }

    func testCSRFTokenParsesFromBootstrapHTML() {
        let html = #"{"bootstrap":{"csrfToken":""# + String(repeating: "ab", count: 64) + #""}}"#
        XCTAssertEqual(NebiusUsageMapper.csrfToken(fromHTML: html), String(repeating: "ab", count: 64))
        XCTAssertNil(NebiusUsageMapper.csrfToken(fromHTML: "<html>login</html>"))
    }
}

/// Test-local AES-CBC encryption matching Chromium's scheme, returning hex like the sqlite layer
/// carries. Shared by the browser-path tests for both providers.
func encryptForTest(_ plaintext: Data, key: Data) throws -> String? {
    let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128)
    var output = Data(count: plaintext.count + kCCBlockSizeAES128)
    var outputLength = 0
    let capacity = output.count
    let status = output.withUnsafeMutableBytes { outputBytes in
        plaintext.withUnsafeBytes { plaintextBytes in
            key.withUnsafeBytes { keyBytes in
                iv.withUnsafeBytes { ivBytes in
                    CCCrypt(
                        CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyBytes.baseAddress, key.count, ivBytes.baseAddress,
                        plaintextBytes.baseAddress, plaintext.count,
                        outputBytes.baseAddress, capacity, &outputLength
                    )
                }
            }
        }
    }
    guard status == CCCryptorStatus(kCCSuccess) else { return nil }
    output.count = outputLength
    return (Data("v10".utf8) + output).map { String(format: "%02x", $0) }.joined()
}
