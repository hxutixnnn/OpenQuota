import XCTest
@testable import OpenUsage

final class OpenAIPlatformAuthStoreTests: XCTestCase {
    private let primary = OpenAIPlatformAuthStore.configPaths[0]

    func testLoadsConfigBeforeEnvironment() {
        let store = OpenAIPlatformAuthStore(
            files: FakeFiles([primary: #"{"apiKey":"sk-admin-file"}"#]),
            environment: FakeEnvironment(["OPENAI_ADMIN_KEY": "sk-admin-env"])
        )
        XCTAssertEqual(store.loadAPIKey(), "sk-admin-file")
    }

    func testLoadsPlainTextAndAlternateJSONFields() {
        let plain = OpenAIPlatformAuthStore(
            files: FakeFiles([primary: "  sk-admin-plain\n"]),
            environment: FakeEnvironment()
        )
        XCTAssertEqual(plain.loadAPIKey(), "sk-admin-plain")

        let alternate = OpenAIPlatformAuthStore(
            files: FakeFiles([primary: #"{"api_key":"sk-admin-json"}"#]),
            environment: FakeEnvironment()
        )
        XCTAssertEqual(alternate.loadAPIKey(), "sk-admin-json")
    }

    func testReturnsNilWhenNoKeyAnywhere() {
        let store = OpenAIPlatformAuthStore(files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertNil(store.loadAPIKey())
    }

    func testSaveWritesTrimmedJSONAndLoadsBack() throws {
        let files = FakeFiles()
        let store = OpenAIPlatformAuthStore(files: files, environment: FakeEnvironment())

        try store.saveAPIKey("  sk-admin-new  ")

        XCTAssertEqual(files.files[primary], #"{"apiKey":"sk-admin-new"}"#)
        XCTAssertEqual(store.loadAPIKey(), "sk-admin-new")
    }

    func testSaveRejectsEmptyKey() {
        let files = FakeFiles()
        let store = OpenAIPlatformAuthStore(files: files, environment: FakeEnvironment())

        XCTAssertThrowsError(try store.saveAPIKey("   ")) { error in
            XCTAssertEqual(error as? OpenAIPlatformAuthError, .missingKey)
        }
        XCTAssertNil(files.files[primary])
    }

    func testKeyStatusReportsAllFourStates() {
        let envKey = ["OPENAI_ADMIN_KEY": "sk-admin-env"]
        let file = [primary: #"{"apiKey":"sk-admin-file"}"#]

        XCTAssertEqual(OpenAIPlatformAuthStore(files: FakeFiles(), environment: FakeEnvironment()).keyStatus(), .notSet)
        XCTAssertEqual(OpenAIPlatformAuthStore(files: FakeFiles(), environment: FakeEnvironment(envKey)).keyStatus(), .fromEnvironment)
        XCTAssertEqual(OpenAIPlatformAuthStore(files: FakeFiles(file), environment: FakeEnvironment()).keyStatus(), .saved)
        XCTAssertEqual(OpenAIPlatformAuthStore(files: FakeFiles(file), environment: FakeEnvironment(envKey)).keyStatus(), .overrideActive)
    }

    func testSavedKeyOverridesEnvironmentAndCurrentKeyReturnsEffectiveKey() throws {
        let files = FakeFiles()
        let store = OpenAIPlatformAuthStore(
            files: files,
            environment: FakeEnvironment(["OPENAI_ADMIN_KEY": "sk-admin-env"])
        )

        try store.saveAPIKey("sk-admin-saved")

        XCTAssertEqual(store.loadAPIKey(), "sk-admin-saved")
        XCTAssertEqual(store.currentAPIKey(), "sk-admin-saved")
        XCTAssertEqual(store.keyStatus(), .overrideActive)
    }

    func testDeleteClearsSavedKeyAndFallsBackToEnvironment() throws {
        let files = FakeFiles([primary: #"{"apiKey":"sk-admin-file"}"#])
        let store = OpenAIPlatformAuthStore(
            files: files,
            environment: FakeEnvironment(["OPENAI_ADMIN_KEY": "sk-admin-env"])
        )

        try store.deleteAPIKey()

        XCTAssertNil(files.files[primary])
        XCTAssertEqual(store.loadAPIKey(), "sk-admin-env")
        XCTAssertEqual(store.keyStatus(), .fromEnvironment)
    }

    func testDeleteIsNoOpWhenFileMissing() throws {
        let store = OpenAIPlatformAuthStore(files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertNoThrow(try store.deleteAPIKey())
        XCTAssertEqual(store.keyStatus(), .notSet)
    }
}

final class OpenAIPlatformUsageClientTests: XCTestCase {
    func testSendsAdminAuthAndPaginatesAcrossPages() async throws {
        let http = RoutingHTTPClient { request in
            if request.url.query?.contains("page=p2") == true {
                return openAIPlatformJSONResponse(openAIPlatformPage([
                    openAIPlatformBucket("2026-12-02", amounts: [2])
                ]))
            }
            return openAIPlatformJSONResponse(openAIPlatformPage([
                openAIPlatformBucket("2026-12-01", amounts: [1])
            ], hasMore: true, nextPage: "p2"))
        }
        let client = OpenAIPlatformUsageClient(http: http)

        let costs = try await client.fetchDailyCosts(
            apiKey: "sk-admin-test",
            startTime: openAIPlatformDate("2026-12-01T00:00:00Z"),
            limit: 31
        )

        XCTAssertEqual(costs.map(\.day), ["2026-12-01", "2026-12-02"])
        XCTAssertEqual(costs.map(\.amountUSD), [1, 2])
        XCTAssertEqual(http.requests.count, 2)

        let first = try XCTUnwrap(http.requests.first)
        XCTAssertEqual(first.method, "GET")
        XCTAssertEqual(first.url.absoluteString.split(separator: "?").first.map(String.init),
                       OpenAIPlatformUsageClient.costsURL)
        XCTAssertEqual(first.headers["Authorization"], "Bearer sk-admin-test")
        let query = try XCTUnwrap(first.url.query)
        XCTAssertTrue(query.contains("start_time=\(Int(openAIPlatformDate("2026-12-01T00:00:00Z").timeIntervalSince1970))"))
        XCTAssertTrue(query.contains("bucket_width=1d"))
        XCTAssertTrue(query.contains("limit=31"))
        XCTAssertFalse(query.contains("page="))
        XCTAssertTrue(http.requests[1].url.query?.contains("page=p2") == true)
    }

    func testStopsWhenHasMoreIsFalse() async throws {
        let http = RoutingHTTPClient { _ in
            openAIPlatformJSONResponse(openAIPlatformPage([openAIPlatformBucket("2026-12-01", amounts: [1])]))
        }
        let client = OpenAIPlatformUsageClient(http: http)

        _ = try await client.fetchDailyCosts(apiKey: "sk-admin-test", startTime: openAIPlatformDate("2026-12-01T00:00:00Z"))

        XCTAssertEqual(http.requests.count, 1)
    }

    func testMaps401ToInvalidKey() async {
        await assertAuthError(.invalidKey) { client in
            _ = try await client.fetchDailyCosts(apiKey: "sk-admin-bad", startTime: openAIPlatformDate("2026-12-01T00:00:00Z"))
        }
    }

    func testMaps403ToInsufficientPermissions() async {
        await assertAuthError(.insufficientPermissions) { client in
            _ = try await client.fetchDailyCosts(apiKey: "sk-standard", startTime: openAIPlatformDate("2026-12-01T00:00:00Z"))
        }
    }

    func testMaps429ToRateLimited() async {
        await assertUsageError(.rateLimited) { client in
            _ = try await client.fetchDailyCosts(apiKey: "sk-admin-test", startTime: openAIPlatformDate("2026-12-01T00:00:00Z"))
        }
    }

    func testMaps500ToServerError() async {
        await assertUsageError(.serverError(500)) { client in
            _ = try await client.fetchDailyCosts(apiKey: "sk-admin-test", startTime: openAIPlatformDate("2026-12-01T00:00:00Z"))
        }
    }

    func testMapsTransportFailureToConnectionFailed() async {
        let client = OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in
            throw URLError(.notConnectedToInternet)
        })
        await assertUsageError(.connectionFailed) { client in
            _ = try await client.fetchDailyCosts(apiKey: "sk-admin-test", startTime: openAIPlatformDate("2026-12-01T00:00:00Z"))
        }
    }

    func testRejectsMalformedPage() async {
        let client = OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in
            HTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"data":"nope"}"#.utf8))
        })
        await assertUsageError(.malformedPage("data is not an array of buckets")) { client in
            _ = try await client.fetchDailyCosts(apiKey: "sk-admin-test", startTime: openAIPlatformDate("2026-12-01T00:00:00Z"))
        }
    }

    func testRejectsRepeatedPaginationCursor() async {
        let http = RoutingHTTPClient { _ in
            return openAIPlatformJSONResponse(openAIPlatformPage(
                [openAIPlatformBucket("2026-12-01", amounts: [1])],
                hasMore: true,
                nextPage: "p2"
            ))
        }
        let client = OpenAIPlatformUsageClient(http: http)

        do {
            _ = try await client.fetchDailyCosts(apiKey: "sk-admin-test", startTime: openAIPlatformDate("2026-12-01T00:00:00Z"))
            XCTFail("expected a repeated-cursor error")
        } catch let error as OpenAIPlatformUsageError {
            XCTAssertEqual(error, .malformedPage("pagination cursor repeated"))
        } catch {
            XCTFail("unexpected error \(error)")
        }
        XCTAssertEqual(http.requests.count, 2)
    }

    func testStopsAtPaginationPageCap() async {
        let http = RoutingHTTPClient { request in
            let next = request.url.query?.contains("page=p2") == true ? "p3" : "p2"
            return openAIPlatformJSONResponse(openAIPlatformPage(
                [openAIPlatformBucket("2026-12-01", amounts: [1])],
                hasMore: true,
                nextPage: next
            ))
        }
        let client = OpenAIPlatformUsageClient(http: http)

        do {
            _ = try await client.fetchDailyCosts(
                apiKey: "sk-admin-test",
                startTime: openAIPlatformDate("2026-12-01T00:00:00Z"),
                maxPages: 2
            )
            XCTFail("expected the page cap to stop pagination")
        } catch let error as OpenAIPlatformUsageError {
            XCTAssertEqual(error, .paginationLimit)
        } catch {
            XCTFail("unexpected error \(error)")
        }
        XCTAssertEqual(http.requests.count, 2)
    }

    private func assertAuthError(
        _ expected: OpenAIPlatformAuthError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ call: (OpenAIPlatformUsageClient) async throws -> Void
    ) async {
        let client = OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in
            HTTPResponse(statusCode: expected == .invalidKey ? 401 : 403, headers: [:], body: Data())
        })
        do {
            try await call(client)
            XCTFail("expected \(expected)", file: file, line: line)
        } catch let error as OpenAIPlatformAuthError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("unexpected error \(error)", file: file, line: line)
        }
    }

    private func assertUsageError(
        _ expected: OpenAIPlatformUsageError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ call: (OpenAIPlatformUsageClient) async throws -> Void
    ) async {
        let status: Int = {
            switch expected {
            case .rateLimited: return 429
            case .serverError(let status): return status
            default: return 200
            }
        }()
        let client = OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in
            if case .connectionFailed = expected { throw URLError(.notConnectedToInternet) }
            if case .invalidResponse = expected {
                return HTTPResponse(statusCode: 200, headers: [:], body: Data("not json".utf8))
            }
            if case .malformedPage = expected {
                return HTTPResponse(statusCode: 200, headers: [:], body: Data(#"{"data":"nope"}"#.utf8))
            }
            return HTTPResponse(statusCode: status, headers: [:], body: Data())
        })
        do {
            try await call(client)
            XCTFail("expected \(expected)", file: file, line: line)
        } catch let error as OpenAIPlatformUsageError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("unexpected error \(error)", file: file, line: line)
        }
    }
}

@MainActor
final class OpenAIPlatformProviderTests: XCTestCase {
    func testDescriptorsUseOwnerApprovedOrder() {
        let provider = OpenAIPlatformProvider(
            authStore: makeAuthStore(key: "sk-admin-test"),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in openAIPlatformJSONResponse([:]) })
        )

