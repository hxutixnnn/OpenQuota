import CommonCrypto
import CryptoKit
import Foundation
import LocalAuthentication
import Security

/// One browser profile's cookie database plus the Keychain coordinates of its encryption key.
struct ChromiumBrowserProfile: Sendable, Equatable, Hashable {
    var browserName: String
    var keychainService: String
    var keychainAccount: String
    var cookiesPath: String
}

enum ChromiumCookiesError: Error, Sendable {
    case permissionRequired
    case keychainFailure(Int)
    case invalidSafeStorageKey
    case invalidCiphertext
    case decryptionFailed(Int32)
}

struct ChromiumCookieRow: Sendable, Equatable {
    var host: String
    var name: String
    var value: String
}

protocol ChromiumSafeStorageKeyReading: Sendable {
    func readPassword(service: String, account: String, allowInteraction: Bool) throws -> String?
}

/// Reads the Safe Storage password for any Chromium browser, prompting at most once per service
/// through `KeychainAccessGuard`. Same pattern as Claude Desktop's reader, generalized to service +
/// account pairs because every Chromium variant names its keychain item after itself.
struct ChromiumSafeStorageKeyReader: ChromiumSafeStorageKeyReading {
    func readPassword(service: String, account: String, allowInteraction: Bool) throws -> String? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecReturnData as String: true
        ]
        if !allowInteraction {
            let context = LAContext()
            context.interactionNotAllowed = true
            query[kSecUseAuthenticationContext as String] = context
        }

        let (status, data) = KeychainAccessGuard.read(service: service) {
            var result: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            return (status, result as? Data)
        }
        switch status {
        case errSecSuccess:
            guard let data,
                  let password = String(data: data, encoding: .utf8),
                  !password.isEmpty
            else {
                throw ChromiumCookiesError.invalidSafeStorageKey
            }
            return password
        case errSecItemNotFound:
            return nil
        case errSecInteractionNotAllowed, errSecAuthFailed, errSecUserCanceled:
            throw ChromiumCookiesError.permissionRequired
        default:
            throw ChromiumCookiesError.keychainFailure(Int(status))
        }
    }
}

/// Reads signed-in console sessions out of Chromium browser cookie stores.
///
/// Every Chromium variant encrypts cookies the same way: PBKDF2-HMAC-SHA1 (salt "saltysalt", 1003
/// iterations) over the Safe Storage keychain password, AES-128-CBC with an IV of 16 spaces, values
/// prefixed `v10`, and newer builds prepend a SHA256 hash of the cookie's host to the plaintext.
/// The crypto duplicates `ClaudeDesktopAuthStore`'s deliberately: that path protects a Claude login
/// and stays untouched while this one is allowed to evolve per browser quirks.
struct ChromiumCookieStore: Sendable {
    private struct BrowserSpec: Sendable {
        var name: String
        var baseDir: String
        var service: String
        var account: String
    }

    /// Known Chromium browsers and where their profiles live, ordered by how likely a signed-in
    /// console session is fresh there — the embedded browsers first because agentic users live in
    /// them, then the mainstream ones. Entries whose base directory is absent cost nothing.
    private static let catalog: [BrowserSpec] = [
        .init(name: "OpenBot", baseDir: "Library/Application Support/OpenBot",
              service: "OpenBot Safe Storage", account: "OpenBot Key"),
        .init(name: "Chrome", baseDir: "Library/Application Support/Google/Chrome",
              service: "Chrome Safe Storage", account: "Chrome"),
        .init(name: "Arc", baseDir: "Library/Application Support/Arc/User Data",
              service: "Arc Safe Storage", account: "Arc"),
        .init(name: "Brave", baseDir: "Library/Application Support/BraveSoftware/Brave-Browser",
              service: "Brave Safe Storage", account: "Brave"),
        .init(name: "Edge", baseDir: "Library/Application Support/Microsoft Edge",
              service: "Microsoft Edge Safe Storage", account: "Microsoft Edge"),
        .init(name: "Comet", baseDir: "Library/Application Support/Comet",
              service: "Comet Safe Storage", account: "Comet"),
        .init(name: "Yab", baseDir: "Library/Application Support/Yab/Chromium",
              service: "Yab Safe Storage", account: "Yab"),
        .init(name: "Chromium", baseDir: "Library/Application Support/Chromium",
              service: "Chromium Safe Storage", account: "Chromium")
    ]

    var files: TextFileAccessing
    var sqlite: SQLiteAccessing
    var keyReader: any ChromiumSafeStorageKeyReading
    var homeDirectory: @Sendable () -> URL
    var now: @Sendable () -> Date
    /// When set, replaces the filesystem scan — tests pin a fixed set of profiles (or none) instead
    /// of depending on whatever browsers the host happens to carry.
    var profileOverride: [ChromiumBrowserProfile]?
    private let keyCache: ChromiumSafeStorageKeyCache

