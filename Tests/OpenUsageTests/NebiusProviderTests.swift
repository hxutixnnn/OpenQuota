import XCTest
@testable import OpenUsage

final class NebiusAuthStoreTests: XCTestCase {
    func testLoadsConfigBeforeEnvironmentAndSkipsBlankValues() {
        let primary = NebiusAuthStore.configPaths[0]
        let alternate = NebiusAuthStore.configPaths[1]
        let cases: [(name: String, files: [String: String], environment: [String: String], expected: String)] = [
            ("saved override", [primary: #"{"apiKey":"nb-file"}"#], ["NEBIUS_API_KEY": "nb-env"], "nb-file"),
            ("environment fallback", [:], ["NEBIUS_API_KEY": "nb-env"], "nb-env"),
            ("legacy JSON key", [primary: #"{"api_key":"nb-json"}"#], [:], "nb-json"),
            ("trimmed plain text", [alternate: "  nb-plain\n"], [:], "nb-plain"),
            ("blank config", [primary: "   "], ["NEBIUS_API_KEY": "nb-env"], "nb-env")
        ]

        for entry in cases {
            let store = NebiusAuthStore(files: FakeFiles(entry.files), environment: FakeEnvironment(entry.environment))
            XCTAssertEqual(store.loadAPIKey()?.apiKey, entry.expected, entry.name)
        }
    }

    func testReturnsNilWhenNoKeyAnywhere() {
        let store = NebiusAuthStore(files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertNil(store.loadAPIKey())
    }

    func testSaveAPIKeyWritesTrimmedJSONConfigFile() throws {
        let files = FakeFiles()
        let store = NebiusAuthStore(files: files, environment: FakeEnvironment())

        try store.saveAPIKey("  nb-new  ")

        XCTAssertEqual(files.files[NebiusAuthStore.configPaths[0]], #"{"apiKey":"nb-new"}"#)
        XCTAssertEqual(store.loadAPIKey()?.apiKey, "nb-new")
    }

    func testSaveAPIKeyRejectsEmptyKey() {
        let files = FakeFiles()
        let store = NebiusAuthStore(files: files, environment: FakeEnvironment())

        XCTAssertThrowsError(try store.saveAPIKey("   ")) { error in
            XCTAssertEqual(error as? NebiusAuthError, .missingKey)
        }
        XCTAssertNil(files.files[NebiusAuthStore.configPaths[0]])
    }

    func testSavedKeyOverridesEnvironment() throws {
        let files = FakeFiles()
        let store = NebiusAuthStore(files: files, environment: FakeEnvironment(["NEBIUS_API_KEY": "nb-env"]))

        try store.saveAPIKey("nb-saved")

        XCTAssertEqual(store.loadAPIKey()?.apiKey, "nb-saved")
        XCTAssertEqual(store.keyStatus(), .overrideActive)
    }

    func testKeyStatusReportsAllFourStates() {
        let envKey = ["NEBIUS_API_KEY": "nb-env"]
        let file = [NebiusAuthStore.configPaths[0]: #"{"apiKey":"nb-file"}"#]

        XCTAssertEqual(NebiusAuthStore(files: FakeFiles(), environment: FakeEnvironment()).keyStatus(), .notSet)
        XCTAssertEqual(NebiusAuthStore(files: FakeFiles(), environment: FakeEnvironment(envKey)).keyStatus(), .fromEnvironment)
        XCTAssertEqual(NebiusAuthStore(files: FakeFiles(file), environment: FakeEnvironment()).keyStatus(), .saved)
        XCTAssertEqual(NebiusAuthStore(files: FakeFiles(file), environment: FakeEnvironment(envKey)).keyStatus(), .overrideActive)
    }

    func testCurrentAPIKeyReturnsEffectiveKey() {
        let store = NebiusAuthStore(
            files: FakeFiles([NebiusAuthStore.configPaths[0]: #"{"apiKey":"nb-file"}"#]),
            environment: FakeEnvironment(["NEBIUS_API_KEY": "nb-env"])
        )
        XCTAssertEqual(store.currentAPIKey(), "nb-file")
    }

    func testDeleteClearsAllPathsWithEnvironmentFallback() throws {
        let files = FakeFiles([
            NebiusAuthStore.configPaths[0]: #"{"apiKey":"nb-primary"}"#,
            NebiusAuthStore.configPaths[1]: "nb-alt"
        ])
        let store = NebiusAuthStore(files: files, environment: FakeEnvironment(["NEBIUS_API_KEY": "nb-env"]))

        try store.deleteAPIKey()

        for path in NebiusAuthStore.configPaths { XCTAssertNil(files.files[path], path) }
        XCTAssertEqual(store.loadAPIKey()?.apiKey, "nb-env")
        XCTAssertEqual(store.keyStatus(), .fromEnvironment)
    }

    func testDeleteAPIKeyIsNoOpWhenFileMissing() {
        let store = NebiusAuthStore(files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertNoThrow(try store.deleteAPIKey())
        XCTAssertEqual(store.keyStatus(), .notSet)
    }
}

final class NebiusUsageMapperTests: XCTestCase {
    func testMapsMultipleModelsFromListModelResponse() throws {
        let lines = try XCTUnwrap(NebiusUsageMapper.lines(from: nebiusBody(#"""
        {
          "object": "list",
          "data": [
            {
              "id": "meta-llama/Llama-3.3-70B-Instruct",
              "created": 1717511223,
              "object": "model",
              "owned_by": "system"
            },
            {
              "id": "Qwen/Qwen3-235B-A22B",
              "created": 1717511224,
              "object": "model",
              "owned_by": "system"
            }
          ]
        }
        """#)))

        let models = try XCTUnwrap(modelCount(lines))
        XCTAssertEqual(models.number, 2)
        XCTAssertEqual(models.label, "models")
        XCTAssertEqual(badgeText(lines), "Connected")
    }

    func testSingleModelUsesSingularUnit() throws {
        let lines = try XCTUnwrap(NebiusUsageMapper.lines(from: nebiusBody(#"""
        {
          "object": "list",
          "data": [
            {
              "id": "meta-llama/Llama-3.3-70B-Instruct",
              "created": 1717511223,
              "object": "model",
              "owned_by": "system"
            }
          ]
        }
        """#)))

        let models = try XCTUnwrap(modelCount(lines))
        XCTAssertEqual(models.number, 1)
        XCTAssertEqual(models.label, "model")
    }

    func testEmptyListIsARealZero() throws {
        let lines = try XCTUnwrap(NebiusUsageMapper.lines(from: nebiusBody(#"""
        { "object": "list", "data": [] }
        """#)))

        let models = try XCTUnwrap(modelCount(lines))
        XCTAssertEqual(models.number, 0)
        XCTAssertEqual(models.label, "models")
    }

    func testEntriesWithoutNonEmptyIDDoNotCount() throws {
        let lines = try XCTUnwrap(NebiusUsageMapper.lines(from: nebiusBody(#"""
        {
          "object": "list",
          "data": [
            { "id": "", "object": "model" },
            { "object": "model" },
            { "id": "meta-llama/Llama-3.3-70B-Instruct", "object": "model" }
          ]
        }
        """#)))

        XCTAssertEqual(modelCount(lines)?.number, 1)
    }

    func testMalformedPayloadReturnsNil() {
        XCTAssertNil(NebiusUsageMapper.lines(from: nebiusBody(#"{ "object": "list" }"#)))
        XCTAssertNil(NebiusUsageMapper.lines(from: nebiusBody(#"{ "object": "list", "data": {} }"#)))
        XCTAssertNil(NebiusUsageMapper.lines(from: Data("not json".utf8)))
    }

    private func modelCount(_ lines: [MetricLine]) -> MetricValue? {
        guard case .values(_, let values, _, _, _, _) = lines.first(where: { $0.label == "Models" }) else {
            return nil
        }
        return values.first { $0.kind == .count }
    }

    private func badgeText(_ lines: [MetricLine]) -> String? {
        guard case .badge(_, let text, _, _) = lines.first(where: { $0.label == "API Status" }) else {
            return nil
        }
        return text
    }
}

@MainActor
final class NebiusProviderTests: XCTestCase {
    func testRefreshMapsModelsAndStatus() async throws {
        let provider = NebiusProvider(
            authStore: makeAuthStore(key: "nb-test"),
            usageClient: NebiusUsageClient(http: RoutingHTTPClient { request in
                XCTAssertEqual(request.method, "GET")
                XCTAssertEqual(request.url.absoluteString, NebiusUsageClient.modelsURL)
                XCTAssertEqual(request.headers["Authorization"], "Bearer nb-test")
                XCTAssertEqual(request.headers["Accept"], "application/json")
                return nebiusJSONResponse(#"""
                {
                  "object": "list",
                  "data": [
                    { "id": "meta-llama/Llama-3.3-70B-Instruct", "object": "model" },
                    { "id": "Qwen/Qwen3-235B-A22B", "object": "model" }
                  ]
                }
                """#)
            }),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        let snapshot = await provider.refresh()

        XCTAssertNil(snapshot.errorCategory)
        XCTAssertFalse(snapshot.lines.contains { $0.isError })
        XCTAssertEqual(nebiusCountValue(snapshot.lines), 2)
        XCTAssertEqual(nebiusStatusText(snapshot.lines), "Connected")
    }

    func testRefreshOnAuthFailureReportsInvalidKey() async {
        for status in [401, 403] {
            let provider = NebiusProvider(
                authStore: makeAuthStore(key: "nb-bad"),
                usageClient: NebiusUsageClient(http: RoutingHTTPClient { _ in
                    HTTPResponse(statusCode: status, headers: [:], body: Data("{}".utf8))
                })
            )

            let snapshot = await provider.refresh()

            XCTAssertEqual(snapshot.errorCategory, .authInvalid, "HTTP \(status)")
        }
    }

    func testRefreshOnServerFailureReportsHTTPError() async {
        let provider = NebiusProvider(
            authStore: makeAuthStore(key: "nb-test"),
            usageClient: NebiusUsageClient(http: RoutingHTTPClient { _ in
                HTTPResponse(statusCode: 500, headers: [:], body: Data("{}".utf8))
            })
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.errorCategory, .http5xx)
    }

    func testRefreshOnTransportFailureReportsConnectionFailed() async {
        let provider = NebiusProvider(
            authStore: makeAuthStore(key: "nb-test"),
            usageClient: NebiusUsageClient(http: RoutingHTTPClient { _ in
                throw URLError(.notConnectedToInternet)
            })
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.errorCategory, .network)
    }

    func testRefreshOnMalformedPayloadReportsInvalidResponse() async {
        let provider = NebiusProvider(
            authStore: makeAuthStore(key: "nb-test"),
            usageClient: NebiusUsageClient(http: RoutingHTTPClient { _ in
                nebiusJSONResponse(#"{ "object": "list" }"#)
            })
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.errorCategory, .decoding)
    }

    func testRefreshWithoutKeyReportsNotLoggedIn() async {
        let provider = NebiusProvider(
            authStore: NebiusAuthStore(files: FakeFiles(), environment: FakeEnvironment()),
            usageClient: NebiusUsageClient(http: RoutingHTTPClient { _ in
                XCTFail("should not hit the network without a key")
                return nebiusJSONResponse(#"{ "object": "list", "data": [] }"#)
            })
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.lines.first?.label, "Error")
        XCTAssertEqual(snapshot.errorCategory, .notLoggedIn)
    }

    func testHasLocalCredentialsReflectsAvailableKey() async {
        let withKey = NebiusProvider(
            authStore: makeAuthStore(key: "nb-test"),
            usageClient: NebiusUsageClient(http: RoutingHTTPClient { _ in nebiusJSONResponse(#"{ "data": [] }"#) })
        )
        let withoutKey = NebiusProvider(
            authStore: NebiusAuthStore(files: FakeFiles(), environment: FakeEnvironment()),
            usageClient: NebiusUsageClient(http: RoutingHTTPClient { _ in nebiusJSONResponse(#"{ "data": [] }"#) })
        )

        let withKeyHasCredentials = await withKey.hasLocalCredentials()
        let withoutKeyHasCredentials = await withoutKey.hasLocalCredentials()
        XCTAssertTrue(withKeyHasCredentials)
        XCTAssertFalse(withoutKeyHasCredentials)
    }

    func testProviderAPIKeyManagingDelegatesToAuthStore() throws {
        let files = FakeFiles()
        let provider = NebiusProvider(
            authStore: NebiusAuthStore(files: files, environment: FakeEnvironment(["NEBIUS_API_KEY": "nb-env"])),
            usageClient: NebiusUsageClient(http: RoutingHTTPClient { _ in nebiusJSONResponse(#"{ "data": [] }"#) })
        )

        XCTAssertEqual(provider.apiKeyStatus, .fromEnvironment)
        XCTAssertEqual(provider.currentAPIKey(), "nb-env")

        try provider.saveAPIKey("nb-saved")
        XCTAssertEqual(provider.apiKeyStatus, .overrideActive)
        XCTAssertEqual(provider.currentAPIKey(), "nb-saved")

        try provider.deleteAPIKey()
        XCTAssertEqual(provider.apiKeyStatus, .fromEnvironment)
    }

    private func makeAuthStore(key: String) -> NebiusAuthStore {
        NebiusAuthStore(files: FakeFiles(), environment: FakeEnvironment(["NEBIUS_API_KEY": key]))
    }
}

final class NebiusLayoutTests: XCTestCase {
    func testDefaultLayoutEnablesMetricsWithoutPinningThem() {
        for id in ["nebius.models", "nebius.status"] {
            XCTAssertTrue(DefaultLayout.metricIDs.contains(id), "\(id) should be enabled by default")
            XCTAssertFalse(DefaultLayout.pinnedMetricIDs.contains(id), "\(id) should stay unpinned by default")
        }
        XCTAssertFalse(DefaultLayout.expandedMetricIDs.contains("nebius.models"))
        XCTAssertTrue(DefaultLayout.expandedMetricIDs.contains("nebius.status"))
    }
}

private func nebiusBody(_ text: String) -> Data {
    Data(text.utf8)
}

private func nebiusCountValue(_ lines: [MetricLine]) -> Double? {
    lines.compactMap { line -> Double? in
        guard case .values(_, let values, _, _, _, _) = line else { return nil }
        return values.first?.number
    }.first
}

private func nebiusStatusText(_ lines: [MetricLine]) -> String? {
    lines.compactMap { line -> String? in
        guard case .badge(_, let text, _, _) = line else { return nil }
        return text
    }.first
}

private func nebiusJSONResponse(_ text: String) -> HTTPResponse {
    HTTPResponse(statusCode: 200, headers: [:], body: nebiusBody(text))
}
