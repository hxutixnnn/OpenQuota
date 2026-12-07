import Foundation

/// A TypeSafe console session: the cookies a browser carries after signing in to
/// console.typesafe.ai. TypeSafe exposes account credits only through the console's
/// session-authenticated API — the public inference API has no billing endpoint — so the
/// credential is a captured browser session, not an API key.
struct TypeSafeSession: Hashable, Sendable {
    var cookieHeader: String
}

enum TypeSafeSessionLoad: Equatable {
    /// No credential anywhere — the card shows the missing-capture guidance.
    case none
    /// A blob is present but is not a usable capture (no cookies).
    case invalid
    case session(TypeSafeSession)
}

enum TypeSafeAuthError: Error, LocalizedError, Equatable {
    case missingCapture
    case invalidCapture
    case sessionExpired
    case saveFailed
    case deleteFailed

    init(_ failure: UserAPIKeyStore.Failure) {
        switch failure {
        case .missingKey: self = .missingCapture
        case .saveFailed: self = .saveFailed
        case .deleteFailed: self = .deleteFailed
        }
    }

    var errorDescription: String? {
        switch self {
        case .missingCapture:
            return "No TypeSafe console session. In the console, copy any /api request as cURL and paste it under Customize ▸ Console Session."
        case .invalidCapture:
            return "TypeSafe capture incomplete. Copy a console request as cURL — it must carry the cookie header."
        case .sessionExpired:
            return "TypeSafe session expired. Copy a fresh request as cURL from the console."
        case .saveFailed:
            return "Couldn't save the TypeSafe console session."
        case .deleteFailed:
            return "Couldn't remove the saved TypeSafe console session."
        }
    }
}

/// Reads the pasted TypeSafe console capture the user has already placed on the machine. TypeSafe
/// has no companion CLI or app that stashes a credential, so the capture comes from an environment
/// variable or a small config file, shared through `UserAPIKeyStore` with the other key-style
/// providers — the store treats it as an opaque secret and parsing happens here, at the boundary.
struct TypeSafeAuthStore: Sendable {
    /// Config files checked in order; first readable capture wins. JSON (`apiKey` / `api_key` /
    /// `key`) or a plain-text file containing only the capture.
    static let configPaths = [
        "~/.config/openquota/typesafe.json",
        "~/.config/typesafe/key.json"
    ]
    /// Environment variables checked in order.
    static let environmentNames = ["TYPESAFE_CONSOLE_SESSION"]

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

    /// The capture parsed at the boundary: a full session, or a typed reason there isn't one.
    /// TypeSafe's console API needs only the cookie header — a bare cookie paste is a complete
    /// capture here — but a full cURL copy with extra headers parses to the same session.
    func loadSession() -> TypeSafeSessionLoad {
        guard let blob = store.loadKey() else { return .none }
        guard let capture = ConsoleSessionCapture.parse(blob),
              capture.complete(requiringTenant: false, requiringCSRF: false)
        else {
            return .invalid
        }
        return .session(TypeSafeSession(cookieHeader: capture.cookieHeader))
    }

    /// Prompt-free presence probe for first-run detection: any non-empty blob counts, exactly like
    /// the key it replaced — the refresh path reports precisely when the blob is unusable.
    func hasCaptureMaterial() -> Bool { store.loadKey() != nil }

    func currentAPIKey() -> String? { store.loadKey() }
    func keyStatus() -> APIKeyStatus { store.keyStatus() }
    func saveAPIKey(_ key: String) throws { try store.saveKey(key) }
    func deleteAPIKey() throws { try store.deleteKey() }
}
