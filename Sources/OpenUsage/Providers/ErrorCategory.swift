import Foundation

/// An error that knows its own telemetry bucket. Conformed by every provider error enum below so the
/// classification lives next to the cases it describes and stays exhaustive as cases are added.
protocol CategorizedError: Error {
    var errorCategory: ErrorCategory { get }
}

// MARK: - Provider conformances
//
// Retroactive conformances kept in one file so the full mapping is reviewable at a glance and a new
// error case forces a compile error here (exhaustive switches) rather than silently falling to `.other`.

extension ClaudeAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .notLoggedIn: .notLoggedIn
        case .sessionExpired, .tokenExpired, .desktopTokenExpired, .swapTokenExpired: .authExpired
        case .invalidOAuthURL, .desktopCredentialsUnavailable: .authInvalid
        case .desktopPermissionRequired: .credentialAccess
        case .credentialsChanged: .other
        }
    }
}

extension ClaudeUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        }
    }
}

extension CodexAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .notLoggedIn: .notLoggedIn
        case .sessionExpired, .tokenConflict, .tokenRevoked, .tokenExpired: .authExpired
        case .usageAPIKey: .notAvailable
        case .invalidAuthPayload: .authInvalid
        }
    }
}

extension CodexUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        }
    }
}

extension CursorAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .notLoggedIn: .notLoggedIn
        case .sessionExpired, .tokenExpired: .authExpired
        }
    }
}

extension CursorUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse, .totalUsageLimitMissing: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        case .requestBasedUnavailable, .noActiveSubscription: .notAvailable
        case .usageAfterRefreshFailed: .other
        }
    }
}

extension GrokAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .notLoggedIn: .notLoggedIn
        case .invalidAuth: .authInvalid
        case .expired: .authExpired
        }
    }
}

extension GrokUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        }
    }
}

extension DevinAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .notLoggedIn: .notLoggedIn
        }
    }
}

extension DevinUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .invalidResponse: .decoding
        case .quotaUnavailable: .notAvailable
        }
    }
}

extension CopilotAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .notLoggedIn: .notLoggedIn
        case .tokenInvalid: .authExpired
        }
    }
}

extension CopilotUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        case .quotaUnavailable: .notAvailable
        }
    }
}

extension OllamaAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .missingKey, .notSignedIn: .notLoggedIn
        case .keyUnreadable: .credentialAccess
        case .invalidKey: .authInvalid
        }
    }
}

extension OllamaUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        }
    }
}

extension OpenCodeUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .notLoggedIn: .notLoggedIn
        case .credentialsUnreadable, .databaseUnreadable: .credentialAccess
        case .unauthorized: .authExpired
        case .noGoSubscription: .notAvailable
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        }
    }
}

extension OpenRouterAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .missingKey: .notLoggedIn
        case .invalidKey: .authInvalid
        case .saveFailed, .deleteFailed: .other
        }
    }
}

extension OpenRouterUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        }
    }
}

extension OpenAIPlatformAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .missingKey: .notLoggedIn
        case .invalidKey, .insufficientPermissions: .authInvalid
        case .saveFailed, .deleteFailed: .other
        }
    }
}

extension OpenAIPlatformUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse, .malformedPage, .paginationLimit: .decoding
        case .requestFailed(let status), .serverError(let status): ErrorCategory.http(status)
        case .rateLimited: .rateLimited
        }
    }
}

extension MistralAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .missingKey: .notLoggedIn
        case .invalidKey: .authInvalid
        case .saveFailed, .deleteFailed: .other
        }
    }
}

extension MistralUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        }
    }
}

extension NebiusAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .missingCapture: .notLoggedIn
        case .invalidCapture, .sessionExpired, .browserPermissionRequired: .authInvalid
        case .saveFailed, .deleteFailed: .other
        }
    }
}

extension NebiusUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        }
    }
}

extension TypeSafeAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .missingCapture: .notLoggedIn
        case .invalidCapture, .sessionExpired, .browserPermissionRequired: .authInvalid
        case .saveFailed, .deleteFailed: .other
        }
    }
}

extension TypeSafeUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        }
    }
}

extension ZAIAuthError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .missingKey: .notLoggedIn
        case .invalidKey: .authInvalid
        case .saveFailed, .deleteFailed: .other
        }
    }
}

extension ZAIUsageError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .connectionFailed: .network
        case .invalidResponse: .decoding
        case .requestFailed(let status): ErrorCategory.http(status)
        case .noCodingPlan: .notAvailable
        }
    }
}

extension HTTPClientError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .invalidResponse: .decoding
        }
    }
}

extension AntigravityError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .notSignedIn: .notLoggedIn
        case .credentialStoreUnreadable: .credentialAccess
        case .invalidCredentialData: .authInvalid
        case .authExpired: .authExpired
        case .unavailable: .network
        }
    }
}

extension QoderError: CategorizedError {
    var errorCategory: ErrorCategory {
        switch self {
        case .cliNotFound, .notLoggedIn: .notLoggedIn
        case .timedOut: .network
        case .invalidResponse: .decoding
        case .noQuota: .notAvailable
        }
    }
}