        XCTAssertEqual(provider.provider.id, "openai")
        XCTAssertEqual(provider.provider.displayName, "OpenAI Platform")
        XCTAssertEqual(provider.widgetDescriptors.map(\.id),
                       ["openai.month", "openai.trend", "openai.today", "openai.week"])
        XCTAssertEqual(provider.provider.visibleLinks.map(\.label), ["Usage", "Admin Keys"])
        XCTAssertEqual(provider.apiKeySectionTitle, "Admin API Key")
        XCTAssertEqual(provider.apiKeyPlaceholder, "sk-admin-…")
    }

    func testRefreshMapsCostsToLines() async throws {
        let provider = OpenAIPlatformProvider(
            authStore: makeAuthStore(key: "sk-admin-test"),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { request in
                XCTAssertEqual(request.headers["Authorization"], "Bearer sk-admin-test")
                return openAIPlatformJSONResponse(openAIPlatformPage([
                    openAIPlatformBucket("2026-12-01", amounts: [3]),
                    openAIPlatformBucket("2026-12-07", amounts: [4]),
                    openAIPlatformBucket("2026-12-08", amounts: [5]),
                    openAIPlatformBucket("2026-12-09", amounts: [6])
                ]))
            }),
            now: { openAIPlatformDate("2026-12-09T12:00:00Z") }
        )

        let snapshot = await provider.refresh()

        XCTAssertNil(snapshot.errorCategory)
        XCTAssertEqual(snapshot.lines.map(\.label), ["This Month", "Usage Trend", "Today", "This Week"])
        XCTAssertEqual(dollars(snapshot.lines, "This Month"), 18)
        XCTAssertEqual(dollars(snapshot.lines, "Today"), 6)
        XCTAssertEqual(dollars(snapshot.lines, "This Week"), 15)
    }

    func testRefreshWithoutKeyReportsNotLoggedIn() async {
        let provider = OpenAIPlatformProvider(
            authStore: OpenAIPlatformAuthStore(files: FakeFiles(), environment: FakeEnvironment()),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in
                XCTFail("should not hit the network without a key")
                return openAIPlatformJSONResponse([:])
            })
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.errorCategory, .notLoggedIn)
        XCTAssertEqual(snapshot.lines.first?.label, "Error")
    }

    func testRefreshOn401ReportsInvalidKey() async {
        let provider = OpenAIPlatformProvider(
            authStore: makeAuthStore(key: "sk-admin-bad"),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in
                HTTPResponse(statusCode: 401, headers: [:], body: Data())
            })
        )

        let snapshot = await provider.refresh()
        XCTAssertEqual(snapshot.errorCategory, .authInvalid)
    }

    func testRefreshOn403ReportsInsufficientPermissions() async {
        let provider = OpenAIPlatformProvider(
            authStore: makeAuthStore(key: "sk-standard"),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in
                HTTPResponse(statusCode: 403, headers: [:], body: Data())
            })
        )

        let snapshot = await provider.refresh()
        XCTAssertEqual(snapshot.errorCategory, .authInvalid)
        guard case .badge(_, let text, _, _) = snapshot.lines.first else {
            return XCTFail("expected an error badge")
        }
        XCTAssertTrue(text.contains("Organization Admin"))
    }

    func testRefreshOn429ReportsRateLimited() async {
        let provider = OpenAIPlatformProvider(
            authStore: makeAuthStore(key: "sk-admin-test"),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in
                HTTPResponse(statusCode: 429, headers: [:], body: Data())
            })
        )

        let snapshot = await provider.refresh()
        XCTAssertEqual(snapshot.errorCategory, .rateLimited)
    }

    func testHasLocalCredentialsMirrorsRefreshSources() async {
        let withEnv = OpenAIPlatformProvider(
            authStore: OpenAIPlatformAuthStore(
                files: FakeFiles(),
                environment: FakeEnvironment(["OPENAI_ADMIN_KEY": "sk-admin-env"])
            ),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in openAIPlatformJSONResponse([:]) })
        )
        let withFile = OpenAIPlatformProvider(
            authStore: OpenAIPlatformAuthStore(
                files: FakeFiles([OpenAIPlatformAuthStore.configPaths[0]: #"{"apiKey":"sk-admin-file"}"#]),
                environment: FakeEnvironment()
            ),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in openAIPlatformJSONResponse([:]) })
        )
        let without = OpenAIPlatformProvider(
            authStore: OpenAIPlatformAuthStore(files: FakeFiles(), environment: FakeEnvironment()),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in openAIPlatformJSONResponse([:]) })
        )

        let envResult = await withEnv.hasLocalCredentials()
        let fileResult = await withFile.hasLocalCredentials()
        let noneResult = await without.hasLocalCredentials()
        XCTAssertTrue(envResult)
        XCTAssertTrue(fileResult)
        XCTAssertFalse(noneResult)
    }

    func testAPIKeyManagingDelegatesToAuthStore() throws {
        let files = FakeFiles()
        let provider = OpenAIPlatformProvider(
            authStore: OpenAIPlatformAuthStore(
                files: files,
                environment: FakeEnvironment(["OPENAI_ADMIN_KEY": "sk-admin-env"])
            ),
            usageClient: OpenAIPlatformUsageClient(http: RoutingHTTPClient { _ in openAIPlatformJSONResponse([:]) })
        )

        XCTAssertEqual(provider.apiKeyStatus, .fromEnvironment)
        XCTAssertEqual(provider.currentAPIKey(), "sk-admin-env")

        try provider.saveAPIKey("sk-admin-saved")
        XCTAssertEqual(provider.apiKeyStatus, .overrideActive)
        XCTAssertEqual(provider.currentAPIKey(), "sk-admin-saved")

        try provider.deleteAPIKey()
        XCTAssertEqual(provider.apiKeyStatus, .fromEnvironment)
    }

    private func makeAuthStore(key: String) -> OpenAIPlatformAuthStore {
        OpenAIPlatformAuthStore(files: FakeFiles(), environment: FakeEnvironment(["OPENAI_ADMIN_KEY": key]))
    }

    private func dollars(_ lines: [MetricLine], _ label: String) -> Double? {
        guard case .values(_, let values, _, _, _, _) = lines.first(where: { $0.label == label }) else {
            return nil
        }
        return values.first(where: { $0.kind == .dollars })?.number
    }

}

