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
    /// A browser has the session cookies but the user denied or hasn't yet allowed the Keychain
    /// read that decrypts them.
    case browserPermissionRequired
    /// Session cookies decrypted from a browser cookie store. The provider retries a pasted capture
    /// when the server rejects these, because the jar can outlive the server-side session.
    case browserSession(TypeSafeSession)
    case session(TypeSafeSession)
}

enum TypeSafeAuthError: Error, LocalizedError, Equatable {
    case missingCapture
    case invalidCapture
    case sessionExpired
    case browserPermissionRequired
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
            return "No TypeSafe console session. Sign in to console.typesafe.ai in a Chromium browser, or copy any /api request as cURL and paste it under Customize ▸ Console Session."
        case .invalidCapture:
            return "TypeSafe capture incomplete. Copy a console request as cURL — it must carry the cookie header."
        case .sessionExpired:
            return "TypeSafe session expired. Sign back in in your browser, or copy a fresh request as cURL from the console."
        case .browserPermissionRequired:
            return "TypeSafe needs access to your browser's Safe Storage key to read the signed-in session. Choose Always Allow at the Keychain prompt, or paste a console capture instead."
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

    static let consoleHost = "console.typesafe.ai"
    static let sessionCookieName = "session"

    private let store: UserAPIKeyStore
    private let cookieStore: ChromiumCookieStore

    init(
        cookieStore: ChromiumCookieStore = ChromiumCookieStore(),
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
        self.cookieStore = cookieStore
    }

    /// The session resolved at the boundary. Browser cookie stores win — they refresh themselves
    /// every time the user signs in again, while a pasted capture only goes stale. TypeSafe's
    /// console API needs only the cookie header, so decrypted browser cookies are a complete
    /// session with nothing further to derive; the organization the browser last selected comes
    /// along inside them.
    func loadSession(allowInteraction: Bool = true) -> TypeSafeSessionLoad {
        let profiles = cookieStore.profiles(host: Self.consoleHost, cookieName: Self.sessionCookieName)
        if let profile = profiles.first {
            do {
                let rows = try cookieStore.cookies(
                    profile: profile,
                    requestHost: Self.consoleHost,
                    domainSuffix: "typesafe.ai",
                    allowInteraction: allowInteraction
                )
                let header = ChromiumCookieStore.cookieHeader(rows: rows)
                if !header.isEmpty {
                    return .browserSession(TypeSafeSession(cookieHeader: header))
                }
            } catch ChromiumCookiesError.permissionRequired {
                // A paste the user left as a fallback still wins over a browser they won't unlock.
                if store.loadKey() == nil { return .browserPermissionRequired }
            } catch {
                // Decryption or database trouble: fall through to the paste path.
            }
        }

        guard store.loadKey() != nil else { return .none }
        guard let session = loadPastedSession() else { return .invalid }
        return .session(session)
    }

    /// The complete pasted capture, ignoring the browser. The provider retries with this when the
    /// browser session is rejected, because a browser's stored cookies can outlive the server-side
    /// session while a fresh paste still works.
    func loadPastedSession() -> TypeSafeSession? {
        guard let blob = store.loadKey(),
              let capture = ConsoleSessionCapture.parse(blob),
              capture.complete(requiringTenant: false, requiringCSRF: false)
        else {
            return nil
        }
        return TypeSafeSession(cookieHeader: capture.cookieHeader)
    }

    /// Prompt-free presence probe for first-run detection: browser rows or any non-empty blob
    /// count, exactly like the key it replaced — the refresh path reports precisely when it's
    /// unusable.
    func hasCaptureMaterial() -> Bool {
        if store.loadKey() != nil { return true }
        return !cookieStore.profiles(host: Self.consoleHost, cookieName: Self.sessionCookieName).isEmpty
    }

    func currentAPIKey() -> String? { store.loadKey() }
    func keyStatus() -> APIKeyStatus { store.keyStatus() }
    func saveAPIKey(_ key: String) throws { try store.saveKey(key) }
    func deleteAPIKey() throws { try store.deleteKey() }
}
