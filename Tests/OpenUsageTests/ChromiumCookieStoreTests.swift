import CommonCrypto
import CryptoKit
import XCTest
@testable import OpenUsage

final class FakeChromiumKeyReader: ChromiumSafeStorageKeyReading, @unchecked Sendable {
    var password: String?
    var requiresInteraction = false
    private(set) var calls: [(service: String, account: String, interaction: Bool)] = []

    init(password: String?) { self.password = password }

    func readPassword(service: String, account: String, allowInteraction: Bool) throws -> String? {
        calls.append((service, account, allowInteraction))
        if requiresInteraction, !allowInteraction { throw ChromiumCookiesError.permissionRequired }
        if password == nil { throw ChromiumCookiesError.permissionRequired }
        return password
    }
}

final class FakeChromiumSQLite: SQLiteAccessing, @unchecked Sendable {
    var handler: (String, String) -> String?

    init(handler: @escaping (String, String) -> String?) { self.handler = handler }

    func queryValue(path: String, sql: String) throws -> String? { handler(path, sql) }
    func execute(path: String, sql: String) throws {}
}

final class ChromiumCookieStoreTests: XCTestCase {
    private let password = "test-safe-storage-password"

    /// Encrypts exactly the way Chromium does: v10 prefix, AES-128-CBC, IV of 16 spaces, the
    /// plaintext optionally prefixed with SHA256(host) as newer builds do.
    private func encrypt(_ plaintext: Data, key: Data) throws -> Data {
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
        XCTAssertEqual(status, CCCryptorStatus(kCCSuccess))
        output.count = outputLength
        return Data("v10".utf8) + output
    }

    private func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    private func rowsJSON(_ rows: [[String]]) -> String {
        let data = try! JSONSerialization.data(withJSONObject: rows)
        return String(data: data, encoding: .utf8)!
    }

    func testCookieHostMatching() {
        XCTAssertTrue(ChromiumCookieStore.cookie(host: "tokenfactory.nebius.com", matchesRequestHost: "tokenfactory.nebius.com"))
        XCTAssertTrue(ChromiumCookieStore.cookie(host: ".nebius.com", matchesRequestHost: "tokenfactory.nebius.com"))
        XCTAssertTrue(ChromiumCookieStore.cookie(host: ".tokenfactory.nebius.com", matchesRequestHost: "tokenfactory.nebius.com"))
        // Host-only cookies for a sibling subdomain never leak across.
        XCTAssertFalse(ChromiumCookieStore.cookie(host: "auth.tokenfactory.nebius.com", matchesRequestHost: "tokenfactory.nebius.com"))
        XCTAssertFalse(ChromiumCookieStore.cookie(host: ".nebius.com", matchesRequestHost: "nebius.com.evil.example"))
        XCTAssertFalse(ChromiumCookieStore.cookie(host: "other.com", matchesRequestHost: "tokenfactory.nebius.com"))
    }

    func testCookieHeaderSortsAndJoins() {
        let rows = [
            ChromiumCookieRow(host: "b.com", name: "z", value: "1"),
            ChromiumCookieRow(host: "a.com", name: "b", value: "2"),
            ChromiumCookieRow(host: "a.com", name: "a", value: "3")
        ]
        XCTAssertEqual(ChromiumCookieStore.cookieHeader(rows: rows), "a=3; b=2; z=1")
    }

    func testDeriveKeyAndDecryptRoundtrip() throws {
        let key = try ChromiumCookieStore.deriveKey(password: password)
        XCTAssertEqual(key.count, kCCKeySizeAES128)
        let secret = Data("session-value-123".utf8)
        let encrypted = try encrypt(secret, key: key)
        let decrypted = try ChromiumCookieStore.decrypt(encrypted, key: key)
        XCTAssertEqual(decrypted, secret)
    }

    func testDecryptRejectsNonV10() throws {
        let key = try ChromiumCookieStore.deriveKey(password: password)
        XCTAssertThrowsError(try ChromiumCookieStore.decrypt(Data("plain".utf8), key: key))
    }

    private func makeStore(
        sqlite: FakeChromiumSQLite,
        keyReader: FakeChromiumKeyReader,
        profiles: [ChromiumBrowserProfile]? = nil
    ) -> ChromiumCookieStore {
        ChromiumCookieStore(
            sqlite: sqlite,
            keyReader: keyReader,
            now: { Date(timeIntervalSince1970: 1_800_000_000) },
            profileOverride: profiles,
            keyCache: ChromiumSafeStorageKeyCache()
        )
    }

    private let profile = ChromiumBrowserProfile(
        browserName: "OpenBot",
        keychainService: "OpenBot Safe Storage",
        keychainAccount: "OpenBot Key",
        cookiesPath: "/fake/Cookies"
    )