    init(
        files: TextFileAccessing = LocalTextFileAccessor(),
        sqlite: SQLiteAccessing = SQLiteCLIAccessor(),
        keyReader: any ChromiumSafeStorageKeyReading = ChromiumSafeStorageKeyReader(),
        homeDirectory: @escaping @Sendable () -> URL = { FileManager.default.homeDirectoryForCurrentUser },
        now: @escaping @Sendable () -> Date = Date.init,
        profileOverride: [ChromiumBrowserProfile]? = nil,
        keyCache: ChromiumSafeStorageKeyCache = ChromiumCookieStore.defaultKeyCache
    ) {
        self.files = files
        self.sqlite = sqlite
        self.keyReader = keyReader
        self.homeDirectory = homeDirectory
        self.now = now
        self.profileOverride = profileOverride
        self.keyCache = keyCache
    }

    /// Shared across stores by default: the Safe Storage key for a browser is derived once per app
    /// no matter how many providers read cookies from it.
    static let defaultKeyCache = ChromiumSafeStorageKeyCache()

    /// Every `Cookies` database under each installed browser's base directory. Scanning is shallow
    /// (at most three levels down) so profiles, partitions, and space directories are all covered
    /// without walking unrelated trees.
    func installedProfiles() -> [ChromiumBrowserProfile] {
        if let profileOverride { return profileOverride }
        var profiles: [ChromiumBrowserProfile] = []
        for spec in Self.catalog {
            let base = homeDirectory().appendingPathComponent(spec.baseDir).path
            for path in Self.cookieDatabases(under: base) {
                profiles.append(ChromiumBrowserProfile(
                    browserName: spec.name,
                    keychainService: spec.service,
                    keychainAccount: spec.account,
                    cookiesPath: path
                ))
            }
        }
        return profiles
    }

