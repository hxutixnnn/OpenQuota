import Darwin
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

    static func pairingURL(host: String, remoteHost: String? = nil, token: String) -> URL? {
        var components = URLComponents()
        components.scheme = "openquota"
        components.host = "pair"
        var items = [
            URLQueryItem(name: "host", value: host),
            URLQueryItem(name: "port", value: String(IPhoneLimitsServer.port)),
            URLQueryItem(name: "token", value: token)
        ]
        if let remoteHost, !remoteHost.isEmpty {
            items.append(URLQueryItem(name: "remote", value: remoteHost))
        }
        components.queryItems = items
        return components.url
    }

    static func hostname() -> String? {
        guard let name = SCDynamicStoreCopyLocalHostName(nil) as String?, !name.isEmpty else { return nil }
        return "\(name).local"
    }

    static func tailscaleIPv4() -> String? {
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaces) == 0 else {
            let code = errno
            AppLog.error(.localAPI, "Couldn’t inspect network interfaces: \(code)")
            return nil
        }
        guard let interfaces else { return nil }
        defer { freeifaddrs(interfaces) }

        for entry in sequence(first: interfaces, next: { $0.pointee.ifa_next }) {
            let interface = entry.pointee
            guard interface.ifa_flags & UInt32(IFF_UP) != 0,
                  String(cString: interface.ifa_name).hasPrefix("utun"),
                  let address = interface.ifa_addr,
                  address.pointee.sa_family == AF_INET else { continue }

            var ipv4 = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            guard isTailscaleIPv4(ipv4.s_addr) else { continue }

            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            if inet_ntop(AF_INET, &ipv4, &buffer, socklen_t(buffer.count)) != nil {
                return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            }
        }
        return nil
    }

    static func isTailscaleIPv4(_ networkAddress: in_addr_t) -> Bool {
        UInt32(bigEndian: networkAddress) & 0xFFC0_0000 == 0x6440_0000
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
