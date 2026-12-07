import XCTest
@testable import OpenUsage

final class TypeSafeAuthStoreTests: XCTestCase {
    func testLoadsConfigBeforeEnvironmentAndSkipsBlankValues() {
        let primary = TypeSafeAuthStore.configPaths[0]
        let alternate = TypeSafeAuthStore.configPaths[1]
        let cases: [(name: String, files: [String: String], environment: [String: String], expected: String)] = [
            ("saved override", [primary: #"{"apiKey":"ts-file"}"#], ["TYPESAFE_API_KEY": "ts-env"], "ts-file"),
            ("environment fallback", [:], ["TYPESAFE_API_KEY": "ts-env"], "ts-env"),
            ("jev environment fallback", [:], ["JEV_API_KEY": "jev-env"], "jev-env"),
            ("canonical env wins", [:], ["TYPESAFE_API_KEY": "ts-env", "JEV_API_KEY": "jev-env"], "ts-env"),
            ("legacy JSON key", [primary: #"{"api_key":"ts-json"}"#], [:], "ts-json"),
            ("trimmed plain text", [alternate: "  ts-plain\n"], [:], "ts-plain"),
            ("blank config", [primary: "   "], ["TYPESAFE_API_KEY": "ts-env"], "ts-env")
        ]

        for entry in cases {
            let store = TypeSafeAuthStore(files: FakeFiles(entry.files), environment: FakeEnvironment(entry.environment))
            XCTAssertEqual(store.loadAPIKey()?.apiKey, entry.expected, entry.name)
        }
    }

    func testReturnsNilWhenNoKeyAnywhere() {
        let store = TypeSafeAuthStore(files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertNil(store.loadAPIKey())
    }

    func testSaveAPIKeyWritesTrimmedJSONConfigFile() throws {
        let files = FakeFiles()
        let store = TypeSafeAuthStore(files: files, environment: FakeEnvironment())

        try store.saveAPIKey("  ts-new  ")

        XCTAssertEqual(files.files[TypeSafeAuthStore.configPaths[0]], #"{"apiKey":"ts-new"}"#)
        XCTAssertEqual(store.loadAPIKey()?.apiKey, "ts-new")
    }

    func testSaveAPIKeyRejectsEmptyKey() {
        let files = FakeFiles()
        let store = TypeSafeAuthStore(files: files, environment: FakeEnvironment())

        XCTAssertThrowsError(try store.saveAPIKey("   ")) { error in
            XCTAssertEqual(error as? TypeSafeAuthError, .missingKey)
        }
        XCTAssertNil(files.files[TypeSafeAuthStore.configPaths[0]])
    }

    func testSavedKeyOverridesEnvironment() throws {
        let files = FakeFiles()
        let store = TypeSafeAuthStore(files: files, environment: FakeEnvironment(["JEV_API_KEY": "jev-env"]))

        try store.saveAPIKey("ts-saved")

        XCTAssertEqual(store.loadAPIKey()?.apiKey, "ts-saved")
        XCTAssertEqual(store.keyStatus(), .overrideActive)
    }

    func testKeyStatusReportsAllFourStates() {
        let envKey = ["TYPESAFE_API_KEY": "ts-env"]
        let file = [TypeSafeAuthStore.configPaths[0]: #"{"apiKey":"ts-file"}"#]

        XCTAssertEqual(TypeSafeAuthStore(files: FakeFiles(), environment: FakeEnvironment()).keyStatus(), .notSet)
        XCTAssertEqual(TypeSafeAuthStore(files: FakeFiles(), environment: FakeEnvironment(envKey)).keyStatus(), .fromEnvironment)
        XCTAssertEqual(TypeSafeAuthStore(files: FakeFiles(file), environment: FakeEnvironment()).keyStatus(), .saved)
        XCTAssertEqual(TypeSafeAuthStore(files: FakeFiles(file), environment: FakeEnvironment(envKey)).keyStatus(), .overrideActive)
    }

    func testCurrentAPIKeyReturnsEffectiveKey() {
        let store = TypeSafeAuthStore(
            files: FakeFiles([TypeSafeAuthStore.configPaths[0]: #"{"apiKey":"ts-file"}"#]),
            environment: FakeEnvironment(["TYPESAFE_API_KEY": "ts-env"])
        )
        XCTAssertEqual(store.currentAPIKey(), "ts-file")
    }

    func testDeleteClearsAllPathsWithEnvironmentFallback() throws {
        let files = FakeFiles([
            TypeSafeAuthStore.configPaths[0]: #"{"apiKey":"ts-primary"}"#,
            TypeSafeAuthStore.configPaths[1]: "ts-alt"
        ])
        let store = TypeSafeAuthStore(files: files, environment: FakeEnvironment(["TYPESAFE_API_KEY": "ts-env"]))

        try store.deleteAPIKey()

        for path in TypeSafeAuthStore.configPaths { XCTAssertNil(files.files[path], path) }
        XCTAssertEqual(store.loadAPIKey()?.apiKey, "ts-env")
        XCTAssertEqual(store.keyStatus(), .fromEnvironment)
    }

    func testDeleteAPIKeyIsNoOpWhenFileMissing() {
        let store = TypeSafeAuthStore(files: FakeFiles(), environment: FakeEnvironment())
        XCTAssertNoThrow(try store.deleteAPIKey())
        XCTAssertEqual(store.keyStatus(), .notSet)
    }
}

final class TypeSafeUsageMapperTests: XCTestCase {
    func testMapsMultipleModelsFromModelMetadataList() throws {
        let lines = try XCTUnwrap(TypeSafeUsageMapper.lines(from: typesafeBody(#"""
        {
          "models": [
            {
              "name": "jev-latest",
              "description": "General-purpose system one model.",
              "release_date": "2026-09-15"
            },
            {
              "name": "jev-fast",
              "description": "Fast system one model.",
              "release_date": "2026-09-15"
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
        let lines = try XCTUnwrap(TypeSafeUsageMapper.lines(from: typesafeBody(#"""
        {
          "models": [
            {
              "name": "jev-latest",
              "description": "General-purpose system one model.",
              "release_date": "2026-09-15"
            }
          ]
        }
        """#)))

        let models = try XCTUnwrap(modelCount(lines))
        XCTAssertEqual(models.number, 1)
        XCTAssertEqual(models.label, "model")
    }

    func testEmptyListIsARealZero() throws {
        let lines = try XCTUnwrap(TypeSafeUsageMapper.lines(from: typesafeBody(#"""
        { "models": [] }
        """#)))

        let models = try XCTUnwrap(modelCount(lines))
        XCTAssertEqual(models.number, 0)
        XCTAssertEqual(models.label, "models")
    }

    func testEntriesWithoutNonEmptyNameDoNotCount() throws {
        let lines = try XCTUnwrap(TypeSafeUsageMapper.lines(from: typesafeBody(#"""
        {
          "models": [
            { "name": "", "description": "blank" },
            { "description": "missing name" },
            { "name": "jev-latest", "description": "General-purpose system one model." }
          ]
        }
        """#)))

        XCTAssertEqual(modelCount(lines)?.number, 1)
    }

    func testMalformedPayloadReturnsNil() {
        XCTAssertNil(TypeSafeUsageMapper.lines(from: typesafeBody(#"{ }"#)))
        XCTAssertNil(TypeSafeUsageMapper.lines(from: typesafeBody(#"{ "models": {} }"#)))
        XCTAssertNil(TypeSafeUsageMapper.lines(from: Data("not json".utf8)))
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
final class TypeSafeProviderTests: XCTestCase {
    func testRefreshMapsModelsAndStatus() async throws {
        let provider = TypeSafeProvider(
            authStore: makeAuthStore(key: "ts-test"),
            usageClient: TypeSafeUsageClient(http: RoutingHTTPClient { request in
                XCTAssertEqual(request.method, "GET")
                XCTAssertEqual(request.url.absoluteString, TypeSafeUsageClient.modelsURL)
                XCTAssertEqual(request.headers["Authorization"], "Bearer ts-test")
                XCTAssertEqual(request.headers["Accept"], "application/json")
                return typesafeJSONResponse(#"""
                {
                  "models": [
                    {
                      "name": "jev-latest",
                      "description": "General-purpose system one model.",
                      "release_date": "2026-09-15"
                    },
                    {
                      "name": "jev-fast",
                      "description": "Fast system one model.",
                      "release_date": "2026-09-15"
                    }
                  ]
                }
                """#)
            }),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        let snapshot = await provider.refresh()

        XCTAssertNil(snapshot.errorCategory)
        XCTAssertFalse(snapshot.lines.contains { $0.isError })
        XCTAssertEqual(typesafeCountValue(snapshot.lines), 2)
        XCTAssertEqual(typesafeStatusText(snapshot.lines), "Connected")
    }

    func testRefreshOnAuthFailureReportsInvalidKey() async {
        for status in [401, 403] {
            let provider = TypeSafeProvider(
                authStore: makeAuthStore(key: "ts-bad"),
                usageClient: TypeSafeUsageClient(http: RoutingHTTPClient { _ in
                    HTTPResponse(statusCode: status, headers: [:], body: Data("{}".utf8))
                })
            )

            let snapshot = await provider.refresh()

            XCTAssertEqual(snapshot.errorCategory, .authInvalid, "HTTP \(status)")
        }
    }

    func testRefreshOnServerFailureReportsHTTPError() async {
        let provider = TypeSafeProvider(
            authStore: makeAuthStore(key: "ts-test"),
            usageClient: TypeSafeUsageClient(http: RoutingHTTPClient { _ in
                HTTPResponse(statusCode: 500, headers: [:], body: Data("{}".utf8))
            })
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.errorCategory, .http5xx)
    }

    func testRefreshOnTransportFailureReportsConnectionFailed() async {
        let provider = TypeSafeProvider(
            authStore: makeAuthStore(key: "ts-test"),
            usageClient: TypeSafeUsageClient(http: RoutingHTTPClient { _ in
                throw URLError(.notConnectedToInternet)
            })
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.errorCategory, .network)
    }

    func testRefreshOnMalformedPayloadReportsInvalidResponse() async {
        let provider = TypeSafeProvider(
            authStore: makeAuthStore(key: "ts-test"),
            usageClient: TypeSafeUsageClient(http: RoutingHTTPClient { _ in
                typesafeJSONResponse(#"{ }"#)
            })
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.errorCategory, .decoding)
    }

    func testRefreshWithoutKeyReportsNotLoggedIn() async {
        let provider = TypeSafeProvider(
            authStore: TypeSafeAuthStore(files: FakeFiles(), environment: FakeEnvironment()),
            usageClient: TypeSafeUsageClient(http: RoutingHTTPClient { _ in
                XCTFail("should not hit the network without a key")
                return typesafeJSONResponse(#"{ "models": [] }"#)
            })
        )

        let snapshot = await provider.refresh()

        XCTAssertEqual(snapshot.lines.first?.label, "Error")
        XCTAssertEqual(snapshot.errorCategory, .notLoggedIn)
    }

    func testHasLocalCredentialsReflectsAvailableKey() async {
        let withKey = TypeSafeProvider(
            authStore: makeAuthStore(key: "ts-test"),
            usageClient: TypeSafeUsageClient(http: RoutingHTTPClient { _ in typesafeJSONResponse(#"{ "models": [] }"#) })
        )
        let withoutKey = TypeSafeProvider(
            authStore: TypeSafeAuthStore(files: FakeFiles(), environment: FakeEnvironment()),
            usageClient: TypeSafeUsageClient(http: RoutingHTTPClient { _ in typesafeJSONResponse(#"{ "models": [] }"#) })
        )

        let withKeyHasCredentials = await withKey.hasLocalCredentials()
        let withoutKeyHasCredentials = await withoutKey.hasLocalCredentials()
        XCTAssertTrue(withKeyHasCredentials)
        XCTAssertFalse(withoutKeyHasCredentials)
    }

    func testProviderAPIKeyManagingDelegatesToAuthStore() throws {
        let files = FakeFiles()
        let provider = TypeSafeProvider(
            authStore: TypeSafeAuthStore(files: files, environment: FakeEnvironment(["TYPESAFE_API_KEY": "ts-env"])),
            usageClient: TypeSafeUsageClient(http: RoutingHTTPClient { _ in typesafeJSONResponse(#"{ "models": [] }"#) })
        )

        XCTAssertEqual(provider.apiKeyStatus, .fromEnvironment)
        XCTAssertEqual(provider.currentAPIKey(), "ts-env")

        try provider.saveAPIKey("ts-saved")
        XCTAssertEqual(provider.apiKeyStatus, .overrideActive)
        XCTAssertEqual(provider.currentAPIKey(), "ts-saved")

        try provider.deleteAPIKey()
        XCTAssertEqual(provider.apiKeyStatus, .fromEnvironment)
    }

    private func makeAuthStore(key: String) -> TypeSafeAuthStore {
        TypeSafeAuthStore(files: FakeFiles(), environment: FakeEnvironment(["TYPESAFE_API_KEY": key]))
    }
}

final class TypeSafeLayoutTests: XCTestCase {
    func testDefaultLayoutEnablesMetricsWithoutPinningThem() {
        for id in ["typesafe.models", "typesafe.status"] {
            XCTAssertTrue(DefaultLayout.metricIDs.contains(id), "\(id) should be enabled by default")
            XCTAssertFalse(DefaultLayout.pinnedMetricIDs.contains(id), "\(id) should stay unpinned by default")
        }
        XCTAssertFalse(DefaultLayout.expandedMetricIDs.contains("typesafe.models"))
        XCTAssertTrue(DefaultLayout.expandedMetricIDs.contains("typesafe.status"))
    }
}

private func typesafeBody(_ text: String) -> Data {
    Data(text.utf8)
}

private func typesafeCountValue(_ lines: [MetricLine]) -> Double? {
    lines.compactMap { line -> Double? in
        guard case .values(_, let values, _, _, _, _) = line else { return nil }
        return values.first?.number
    }.first
}

private func typesafeStatusText(_ lines: [MetricLine]) -> String? {
    lines.compactMap { line -> String? in
        guard case .badge(_, let text, _, _) = line else { return nil }
        return text
    }.first
}

private func typesafeJSONResponse(_ text: String) -> HTTPResponse {
    HTTPResponse(statusCode: 200, headers: [:], body: typesafeBody(text))
}