    private static func cookieDatabases(under base: String) -> [String] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: base) else { return [] }
        var found: [String] = []
        // A browser's own Cookies file can sit at the base (Electron apps), directly inside profile
        // directories (<profile>/Cookies), or under the modern Network subdir (<profile>/Network/Cookies).
        var queue: [(path: String, depth: Int)] = [(base, 0)]
        while let (dir, depth) = queue.first {
            queue.removeFirst()
            if depth > 3 { continue }
            guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for entry in entries {
                let path = dir + "/" + entry
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }
                if isDir.boolValue {
                    // Skip noise directories that never hold cookie databases.
                    if ["Cache", "Code Cache", "GPUCache", "blob_storage", "databases", "blob_storage"].contains(entry) { continue }
                    queue.append((path, depth + 1))
                } else if entry == "Cookies" {
                    found.append(path)
                }
            }
        }
        return found.sorted()
    }

    /// Prompt-free probe: the profiles whose database holds an unexpired cookie with this name on a
    /// matching host, freshest first. Used to pick the one browser worth a keychain prompt.
    func profiles(host: String, cookieName: String) -> [ChromiumBrowserProfile] {
        let now = Self.chromiumTimestamp(now())
        var ranked: [(profile: ChromiumBrowserProfile, updated: Int64)] = []
        for profile in installedProfiles() {
            let hostSQL = host.replacingOccurrences(of: "'", with: "''")
            let nameSQL = cookieName.replacingOccurrences(of: "'", with: "''")
            let sql = """
            SELECT COALESCE(MAX(last_update_utc), 0) FROM cookies
            WHERE name = '\(nameSQL)' AND (host_key = '\(hostSQL)' OR host_key = '.\(hostSQL)')
            AND (expires_utc = 0 OR expires_utc > \(now));
            """
            guard let raw = try? sqlite.queryValue(path: profile.cookiesPath, sql: sql),
                  let updated = Int64(raw), updated > 0
            else { continue }
            ranked.append((profile, updated))
        }
        return ranked.sorted { $0.updated > $1.updated }.map(\.profile)
    }

    /// Decrypts every unexpired cookie whose host matches `requestHost` — host-only rows for the
    /// exact host plus domain rows (leading dot) that cover it. Returns rows in database order.
    func cookies(
        profile: ChromiumBrowserProfile,
        requestHost: String,
        domainSuffix: String,
        allowInteraction: Bool
    ) throws -> [ChromiumCookieRow] {
        let now = Self.chromiumTimestamp(now())
        let suffixSQL = domainSuffix.replacingOccurrences(of: "'", with: "''")
        let sql = """
        SELECT json_group_array(json_array(host_key, name,
            CASE WHEN length(value) > 0 THEN 'plain:' || hex(CAST(value AS BLOB))
                 ELSE 'encrypted:' || hex(encrypted_value) END))
        FROM cookies
        WHERE host_key LIKE '%\(suffixSQL)'
        AND (expires_utc = 0 OR expires_utc > \(now));
        """
        guard let json = try sqlite.queryValue(path: profile.cookiesPath, sql: sql),
              let data = json.data(using: .utf8),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String]]
        else {
            return []
        }

        let key = try safeStorageKey(profile: profile, allowInteraction: allowInteraction)
        var out: [ChromiumCookieRow] = []
        for row in rows {
            guard row.count == 3 else { continue }
            let host = row[0], name = row[1], encoded = row[2]
            guard Self.cookie(host: host, matchesRequestHost: requestHost),
                  let separator = encoded.firstIndex(of: ":")
            else { continue }
            let mode = String(encoded[..<separator])
            let hex = String(encoded[encoded.index(after: separator)...])
            guard let stored = Data(chromiumHexString: hex) else { continue }

            let value: Data
            if mode == "plain" {
                value = stored
            } else {
                guard let key else { throw ChromiumCookiesError.invalidSafeStorageKey }
                let decrypted = try Self.decrypt(stored, key: key)
                // Newer Chromium prepends SHA256(host); older builds store the value directly.
                let hostHash = Data(SHA256.hash(data: Data(host.utf8)))
                if decrypted.starts(with: hostHash) {
                    value = decrypted.dropFirst(hostHash.count)
                } else {
                    value = decrypted
                }
            }
            guard let string = String(data: value, encoding: .utf8), !string.isEmpty else { continue }
            out.append(ChromiumCookieRow(host: host, name: name, value: string))
        }
        return out
    }

    /// Whether the browser would send a cookie stored for `host` to `requestHost`.
    static func cookie(host: String, matchesRequestHost requestHost: String) -> Bool {
        if host == requestHost { return true }
        // Domain cookies carry a leading dot and cover the bare host plus every subdomain.
        guard host.hasPrefix(".") else { return false }
        return requestHost == String(host.dropFirst()) || requestHost.hasSuffix(host)
    }

    static func cookieHeader(rows: [ChromiumCookieRow]) -> String {
        // Browser order is longest-path-first then creation time; servers don't care, so keep a
        // stable host-then-name order that tests can assert.
        rows.sorted { lhs, rhs in
            lhs.host == rhs.host ? lhs.name < rhs.name : lhs.host < rhs.host
        }.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    private func safeStorageKey(profile: ChromiumBrowserProfile, allowInteraction: Bool) throws -> Data? {
        if let cached = keyCache.value(for: profile.keychainService) { return cached }
        guard let password = try keyReader.readPassword(
            service: profile.keychainService,
            account: profile.keychainAccount,
            allowInteraction: allowInteraction
        ) else {
            return nil
        }
        let key = try Self.deriveKey(password: password)
        keyCache.store(key, for: profile.keychainService)
        return key
    }

    private static func chromiumTimestamp(_ date: Date) -> Int64 {
        // Chromium counts microseconds since 1601-01-01, not the Unix epoch.
        Int64(date.timeIntervalSince1970 * 1_000_000) + 11_644_473_600_000_000
    }

    static func deriveKey(password: String) throws -> Data {
        let passwordData = Data(password.utf8)
        let salt = Data("saltysalt".utf8)
        var key = Data(count: kCCKeySizeAES128)
        let keyCount = key.count
        let result = key.withUnsafeMutableBytes { keyBytes in
            passwordData.withUnsafeBytes { passwordBytes in
                salt.withUnsafeBytes { saltBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.bindMemory(to: Int8.self).baseAddress,
                        passwordData.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                        1003,
                        keyBytes.bindMemory(to: UInt8.self).baseAddress,
                        keyCount
                    )
                }
            }
        }
        guard result == kCCSuccess else {
            throw ChromiumCookiesError.invalidSafeStorageKey
        }
        return key
    }

    static func decrypt(_ encrypted: Data, key: Data) throws -> Data {
        guard encrypted.count > 3,
              encrypted.prefix(3) == Data("v10".utf8),
              key.count == kCCKeySizeAES128
        else {
            throw ChromiumCookiesError.invalidCiphertext
        }

        let payload = encrypted.dropFirst(3)
        let iv = Data(repeating: 0x20, count: kCCBlockSizeAES128)
        var output = Data(count: payload.count + kCCBlockSizeAES128)
        var outputLength = 0
        let outputCapacity = output.count
        let status = output.withUnsafeMutableBytes { outputBytes in
            payload.withUnsafeBytes { payloadBytes in
                key.withUnsafeBytes { keyBytes in
                    iv.withUnsafeBytes { ivBytes in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBytes.baseAddress,
                            key.count,
                            ivBytes.baseAddress,
                            payloadBytes.baseAddress,
                            payload.count,
                            outputBytes.baseAddress,
                            outputCapacity,
                            &outputLength
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else {
            throw ChromiumCookiesError.decryptionFailed(status)
        }
        output.count = outputLength
        return output
    }
}

final class ChromiumSafeStorageKeyCache: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String: Data] = [:]

    func value(for service: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return stored[service]
    }

    func store(_ key: Data, for service: String) {
        lock.lock()
        stored[service] = key
        lock.unlock()
    }
}

private extension Data {
    init?(chromiumHexString string: String) {
        guard string.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(string.count / 2)
        var index = string.startIndex
        while index < string.endIndex {
            let next = string.index(index, offsetBy: 2)
            guard let byte = UInt8(string[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}
