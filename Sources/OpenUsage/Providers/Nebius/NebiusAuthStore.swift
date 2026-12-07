import Foundation

/// A Nebius Token Factory console session: cookies plus the CSRF token and tenant id the billing
/// gateway demands on every POST. Nebius exposes account balance only through the console's
/// session-authenticated billing gateway — the public inference API has no billing endpoint — so
/// the credential is a captured browser session, not an API key.
struct NebiusSession: Hashable, Sendable {
    var cookieHeader: String
    var csrfToken: String
    var tenantId: String
}

enum NebiusSessionLoad: Equatable {
    /// No credential anywhere — the card shows the missing-capture guidance.
    case none
    /// A blob is present but is not a usable capture (no cookies, or missing CSRF/tenant).
    case invalid
    case session(NebiusSession)
}

enum NebiusAuthError: Error, LocalizedError, Equatable {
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
            return "No Nebius Token Factory console session. In the console, copy a billing request as cURL and paste it under Customize ▸ Console Session."
        case .invalidCapture:
            return "Nebius Token Factory capture incomplete. Copy a billing request as cURL — it must carry the cookie, x-csrf-token, and x-tenant-id headers."
        case .sessionExpired:
            return "Nebius Token Factory session expired. Copy a fresh billing request as cURL from the console."
        case .saveFailed:
            return "Couldn't save the Nebius Token Factory console session."
        case .deleteFailed:
            return "Couldn't remove the saved Nebius Token Factory console session."
        }
    }
}

/// Reads the pasted Nebius console capture the user has already placed on the machine. Nebius has
/// no companion CLI or app that stashes a credential, so the capture comes from an environment
/// variable or a small config file, shared through `UserAPIKeyStore` with the other key-style
/// providers — the store treats it as an opaque secret and parsing happens here, at the boundary.
struct NebiusAuthStore: Sendable {
    /// Config files checked in order; first readable capture wins. JSON (`apiKey` / `api_key` /
    /// `key`) or a plain-text file containing only the capture.
    static let configPaths = [
        "~/.config/openquota/nebius.json",
        "~/.config/nebius/key.json"
    ]
    /// Environment variables checked in order.
    static let environmentNames = ["NEBIUS_CONSOLE_SESSION"]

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

    /// The capture parsed at the boundary: a full session, or a typed reason there isn't one.
    func loadSession() -> NebiusSessionLoad {
        guard let blob = store.loadKey() else { return .none }
        guard let capture = ConsoleSessionCapture.parse(blob),
              capture.complete(requiringTenant: true, requiringCSRF: true),
              let csrf = capture.csrfToken,
              let tenant = capture.tenantId
        else {
            return .invalid
        }
        return .session(NebiusSession(cookieHeader: capture.cookieHeader, csrfToken: csrf, tenantId: tenant))
    }

    /// Prompt-free presence probe for first-run detection: any non-empty blob counts, exactly like
    /// the key it replaced — the refresh path reports precisely when the blob is unusable.
    func hasCaptureMaterial() -> Bool { store.loadKey() != nil }

    func currentAPIKey() -> String? { store.loadKey() }
    func keyStatus() -> APIKeyStatus { store.keyStatus() }
    func saveAPIKey(_ key: String) throws { try store.saveKey(key) }
    func deleteAPIKey() throws { try store.deleteKey() }
}
