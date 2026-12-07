import XCTest
@testable import OpenUsage

private let nebiusCapture = "curl 'https://tokenfactory.nebius.com/api-mfe/billing/gateway/root/customers/getBalance' -H 'cookie: sess=abc' -H 'x-csrf-token: csrf123' -H 'x-tenant-id: aitenant-test'"

final class NebiusAuthStoreTests: XCTestCase {
    func testLoadsConfigBeforeEnvironment() {
        let primary = NebiusAuthStore.configPaths[0]
        let store = NebiusAuthStore(
            files: FakeFiles([primary: #"{"apiKey":"nb-file"}"#]),
            environment: FakeEnvironment(["NEBIUS_CONSOLE_SESSION": "nb-env"])
        )
        XCTAssertEqual(store.currentAPIKey(), "nb-file")
    }

    func testFallsBackToEnvironment() {
        let store = NebiusAuthStore(files: FakeFiles(), environment: FakeEnvironment(["NEBIUS_CONSOLE_SESSION": "nb-env"]))
        XCTAssertEqual(store.currentAPIKey(), "nb-env")
    }

    func testLoadSessionParsesCompleteCapture() {
        let store = NebiusAuthStore(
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
        let store = NebiusAuthStore(files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertEqual(store.loadSession(), .none)
        XCTAssertFalse(store.hasCaptureMaterial())
    }

    func testLoadSessionInvalidWhenBlobUnparsable() {
        let store = NebiusAuthStore(
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"nb-inference-key"}"#]),
            environment: FakeEnvironment()
        )
        XCTAssertEqual(store.loadSession(), .invalid)
        XCTAssertTrue(store.hasCaptureMaterial())
    }

    func testLoadSessionInvalidWhenBareCookiesLackCSRFAndTenant() {
        // Bare cookies parse as a capture but Nebius needs the CSRF token and tenant id too.
        let store = NebiusAuthStore(
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"sess=abc; other=1"}"#]),
            environment: FakeEnvironment()
        )
        XCTAssertEqual(store.loadSession(), .invalid)
    }

    func testSaveWritesTrimmedJSONConfigFile() throws {
        let files = FakeFiles()
        let store = NebiusAuthStore(files: files, environment: FakeEnvironment())
        try store.saveAPIKey("  nb-new  ")
        XCTAssertEqual(files.files[NebiusAuthStore.configPaths[0]], #"{"apiKey":"nb-new"}"#)
    }

    func testDeleteClearsAllPaths() throws {
        let files = FakeFiles([
            NebiusAuthStore.configPaths[0]: #"{"apiKey":"nb-primary"}"#,
            NebiusAuthStore.configPaths[1]: "nb-alt"
        ])
        let store = NebiusAuthStore(files: files, environment: FakeEnvironment())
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
            authStore: NebiusAuthStore(files: FakeFiles(files), environment: FakeEnvironment()),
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
}
