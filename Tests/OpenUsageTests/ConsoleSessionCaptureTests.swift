import XCTest
@testable import OpenUsage

final class ConsoleSessionCaptureTests: XCTestCase {
    func testParsesSingleQuotedCurlWithAllHeaders() {
        let blob = """
        curl 'https://tokenfactory.nebius.com/api-mfe/billing/gateway/root/customers/getBalance' \\
          -H 'accept: application/json' \\
          -H 'cookie: __Host-app_session=abc123; other=x' \\
          -H 'x-csrf-token: token128' \\
          -H 'x-tenant-id: aitenant-123' \\
          -X POST --compressed
        """

        let session = ConsoleSessionCapture.parse(blob)

        XCTAssertEqual(session?.cookieHeader, "__Host-app_session=abc123; other=x")
        XCTAssertEqual(session?.csrfToken, "token128")
        XCTAssertEqual(session?.tenantId, "aitenant-123")
    }

    func testParsesDoubleQuotedAndEqualsStyleFlags() {
        let blob = #"curl "https://console.typesafe.ai/api/billing/balance" --header="cookie: session=zzz" -H="x-csrf-token: tt""#

        let session = ConsoleSessionCapture.parse(blob)

        XCTAssertEqual(session?.cookieHeader, "session=zzz")
        XCTAssertEqual(session?.csrfToken, "tt")
    }

    func testCookieFlagJoinsWithCookieHeader() {
        let blob = "curl 'https://x' -H 'cookie: a=1' -b 'b=2'"

        let session = ConsoleSessionCapture.parse(blob)

        XCTAssertEqual(session?.cookieHeader, "a=1; b=2")
    }

    func testCurlWithoutCookiesReturnsNil() {
        XCTAssertNil(ConsoleSessionCapture.parse("curl 'https://x' -H 'accept: json'"))
    }

    func testBareCookieHeaderParsesWithoutCSRFOrTenant() {
        let session = ConsoleSessionCapture.parse("session=abc; session_id=def; organization_id=org_1")

        XCTAssertEqual(session?.cookieHeader, "session=abc; session_id=def; organization_id=org_1")
        XCTAssertNil(session?.csrfToken)
        XCTAssertNil(session?.tenantId)
    }

    func testBareCookieValueMayContainEqualsSigns() {
        let session = ConsoleSessionCapture.parse("session=abc==; theme=light")

        XCTAssertEqual(session?.cookieHeader, "session=abc==; theme=light")
    }

    func testGarbageReturnsNil() {
        XCTAssertNil(ConsoleSessionCapture.parse(""))
        XCTAssertNil(ConsoleSessionCapture.parse("   "))
        XCTAssertNil(ConsoleSessionCapture.parse("sk-random-api-key-without-equals-cookie-shape"))
        XCTAssertNil(ConsoleSessionCapture.parse("no-equals-or-structure"))
        XCTAssertNil(ConsoleSessionCapture.parse("segment-without-equals; other=1"))
    }

    func testCompleteRequiresCSRFAndTenantIndependently() {
        let partial = ConsoleSession(cookieHeader: "a=1", csrfToken: nil, tenantId: nil)
        XCTAssertTrue(partial.complete(requiringTenant: false, requiringCSRF: false))
        XCTAssertFalse(partial.complete(requiringTenant: true, requiringCSRF: false))
        XCTAssertFalse(partial.complete(requiringTenant: false, requiringCSRF: true))

        let full = ConsoleSession(cookieHeader: "a=1", csrfToken: "t", tenantId: "ten")
        XCTAssertTrue(full.complete(requiringTenant: true, requiringCSRF: true))
    }

    func testRealWorldChromeCopyShape() {
        // Chrome's "Copy as cURL" uses single quotes, backslash continuations, and extra flags.
        let blob = "curl 'https://console.typesafe.ai/api/billing/balance' \\\n  -H 'accept: */*' \\\n  -H 'accept-language: en-US,en;q=0.9' \\\n  -H 'cookie: session=realvalue; session_id=sid' \\\n  -H 'referer: https://console.typesafe.ai/home' \\\n  --compressed"

        let session = ConsoleSessionCapture.parse(blob)

        XCTAssertEqual(session?.cookieHeader, "session=realvalue; session_id=sid")
    }
}
