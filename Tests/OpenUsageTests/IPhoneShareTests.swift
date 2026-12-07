import Darwin
import Foundation
import XCTest
@testable import OpenUsage

@MainActor
final class IPhoneShareTests: XCTestCase {
    func testTailscaleIPv4Range() {
        for address in ["100.64.0.0", "100.81.220.45", "100.127.255.255"] {
            XCTAssertTrue(IPhoneShareToken.isTailscaleIPv4(inet_addr(address)), address)
        }
        for address in ["99.64.0.0", "100.63.255.255", "100.128.0.0", "101.64.0.0", "192.168.1.1"] {
            XCTAssertFalse(IPhoneShareToken.isTailscaleIPv4(inet_addr(address)), address)
        }
    }

    func testPairingURLIncludesOnlyNonemptyRemoteHost() {
        XCTAssertEqual(
            IPhoneShareToken.pairingURL(host: "test-mac.local", remoteHost: "100.81.220.45", token: "test")?.absoluteString,
            "openquota://pair?host=test-mac.local&port=6737&token=test&remote=100.81.220.45"
        )
        for remoteHost in [nil, ""] {
            XCTAssertEqual(
                IPhoneShareToken.pairingURL(host: "test-mac.local", remoteHost: remoteHost, token: "test")?.absoluteString,
                "openquota://pair?host=test-mac.local&port=6737&token=test"
            )
        }
    }

    func testRequiresBearerBeforeRoutingAndOnlyServesExactLimitsPath() throws {
        let token = try IPhoneShareToken.generate()
        let state = LocalUsageAPI.State(
            enabledOrderedIDs: [], knownIDs: [], snapshots: [:],
            generatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        func respond(_ request: String, _ headers: String = "") -> LocalUsageAPI.Response {
            IPhoneLimitsServer.respond(
                head: "\(request) HTTP/1.1\r\n\(headers)",
                body: Data(),
                token: token,
                state: { state },
                applyLayout: { _ in .init(status: 422, body: nil) }
            )
        }

        XCTAssertEqual(respond("GET /v1/limits").status, 401)
        XCTAssertEqual(respond("GET /v1/limits", "Authorization: Bearer wrong").status, 401)
        XCTAssertEqual(respond("GET /v1/usage").status, 401)
        let auth = "authorization: bearer \(token)"
        XCTAssertEqual(respond("GET /v1/limits", "\(auth)\r\n\(auth)").status, 401)
        for request in ["GET /v1/usage", "GET /v1/limits/codex", "POST /v1/limits", "OPTIONS /v1/limits"] {
            XCTAssertEqual(respond(request, auth).status, 404)
        }
        // The one write route exists only behind the token, and an empty body is a bad request.
        XCTAssertEqual(respond("PUT /v1/layout").status, 401)
        XCTAssertEqual(respond("PUT /v1/layout", auth).status, 400)
        let loopback = LocalUsageAPI.respond(method: "GET", path: "/v1/limits", state: state)
        XCTAssertEqual(respond("GET /v1/limits", auth), loopback)
    }

    func testListenerAcceptsRequestsOnBothIPFamilies() async throws {
        let token = try IPhoneShareToken.generate()
        let server = IPhoneLimitsServer(
            port: 0, advertise: false,
            state: { .init(enabledOrderedIDs: [], knownIDs: [], snapshots: [:]) },
            applyLayout: { _ in .init(status: 422, body: nil) }
        )
        defer { server.stop() }
        let ready = expectation(description: "Listener ready")
        server.start(token: token) { state in
            if case .failed(let error) = state { XCTFail(error.localizedDescription) }
            ready.fulfill()
        }
        await fulfillment(of: [ready], timeout: 3)
        let port = try XCTUnwrap(server.boundPort)

        for host in ["127.0.0.1", "[::1]"] + [IPhoneShareToken.tailscaleIPv4()].compactMap({ $0 }) {
            let unauthorized = try await request(host: host, port: port, token: nil)
            let authorized = try await request(host: host, port: port, token: token)
            XCTAssertEqual(unauthorized, 401, host)
            XCTAssertEqual(authorized, 200, host)
        }
    }

    func testSettingStartsAndStopsListenerAndRotationInvalidatesOldToken() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "IPhoneShareTests.\(UUID().uuidString)"))
        var savedToken: String?
        var remoteHost: String? = "100.81.220.45"
        let server = IPhoneLimitsServer(
            port: 0, advertise: false,
            state: { .init(enabledOrderedIDs: [], knownIDs: [], snapshots: [:]) },
            applyLayout: { _ in .init(status: 422, body: nil) }
        )
        let store = IPhoneShareStore(
            defaults: defaults, server: server,
            loadToken: { savedToken }, saveToken: { savedToken = $0 }, hostname: { "test-mac.local" },
            remoteHost: { remoteHost }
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
        XCTAssertEqual(store.remoteHost, "100.81.220.45")
        XCTAssertEqual(pairing.queryItems, [
            URLQueryItem(name: "host", value: "test-mac.local"),
            URLQueryItem(name: "port", value: "6737"),
            URLQueryItem(name: "token", value: first),
            URLQueryItem(name: "remote", value: "100.81.220.45")
        ])
        remoteHost = nil
        store.refreshPairingDetails()
        XCTAssertNil(store.remoteHost)
        XCTAssertEqual(store.pairingURL, IPhoneShareToken.pairingURL(host: "test-mac.local", token: first))
        remoteHost = "100.81.220.45"

        let firstStatus = try await request(port: port, token: first)
        XCTAssertEqual(firstStatus, 200)
        store.resetToken()
        let replacement = try XCTUnwrap(savedToken)
        XCTAssertNotEqual(first, replacement)
        XCTAssertEqual(store.remoteHost, remoteHost)
        let oldStatus = try await request(port: port, token: first)
        let newStatus = try await request(port: port, token: replacement)
        XCTAssertEqual(oldStatus, 401)
        XCTAssertEqual(newStatus, 200)

        store.enabled = false
        XCTAssertFalse(defaults.bool(forKey: IPhoneShareStore.settingKey))
        XCTAssertNil(server.boundPort)
        XCTAssertNil(store.token)
        XCTAssertNil(store.remoteHost)
        do {
            _ = try await request(port: port, token: replacement)
            XCTFail("Listener still answered after sharing was turned off")
        } catch let error as URLError {
            XCTAssertTrue([.cannotConnectToHost, .networkConnectionLost].contains(error.code), "\(error)")
        }
    }

    private func request(host: String = "127.0.0.1", port: UInt16, token: String?) async throws -> Int {
        let url = try XCTUnwrap(URL(string: "http://\(host):\(port)/v1/limits"))
        // Local connects answer in milliseconds; the ceiling only guards a stalled interface under load.
        var request = URLRequest(url: url, timeoutInterval: 5)
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (_, response) = try await URLSession.shared.data(for: request)
        return try XCTUnwrap(response as? HTTPURLResponse).statusCode
    }
}
