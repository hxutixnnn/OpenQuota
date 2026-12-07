import Foundation

struct NebiusAuth: Hashable, Sendable {
    var apiKey: String
}

enum NebiusAuthError: Error, LocalizedError, Equatable {
    case missingKey
    case invalidKey
    case saveFailed
    case deleteFailed

    init(_ failure: UserAPIKeyStore.Failure) {
        switch failure {
        case .missingKey: self = .missingKey
        case .saveFailed: self = .saveFailed
        case .deleteFailed: self = .deleteFailed
        }
    }

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "No Nebius Token Factory API key. Set NEBIUS_API_KEY or add it to ~/.config/openquota/nebius.json."
        case .invalidKey:
            return "Nebius Token Factory API key invalid. Check your key at tokenfactory.nebius.com."
        case .saveFailed:
            return "Couldn't save the Nebius Token Factory API key."
        case .deleteFailed:
            return "Couldn't remove the saved Nebius Token Factory API key."
        }
    }
}

/// Reads a Nebius Token Factory API key the user has already placed on the machine. Nebius has no
/// companion CLI or app that stashes a credential, so the key comes from an environment variable or a
/// small config file, shared through `UserAPIKeyStore` with the other API-key providers.
struct NebiusAuthStore: Sendable {
    /// Config files checked in order; first readable key wins. JSON (`apiKey` / `api_key` / `key`) or a
    /// plain-text file containing only the key.
    static let configPaths = [
        "~/.config/openquota/nebius.json",
        "~/.config/nebius/key.json"
    ]
    /// Environment variables checked in order.
    static let environmentNames = ["NEBIUS_API_KEY"]

    private let store: UserAPIKeyStore

    init(
        files: TextFileAccessing = LocalTextFileAccessor(),
        environment: EnvironmentReading = ProcessEnvironmentReader()
    ) {
        store = UserAPIKeyStore(
            configPaths: Self.configPaths,
            environmentNames: Self.environmentNames,
            files: files,
            environment: environment,
            makeError: { NebiusAuthError($0) }
        )
    }

    func loadAPIKey() -> NebiusAuth? { store.loadKey().map(NebiusAuth.init(apiKey:)) }
    func currentAPIKey() -> String? { store.loadKey() }
    func keyStatus() -> APIKeyStatus { store.keyStatus() }
    func saveAPIKey(_ key: String) throws { try store.saveKey(key) }
    func deleteAPIKey() throws { try store.deleteKey() }
}
