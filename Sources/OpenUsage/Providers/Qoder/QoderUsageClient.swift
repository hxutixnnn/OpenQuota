import Foundation

enum QoderError: LocalizedError, Sendable {
    case cliNotFound
    case notLoggedIn
    case timedOut
    case invalidResponse
    case noQuota

    var errorDescription: String? {
        switch self {
        case .cliNotFound: "qodercli not found at ~/.local/bin/qodercli."
        case .notLoggedIn: "qodercli is not signed in; run `qoder` once to authenticate."
        case .timedOut: "qodercli did not report usage before timing out."
        case .invalidResponse: "qodercli returned an unreadable usage payload."
        case .noQuota: "Qoder reported no credit quota for this account."
        }
    }
}

/// Reads the credit quota the `qodercli` daemon already tracks for the signed-in account.
///
/// `qodercli --sdk` with `QODER_AGENT_SDK_DAEMON=1` speaks an NDJSON JSON-RPC protocol: it accepts a
/// `daemon.initialize` request, then answers `daemon.get_usage_info` with the same quota the CLI's
/// `/usage` shows. No turn is started, so no credits are spent. The direct HTTP endpoints near
/// `qoder.com` sign requests with HMAC + WASM and encrypt the response, so this reuses the CLI's own
/// authenticated transport instead of reimplementing that.
struct QoderUsageClient: Sendable {
    static let initializeRequestID = "openusage-init"
    static let usageRequestID = "openusage-usage"
    /// Protocol version the daemon negotiates against; it accepts older SDK clients.
    static let sdkVersion = "1.0.61"

    static func resolveBinary() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/qodercli",
            "\(home)/.qoder/bin/qodercli",
            "/opt/homebrew/bin/qodercli",
            "/usr/local/bin/qodercli"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    /// Whether the CLI has a stored login (`~/.qoder/.auth/user`). Cheap, local-only — mirrors the
    /// credential `fetchUsage()` relies on so the welcome/first-run seeders don't enable Qoder for a
    /// machine that only has the binary installed.
    static func hasStoredLogin() -> Bool {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".qoder/.auth/user").path
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
              let size = attrs[.size] as? Int else { return false }
        return size > 0
    }

    func fetchUsage(timeout: TimeInterval = 20) async throws -> Data {
        guard let binary = Self.resolveBinary() else {
            throw QoderError.cliNotFound
        }
        return try await Task.detached(priority: .userInitiated) {
            // Process is safe to terminate from another thread; the box only satisfies Sendable.
            let box = ProcessBox()
            let process = box.process
            process.executableURL = binary
            process.arguments = ["--sdk"]
            var environment = ProcessInfo.processInfo.environment
            environment["QODER_AGENT_SDK_DAEMON"] = "1"
            process.environment = environment

            let stdinPipe = Pipe()
            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardInput = stdinPipe
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            try process.run()

            func send(_ object: [String: Any]) {
                guard let payload = try? JSONSerialization.data(withJSONObject: object) else { return }
                try? stdinPipe.fileHandleForWriting.write(contentsOf: payload + Data([0x0A]))
            }

            send([
                "type": "control_request",
                "request_id": Self.initializeRequestID,
                "request": [
                    "type": "daemon.initialize",
                    "daemon_protocol_version": 2,
                    "sdk_version": Self.sdkVersion,
                    "capabilities": ["multi_session_v2"],
                    "auth": ["type": "qodercli"]
                ]
            ])

            let watchdog = DispatchWorkItem {
                if box.process.isRunning { box.process.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)

            let handle = stdoutPipe.fileHandleForReading
            var buffer = Data()
            var usage: [String: Any]?
            var failure: QoderError?

            readLoop: while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let lineData = Data(buffer[..<newline])
                    buffer.removeSubrange(...newline)
                    guard let object = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any],
                          let response = object["response"] as? [String: Any] else { continue }
                    let requestID = response["request_id"] as? String
                    if (response["subtype"] as? String) != "success" {
                        failure = Self.classifyDaemonError(response["error"] as? String)
                        break readLoop
                    }
                    if requestID == Self.initializeRequestID {
                        send([
                            "type": "control_request",
                            "request_id": Self.usageRequestID,
                            "request": ["type": "daemon.get_usage_info"]
                        ])
                    } else if requestID == Self.usageRequestID,
                              let body = response["response"] as? [String: Any],
                              let found = body["usage"] as? [String: Any] {
                        usage = found
                        break readLoop
                    }
                }
            }

            watchdog.cancel()
            if process.isRunning { process.terminate() }
            try? stdinPipe.fileHandleForWriting.close()

            if let failure { throw failure }
            guard let usage,
                  let encoded = try? JSONSerialization.data(withJSONObject: ["usage": usage]) else {
                throw QoderError.timedOut
            }
            return encoded
        }.value
    }

    /// Sendable carrier for the CLI process so the watchdog can stop it from another queue.
    private final class ProcessBox: @unchecked Sendable {
        let process = Process()
    }

    private static func classifyDaemonError(_ message: String?) -> QoderError {
        let lower = (message ?? "").lowercased()
        if lower.contains("credential") || lower.contains("auth")
            || lower.contains("login") || lower.contains("logged in") {
            return .notLoggedIn
        }
        return .invalidResponse
    }
}