    func testCookiesDecryptsAndFiltersByRequestHost() throws {
        let key = try ChromiumCookieStore.deriveKey(password: password)
        let hostHash = Data(SHA256.hash(data: Data("tokenfactory.nebius.com".utf8)))
        let sessionValue = Data("real-session".utf8)
        let encryptedSession = hex(try encrypt(hostHash + sessionValue, key: key))
        let domainValue = Data("cf-value".utf8)
        let encryptedDomain = hex(try encrypt(Data(SHA256.hash(data: Data(".nebius.com".utf8))) + domainValue, key: key))
        let otherHost = hex(try encrypt(Data(SHA256.hash(data: Data("auth.tokenfactory.nebius.com".utf8))) + Data("leak".utf8), key: key))

        let rows = rowsJSON([
            ["tokenfactory.nebius.com", "__Host-app_session", "encrypted:" + encryptedSession],
            [".nebius.com", "cf_clearance", "encrypted:" + encryptedDomain],
            ["auth.tokenfactory.nebius.com", "root_session", "encrypted:" + otherHost],
            ["tokenfactory.nebius.com", "theme", "plain:" + hex(Data("dark".utf8))]
        ])
        let sqlite = FakeChromiumSQLite { _, sql in sql.contains("json_group_array") ? rows : nil }
        let store = makeStore(sqlite: sqlite, keyReader: FakeChromiumKeyReader(password: password), profiles: [profile])

        let cookies = try store.cookies(
            profile: profile,
            requestHost: "tokenfactory.nebius.com",
            domainSuffix: "nebius.com",
            allowInteraction: true
        )

        let map = Dictionary(uniqueKeysWithValues: cookies.map { ($0.name, $0.value) })
        XCTAssertEqual(map["__Host-app_session"], "real-session")
        XCTAssertEqual(map["cf_clearance"], "cf-value")
        XCTAssertEqual(map["theme"], "dark")
        XCTAssertNil(map["root_session"], "host-only cookies of a sibling subdomain must not leak")
    }

    func testCookiesHandlesMissingHostHashPrefix() throws {
        // Older Chromium builds store the value without the SHA256 host prefix.
        let key = try ChromiumCookieStore.deriveKey(password: password)
        let encrypted = hex(try encrypt(Data("legacy-value".utf8), key: key))
        let rows = rowsJSON([["console.typesafe.ai", "session", "encrypted:" + encrypted]])
        let sqlite = FakeChromiumSQLite { _, sql in sql.contains("json_group_array") ? rows : nil }
        let store = makeStore(sqlite: sqlite, keyReader: FakeChromiumKeyReader(password: password), profiles: [profile])

        let cookies = try store.cookies(profile: profile, requestHost: "console.typesafe.ai", domainSuffix: "typesafe.ai", allowInteraction: true)
        XCTAssertEqual(cookies.first?.value, "legacy-value")
    }

    func testCookiesEmptyDatabaseNeverReadsKeychain() throws {
        let sqlite = FakeChromiumSQLite { _, _ in nil }
        let keyReader = FakeChromiumKeyReader(password: password)
        let store = makeStore(sqlite: sqlite, keyReader: keyReader, profiles: [profile])

        let cookies = try store.cookies(profile: profile, requestHost: "x.com", domainSuffix: "x.com", allowInteraction: true)

        XCTAssertTrue(cookies.isEmpty)
        XCTAssertTrue(keyReader.calls.isEmpty, "no rows means no keychain prompt")
    }

    func testProfilesRanksByFreshest() {
        let p1 = ChromiumBrowserProfile(browserName: "A", keychainService: "A Safe Storage", keychainAccount: "A", cookiesPath: "/a/Cookies")
        let p2 = ChromiumBrowserProfile(browserName: "B", keychainService: "B Safe Storage", keychainAccount: "B", cookiesPath: "/b/Cookies")
        let sqlite = FakeChromiumSQLite { path, _ in
            path.contains("/a/") ? "100" : path.contains("/b/") ? "200" : nil
        }
        let store = makeStore(sqlite: sqlite, keyReader: FakeChromiumKeyReader(password: nil), profiles: [p1, p2])

        let ranked = store.profiles(host: "h", cookieName: "n")

        XCTAssertEqual(ranked.map(\.browserName), ["B", "A"])
    }

    func testProfilesSkipsEmptyAndZero() {
        let sqlite = FakeChromiumSQLite { _, _ in "0" }
        let store = makeStore(sqlite: sqlite, keyReader: FakeChromiumKeyReader(password: nil), profiles: [profile])
        XCTAssertTrue(store.profiles(host: "h", cookieName: "n").isEmpty)
    }
}

