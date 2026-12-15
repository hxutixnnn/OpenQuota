import XCTest
@testable import OpenUsage

private let typeSafeCapture = "curl 'https://console.typesafe.ai/api/billing/balance' -H 'cookie: session=abc; session_id=sid' -H 'accept: */*'"
private let typeSafeBareCookies = "session=abc; session_id=sid; organization_id=org_1"

final class TypeSafeAuthStoreTests: XCTestCase {
    func testLoadsConfigBeforeEnvironment() {
        let store = TypeSafeAuthStore(
            cookieStore: ChromiumCookieStore(profileOverride: []),
            files: FakeFiles([TypeSafeAuthStore.configPaths[0]: #"{"apiKey":"ts-file"}"#]),
            environment: FakeEnvironment(["TYPESAFE_CONSOLE_SESSION": "ts-env"])
        )
        XCTAssertEqual(store.currentAPIKey(), "ts-file")
    }

    func testFallsBackToEnvironment() {
        let store = TypeSafeAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: FakeFiles(), environment: FakeEnvironment(["TYPESAFE_CONSOLE_SESSION": "ts-env"]))
        XCTAssertEqual(store.currentAPIKey(), "ts-env")
    }

    func testLoadSessionParsesCurlCapture() {
        let blob = typeSafeCapture.replacingOccurrences(of: "\"", with: "\\\"")
        let store = TypeSafeAuthStore(
            cookieStore: ChromiumCookieStore(profileOverride: []),
            files: FakeFiles([TypeSafeAuthStore.configPaths[0]: "{\"apiKey\":\"\(blob)\"}"]),
            environment: FakeEnvironment()
        )
        guard case .session(let session) = store.loadSession() else {
            return XCTFail("expected session, got \(store.loadSession())")
        }
        XCTAssertEqual(session.cookieHeader, "session=abc; session_id=sid")
    }

    func testLoadSessionAcceptsBareCookies() {
        // TypeSafe needs nothing beyond the cookie header, so a bare cookie paste is complete.
        let blob = typeSafeBareCookies.replacingOccurrences(of: "\"", with: "\\\"")
        let store = TypeSafeAuthStore(
            cookieStore: ChromiumCookieStore(profileOverride: []),
            files: FakeFiles([TypeSafeAuthStore.configPaths[0]: "{\"apiKey\":\"\(blob)\"}"]),
            environment: FakeEnvironment()
        )
        guard case .session(let session) = store.loadSession() else {
            return XCTFail("expected session, got \(store.loadSession())")
        }
        XCTAssertEqual(session.cookieHeader, typeSafeBareCookies)
    }

    func testLoadSessionNoneWhenNoBlob() {
        let store = TypeSafeAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertEqual(store.loadSession(), .none)
        XCTAssertFalse(store.hasCaptureMaterial())
    }

    func testLoadSessionInvalidWhenBlobUnparsable() {
        let store = TypeSafeAuthStore(
            cookieStore: ChromiumCookieStore(profileOverride: []),
            files: FakeFiles([TypeSafeAuthStore.configPaths[0]: #"{"apiKey":"tskf-inference-key"}"#]),
            environment: FakeEnvironment()
        )
        XCTAssertEqual(store.loadSession(), .invalid)
        XCTAssertTrue(store.hasCaptureMaterial())
    }

    func testSaveWritesTrimmedJSONConfigFile() throws {
        let files = FakeFiles()
        let store = TypeSafeAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: files, environment: FakeEnvironment())
        try store.saveAPIKey("  ts-new  ")
        XCTAssertEqual(files.files[TypeSafeAuthStore.configPaths[0]], #"{"apiKey":"ts-new"}"#)
    }

    func testDeleteClearsAllPaths() throws {
        let files = FakeFiles([
            TypeSafeAuthStore.configPaths[0]: #"{"apiKey":"ts-primary"}"#,
            TypeSafeAuthStore.configPaths[1]: "ts-alt"
        ])
        let store = TypeSafeAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: files, environment: FakeEnvironment())
        try store.deleteAPIKey()
        for path in TypeSafeAuthStore.configPaths { XCTAssertNil(files.files[path], path) }
    }
}

final class TypeSafeUsageMapperTests: XCTestCase {
    func testMapsBalanceCentsToDollars() throws {
        let lines = try XCTUnwrap(TypeSafeUsageMapper.lines(from: Data(#"{"balanceCents":499}"#.utf8)))
        guard case .values(let label, let values, _, _, _, _) = lines.first else {
            return XCTFail("expected values line")
        }
        XCTAssertEqual(label, "Balance")
        let dollars = try XCTUnwrap(values.first { $0.kind == .dollars })
        XCTAssertEqual(dollars.number, 4.99, accuracy: 0.0001)
    }

    func testZeroBalanceIsARealZero() throws {
        let lines = try XCTUnwrap(TypeSafeUsageMapper.lines(from: Data(#"{"balanceCents":0}"#.utf8)))
        guard case .values(_, let values, _, _, _, _) = lines.first else { return XCTFail() }
        XCTAssertEqual(values.first?.number ?? -1, 0)
    }

    func testMalformedPayloadReturnsNil() {
        XCTAssertNil(TypeSafeUsageMapper.lines(from: Data(#"{}"#.utf8)))
        XCTAssertNil(TypeSafeUsageMapper.lines(from: Data(#"{"balanceCents":"abc"}"#.utf8)))
        XCTAssertNil(TypeSafeUsageMapper.lines(from: Data("not json".utf8)))
    }
}

@MainActor
final class TypeSafeProviderTests: XCTestCase {
    private func makeProvider(
        handler: @escaping @Sendable (HTTPRequest) throws -> HTTPResponse,
        blob: String? = typeSafeCapture
    ) -> TypeSafeProvider {
        var files: [String: String] = [:]
        if let blob {
            files[TypeSafeAuthStore.configPaths[0]] = "{\"apiKey\":\"\(blob.replacingOccurrences(of: "\"", with: "\\\""))\"}"
        }
        return TypeSafeProvider(
            authStore: TypeSafeAuthStore(cookieStore: ChromiumCookieStore(profileOverride: []), files: FakeFiles(files), environment: FakeEnvironment()),
            usageClient: TypeSafeUsageClient(http: RoutingHTTPClient(handler: handler)),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )
    }

    /// An auth store whose browser jar has one TypeSafe session cookie, plus an optional paste.
    private func browserAuthStore(pasteBlob: String?, browserSession: String = "stale") throws -> TypeSafeAuthStore {
        let key = try ChromiumCookieStore.deriveKey(password: "pw")
        let encrypted = try XCTUnwrap(encryptForTest(Data(browserSession.utf8), key: key))
        let rows = "[[\"console.typesafe.ai\",\"session\",\"encrypted:\(encrypted)\"]]"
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
            files[TypeSafeAuthStore.configPaths[0]] = "{\"apiKey\":\"\(pasteBlob.replacingOccurrences(of: "\"", with: "\\\""))\"}"
        }
        return TypeSafeAuthStore(cookieStore: cookieStore, files: FakeFiles(files), environment: FakeEnvironment())
    }

    func testRefreshFallsBackToPasteWhenBrowserSessionIsRejected() async throws {
        // Reproduces a jar whose session cookie has not expired client-side but is dead
        // server-side, alongside a fresh paste that still works.
        let authStore = try browserAuthStore(pasteBlob: typeSafeCapture)
        let routing = RoutingHTTPClient { request in
            let cookie = request.headers["Cookie"] ?? ""
            if cookie.contains("session=stale") {
                return HTTPResponse(statusCode: 401, headers: [:], body: Data(#"{"code":"session_expired"}"#.utf8))
            }
            return HTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"balanceCents":499}"#.utf8))
        }
        let provider = TypeSafeProvider(
            authStore: authStore,
            usageClient: TypeSafeUsageClient(http: routing),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        let snapshot = await provider.refresh()

        XCTAssertNil(snapshot.errorCategory)
        guard case .values(let label, let values, _, _, _, _) = snapshot.lines.first else {
            return XCTFail("expected values line")
        }
        XCTAssertEqual(label, "Balance")
        XCTAssertEqual(values.first?.number ?? 0, 4.99, accuracy: 0.0001)
        XCTAssertTrue(routing.requests.contains { $0.headers["Cookie"]?.contains("session=stale") == true })
        XCTAssertTrue(routing.requests.contains { $0.headers["Cookie"]?.contains("session=abc") == true },
                      "the paste must be retried after the browser session is rejected")
    }

    func testRefreshMapsBalance() async throws {
        let provider = makeProvider(handler: { request in
            XCTAssertEqual(request.method, "GET")
            XCTAssertEqual(request.url.absoluteString, TypeSafeUsageClient.balanceURL)
            XCTAssertEqual(request.headers["Cookie"], "session=abc; session_id=sid")
            XCTAssertEqual(request.headers["Origin"], "https://console.typesafe.ai")
            XCTAssertEqual(request.headers["Referer"], "https://console.typesafe.ai/")
            XCTAssertNil(request.headers["X-CSRF-Token"])
            return HTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"balanceCents":499}"#.utf8))
        })

        let snapshot = await provider.refresh()

        XCTAssertNil(snapshot.errorCategory)
        guard case .values(let label, let values, _, _, _, _) = snapshot.lines.first else {
            return XCTFail("expected values line")
        }
        XCTAssertEqual(label, "Balance")
        XCTAssertEqual(values.first?.number ?? 0, 4.99, accuracy: 0.0001)
    }

    func testRefreshOnAuthFailureReportsExpiredSession() async {
        for status in [401, 403] {
            let provider = makeProvider(handler: { _ in
                HTTPResponse(statusCode: status, headers: [:], body: Data(#"{"error":"Unauthorized","code":"session_expired"}"#.utf8))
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

    func testRefreshOnMalformedPayloadReportsError() async {
        let provider = makeProvider(handler: { _ in
            HTTPResponse(statusCode: 200, headers: [:], body: Data("<html>cloudflare</html>".utf8))
        })
        let snapshot = await provider.refresh()
        XCTAssertNotNil(snapshot.errorCategory)
        XCTAssertTrue(snapshot.lines.contains { $0.isError })
    }

    func testRefreshWithoutCaptureReportsMissing() async {
        let provider = makeProvider(handler: { _ in fatalError("no network expected") }, blob: nil)
        let snapshot = await provider.refresh()
        XCTAssertNotNil(snapshot.errorCategory)
    }

    func testRefreshWithGarbageBlobReportsInvalid() async {
        let provider = makeProvider(handler: { _ in fatalError("no network expected") }, blob: "tskf-inference-key")
        let snapshot = await provider.refresh()
        XCTAssertNotNil(snapshot.errorCategory)
    }

    func testDefaultLayoutRegistersBalanceAboveTheFold() {
        XCTAssertTrue(DefaultLayout.metricIDs.contains("typesafe.balance"))
        XCTAssertTrue(DefaultLayout.expandedMetricIDs.allSatisfy { !$0.hasPrefix("typesafe.") })
        XCTAssertTrue(DefaultLayout.pinnedMetricIDs.allSatisfy { !$0.hasPrefix("typesafe.") })
        XCTAssertFalse(DefaultLayout.metricIDs.contains("typesafe.models"))
    }
}
