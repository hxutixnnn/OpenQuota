import Foundation
import Security
import SystemConfiguration

enum IPhoneShareToken {
    static func generate() throws -> String {
        var bytes = Data(count: 32)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        try check(status)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func isValid(_ token: String) -> Bool {
        token.utf8.count == 64 && token.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    static func pairingURL(host: String, token: String) -> URL? {
        var components = URLComponents()
        components.scheme = "openquota"
        components.host = "pair"
        components.queryItems = [
            URLQueryItem(name: "host", value: host),
            URLQueryItem(name: "port", value: String(IPhoneLimitsServer.port)),
            URLQueryItem(name: "token", value: token)
        ]
        return components.url
    }

    static func hostname() -> String? {
        guard let name = SCDynamicStoreCopyLocalHostName(nil) as String?, !name.isEmpty else { return nil }
        return "\(name).local"
    }

    static func read() throws -> String? {
        var (query, _) = try keychainQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data, let token = String(data: data, encoding: .utf8), isValid(token) else {
            throw TokenError.invalid
        }
        return token
    }

    static func write(_ token: String) throws {
        let (query, keychain) = try keychainQuery()
        let data = Data(token.utf8)
        let changes = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item.removeValue(forKey: kSecMatchSearchList as String)
            item[kSecUseKeychain as String] = keychain
            item[kSecValueData as String] = data
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    private static func keychainQuery() throws -> ([String: Any], SecKeychain) {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Keychains/login.keychain-db").path
        var keychain: SecKeychain?
        try check(SecKeychainOpen(path, &keychain))
        guard let keychain else { throw TokenError.status(errSecNoSuchKeychain) }
        let bundleID = Bundle.main.bundleIdentifier ?? "com.hxutixnnn.openquota.unbundled"
        return ([
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(bundleID).iphone-sharing",
            kSecAttrAccount as String: "pairing-token",
            kSecMatchSearchList as String: [keychain]
        ], keychain)
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw TokenError.status(status) }
    }

    private enum TokenError: Error, LocalizedError {
        case invalid
        case status(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalid: "Invalid saved pairing token"
            case .status(let status): "Keychain or random generator returned \(status)"
            }
        }
    }
}
