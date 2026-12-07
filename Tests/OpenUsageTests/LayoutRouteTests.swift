import XCTest
@testable import OpenUsage
import OpenQuotaCore

/// Drives the real listener: the layout half of `/v1/limits` over a socket, and the token-protected
/// `PUT /v1/layout` including its body handling, revision guard and refusal codes.
@MainActor
final class LayoutRouteTests: XCTestCase {
    private func layout(revision: Int, providerOrder: [String] = ["claude", "codex"]) -> LimitsLayout {
        LimitsLayout(
            revision: revision,
            settings: .init(meterStyle: "remaining", resetDisplay: "relative", alwaysShowPacing: false),
            providers: providerOrder.map { id in
                LimitsLayout.Provider(
                    id: id, displayName: id.capitalized, enabled: true, expanded: false,
                    rows: [
                        .init(id: "\(id).session", title: "Session", placement: .always, pinned: false,
                              kind: .meter, fill: 0.42, severity: "normal",
                              headline: "58% left", trailing: "Resets in 3d")
                    ]
                )
            }
        )
    }

    func testLayoutIsServedAndAWriteIsAppliedOverTheWire() async throws {
        let token = try IPhoneShareToken.generate()
        let current = layout(revision: 7)
        let applied = expectation(description: "write applied")
        let server = IPhoneLimitsServer(
            port: 0, advertise: false,
            state: {
                .init(enabledOrderedIDs: ["claude", "codex"], knownIDs: ["claude", "codex"],
                      snapshots: [:], layout: current)
            },
            applyLayout: { write in
                guard write.revision == current.revision else {
                    return LocalUsageAPI.layoutError(409, "stale_revision")
                }
                applied.fulfill()
                var next = write
                next.revision = write.revision + 1
                return LocalUsageAPI.layoutResponse(next)
            }
        )
        defer { server.stop() }
        let ready = expectation(description: "Listener ready")
        server.start(token: token) { state in
            if case .failed(let error) = state { XCTFail(error.localizedDescription) }
            ready.fulfill()
        }
        await fulfillment(of: [ready], timeout: 3)
        let port = try XCTUnwrap(server.boundPort)

        let served = try await send(port: port, method: "GET", path: "/v1/limits", token: token, body: nil)
        XCTAssertEqual(served.status, 200)
        let snapshot = try LimitsSnapshot.decode(from: served.body)
        XCTAssertEqual(snapshot.layout?.revision, 7)
        XCTAssertEqual(snapshot.layout?.providers.first?.rows.first?.headline, "58% left")

        var write = current
        write.providers.reverse()
        let writeBody = try JSONEncoder().encode(write)
        let reply = try await send(port: port, method: "PUT", path: "/v1/layout", token: token, body: writeBody)
        await fulfillment(of: [applied], timeout: 3)
        XCTAssertEqual(reply.status, 200)
        let updated = try JSONDecoder().decode(LimitsLayout.self, from: reply.body)
        XCTAssertEqual(updated.revision, 8)
        XCTAssertEqual(updated.providers.map(\.id), ["codex", "claude"])

        write.revision = 3
        let stale = try await send(
            port: port, method: "PUT", path: "/v1/layout", token: token,
            body: try JSONEncoder().encode(write)
        )
        XCTAssertEqual(stale.status, 409)
        XCTAssertEqual(String(decoding: stale.body, as: UTF8.self), #"{"error":"stale_revision"}"#)

        let garbage = try await send(
            port: port, method: "PUT", path: "/v1/layout", token: token, body: Data("not json".utf8)
        )
        XCTAssertEqual(garbage.status, 400)

        let unauthorized = try await send(
            port: port, method: "PUT", path: "/v1/layout", token: "wrong", body: writeBody
        )
        XCTAssertEqual(unauthorized.status, 401)
    }

    private struct Reply {
        var status: Int
        var body: Data
    }

    private func send(port: UInt16, method: String, path: String, token: String, body: Data?) async throws -> Reply {
        var request = URLRequest(url: try XCTUnwrap(URL(string: "http://127.0.0.1:\(port)\(path)")))
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(String(body.count), forHTTPHeaderField: "Content-Length")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        return Reply(status: http.statusCode, body: data)
    }
}