final class OpenAIPlatformLayoutTests: XCTestCase {
    private let aboveFold = ["openai.month", "openai.trend"]
    private let belowCaret = ["openai.today", "openai.week"]

    func testAllMetricsEnabledByDefault() {
        for id in aboveFold + belowCaret {
            XCTAssertTrue(DefaultLayout.metricIDs.contains(id), "\(id) should be enabled by default")
        }
    }

    func testMonthAndTrendStayAboveTheFold() {
        for id in aboveFold {
            XCTAssertFalse(DefaultLayout.expandedMetricIDs.contains(id), "\(id) should stay above the fold")
        }
    }

    func testTodayAndWeekSitBelowTheCaret() {
        for id in belowCaret {
            XCTAssertTrue(DefaultLayout.expandedMetricIDs.contains(id), "\(id) should sit below the caret")
        }
    }

    func testNothingPinnedByDefault() {
        XCTAssertFalse(
            DefaultLayout.pinnedMetricIDs.contains { $0.hasPrefix("openai.") },
            "a freshly auto-enabled provider adds no menu-bar pins"
        )
    }

    @MainActor
    func testCatalogOrdersOpenAIPlatformBeforeOpenCode() throws {
        let suiteName = "OpenAIPlatformLayoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let ids = ProviderCatalog.make(defaults: defaults).map(\.provider.id)
        let openAI = try XCTUnwrap(ids.firstIndex(of: "openai"))
        let openCode = try XCTUnwrap(ids.firstIndex(of: "opencode"))
        let openRouter = try XCTUnwrap(ids.firstIndex(of: "openrouter"))

        XCTAssertLessThan(openAI, openCode)
        XCTAssertLessThan(openCode, openRouter)
    }
}
