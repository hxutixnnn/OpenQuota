import Foundation

enum OpenAIPlatformAuthError: Error, LocalizedError, Equatable {
    case missingKey
    case invalidKey
    case insufficientPermissions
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
            return "No OpenAI Admin API key. Add it in Settings → API Keys, set OPENAI_ADMIN_KEY, or add it to ~/.config/openquota/openai.json."
        case .invalidKey:
            return "OpenAI rejected this Admin API key. Check it at platform.openai.com/settings/organization/admin-keys."
        case .insufficientPermissions:
            return "This key can't read organization costs. Use an Organization Admin key (sk-admin-…) with the api.usage.read scope, not a standard sk-… key."
        case .saveFailed:
            return "Couldn't save the OpenAI Admin API key."
        case .deleteFailed:
            return "Couldn't remove the saved OpenAI Admin API key."
        }
    }
}

/// Reads the OpenAI Organization Admin key the user placed on the machine. OpenAI has no desktop app
/// that stores a usable billing credential, so the key comes from an environment variable or a small
/// config file. A GUI app launched from Finder/Dock doesn't inherit the interactive shell environment,
/// so `ProcessEnvironmentReader` captures the login shell's environment at launch — an env var exported
/// in a shell profile is honored even in a packaged build; the config file remains the explicit path.
struct OpenAIPlatformAuthStore: Sendable {
    /// The file the in-app API Keys card writes. JSON (`apiKey` / `api_key` / `key`) or a plain-text
    /// file containing only the key.
    static let configPaths = ["~/.config/openquota/openai.json"]
    /// The de-facto environment variable for an Organization Admin key.
    static let environmentNames = ["OPENAI_ADMIN_KEY"]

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
            makeError: { OpenAIPlatformAuthError($0) }
        )
    }

    func loadAPIKey() -> String? { store.loadKey() }
    func currentAPIKey() -> String? { store.loadKey() }
    func keyStatus() -> APIKeyStatus { store.keyStatus() }
    func saveAPIKey(_ key: String) throws { try store.saveKey(key) }
    func deleteAPIKey() throws { try store.deleteKey() }
}
