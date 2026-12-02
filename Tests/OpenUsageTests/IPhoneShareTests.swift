import Foundation
import XCTest
@testable import OpenUsage

@MainActor
final class IPhoneShareTests: XCTestCase {
    func testRequiresBearerBeforeRoutingAndOnlyServesExactLimitsPath() throws {
        let token = try IPhoneShareToken.generate()
        let state = LocalUsageAPI.State(
            enabledOrderedIDs: [], knownIDs: [], snapshots: [:],
            generatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        func respond(_ request: String, _ headers: String = "") -> LocalUsageAPI.Response {
            IPhoneLimitsServer.respond(head: "\(request) HTTP/1.1\r\n\(headers)", token: token) { state }
        }

        XCTAssertEqual(respond("GET /v1/limits").status, 401)
        XCTAssertEqual(respond("GET /v1/limits", "Authorization: Bearer wrong").status, 401)
        XCTAssertEqual(respond("GET /v1/usage").status, 401)
        let auth = "authorization: bearer \(token)"
        XCTAssertEqual(respond("GET /v1/limits", "\(auth)\r\n\(auth)").status, 401)
        for request in ["GET /v1/usage", "GET /v1/limits/codex", "POST /v1/limits", "OPTIONS /v1/limits"] {
            XCTAssertEqual(respond(request, auth).status, 404)
        }
        let loopback = LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: state)
        XCTAssertEqual(respond("GET /v1/limits", auth), loopback)
    }

    func testSettingStartsAndStopsListenerAndRotationInvalidatesOldToken() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "IPhoneShareTests.\(UUID().uuidString)"))
        var savedToken: String?
        let server = IPhoneLimitsServer(port: 0, advertise: false) {
            .init(enabledOrderedIDs: [], knownIDs: [], snapshots: [:])
        }
        let store = IPhoneShareStore(
            defaults: defaults, server: server,
            loadToken: { savedToken }, saveToken: { savedToken = $0 }, hostname: { "test-mac.local" }
        )
        defer { store.enabled = false }
        XCTAssertFalse(store.enabled)
        XCTAssertNil(server.boundPort)
        XCTAssertNil(savedToken)

        store.enabled = true
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while !store.isReady, store.error == nil, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(store.isReady, store.error ?? "Listener did not become ready")
        let port = try XCTUnwrap(server.boundPort)
        let first = try XCTUnwrap(savedToken)
        XCTAssertTrue(IPhoneShareToken.isValid(first))
        let pairing = try XCTUnwrap(URLComponents(url: XCTUnwrap(store.pairingURL), resolvingAgainstBaseURL: false))
        XCTAssertEqual(pairing.scheme, "openquota")
        XCTAssertEqual(pairing.host, "pair")
        XCTAssertEqual(pairing.queryItems, [
            URLQueryItem(name: "host", value: "test-mac.local"),
            URLQueryItem(name: "port", value: "6737"),
            URLQueryItem(name: "token", value: first)
        ])

        let firstStatus = try await request(port: port, token: first)
        XCTAssertEqual(firstStatus, 200)
        store.resetToken()
        let replacement = try XCTUnwrap(savedToken)
        XCTAssertNotEqual(first, replacement)
        let oldStatus = try await request(port: port, token: first)
        let newStatus = try await request(port: port, token: replacement)
        XCTAssertEqual(oldStatus, 401)
        XCTAssertEqual(newStatus, 200)

        store.enabled = false
        XCTAssertFalse(defaults.bool(forKey: IPhoneShareStore.settingKey))
        XCTAssertNil(server.boundPort)
        XCTAssertNil(store.token)
        do {
            _ = try await request(port: port, token: replacement)
            XCTFail("Listener still answered after sharing was turned off")
        } catch let error as URLError {
            XCTAssertTrue([.cannotConnectToHost, .networkConnectionLost].contains(error.code), "\(error)")
        }
    }

    private func request(port: UInt16, token: String) async throws -> Int {
        let url = try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/v1/limits"))
        var request = URLRequest(url: url, timeoutInterval: 2)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: request)
        return try XCTUnwrap(response as? HTTPURLResponse).statusCode
    }
}
