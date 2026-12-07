import Foundation

struct TypeSafeAuth: Hashable, Sendable {
    var apiKey: String
}

enum TypeSafeAuthError: Error, LocalizedError, Equatable {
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
            return "No TypeSafe API key. Set TYPESAFE_API_KEY or add it to ~/.config/openquota/typesafe.json."
        case .invalidKey:
            return "TypeSafe API key invalid. Check your key at console.typesafe.ai."
        case .saveFailed:
            return "Couldn't save the TypeSafe API key."
        case .deleteFailed:
            return "Couldn't remove the saved TypeSafe API key."
        }
    }
}

/// Reads a TypeSafe API key the user has already placed on the machine. TypeSafe has no companion CLI
/// or app that stashes a credential, so the key comes from an environment variable or a small config
/// file, shared through `UserAPIKeyStore` with the other API-key providers.
struct TypeSafeAuthStore: Sendable {
    /// Config files checked in order; first readable key wins. JSON (`apiKey` / `api_key` / `key`) or a
    /// plain-text file containing only the key.
    static let configPaths = [
        "~/.config/openquota/typesafe.json",
        "~/.config/typesafe/key.json"
    ]
    /// Environment variables checked in order. `TYPESAFE_API_KEY` is the canonical name; `JEV_API_KEY`
    /// is the model-family alias already used by TypeSafe tooling.
    static let environmentNames = ["TYPESAFE_API_KEY", "JEV_API_KEY"]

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
            makeError: { TypeSafeAuthError($0) }
        )
    }

    func loadAPIKey() -> TypeSafeAuth? { store.loadKey().map(TypeSafeAuth.init(apiKey:)) }
    func currentAPIKey() -> String? { store.loadKey() }
    func keyStatus() -> APIKeyStatus { store.keyStatus() }
    func saveAPIKey(_ key: String) throws { try store.saveKey(key) }
    func deleteAPIKey() throws { try store.deleteKey() }
}
