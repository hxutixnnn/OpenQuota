import Foundation
import Network
import Observation

@MainActor
@Observable
final class IPhoneShareStore {
    static let settingKey = "shareWithIPhone"

    private let defaults: UserDefaults
    private let server: IPhoneLimitsServer
    private let loadToken: () throws -> String?
    private let saveToken: (String) throws -> Void
    private let hostname: () -> String?
    private let detectRemoteHost: () -> String?
    private(set) var token: String?
    private(set) var remoteHost: String?
    private(set) var pairingURL: URL?
    private(set) var isReady = false
    private(set) var error: String?

    var enabled: Bool {
        didSet {
            guard enabled != oldValue else { return }
            defaults.set(enabled, forKey: Self.settingKey)
            if enabled { start() } else { stop() }
        }
    }

    init(
        defaults: UserDefaults = .standard, server: IPhoneLimitsServer,
        loadToken: @escaping () throws -> String? = IPhoneShareToken.read,
        saveToken: @escaping (String) throws -> Void = IPhoneShareToken.write,
        hostname: @escaping () -> String? = IPhoneShareToken.hostname,
        remoteHost: @escaping () -> String? = IPhoneShareToken.tailscaleIPv4
    ) {
        self.defaults = defaults
        self.server = server
        self.loadToken = loadToken
        self.saveToken = saveToken
        self.hostname = hostname
        detectRemoteHost = remoteHost
        enabled = defaults.bool(forKey: Self.settingKey)
        if enabled { start() }
    }

    func resetToken() {
        guard enabled, token != nil else { return }
        do {
            let replacement = try generateAndSaveToken()
            server.replaceToken(replacement)
            updatePairing(replacement)
            error = nil
        } catch {
            report(error, message: "Couldn’t reset the pairing token. Your current token still works.")
        }
    }

    func refreshPairingDetails() {
        guard let token else { return }
        updatePairing(token)
    }

    private func start() {
        let saved: String
        do {
            saved = try loadToken() ?? generateAndSaveToken()
        } catch {
            report(error, message: "Couldn’t load the pairing token. Check your login Keychain, then try again.")
            return
        }
        updatePairing(saved)
        do {
            try server.start(token: saved) { [weak self] state in
                self?.listenerChanged(state)
            }
        } catch {
            reportNetworkError(error)
        }
    }

    private func stop() {
        server.stop()
        token = nil
        remoteHost = nil
        pairingURL = nil
        isReady = false
        error = nil
    }

    private func generateAndSaveToken() throws -> String {
        let token = try IPhoneShareToken.generate()
        try saveToken(token)
        return token
    }

    private func updatePairing(_ token: String) {
        self.token = token
        let detectedHost = detectRemoteHost().flatMap { $0.isEmpty ? nil : $0 }
        remoteHost = detectedHost
        pairingURL = hostname().flatMap {
            IPhoneShareToken.pairingURL(host: $0, remoteHost: detectedHost, token: token)
        }
    }

    private func listenerChanged(_ state: NWListener.State) {
        switch state {
        case .ready:
            isReady = true
            error = nil
        case .waiting(let error), .failed(let error):
            isReady = false
            reportNetworkError(error)
        default:
            break
        }
    }

    private func reportNetworkError(_ error: Error) {
        report(error, message: "Couldn’t share on the local network. Check macOS Local Network access and port 6737.")
    }

    private func report(_ error: Error, message: String) {
        self.error = message
        AppLog.error(.localAPI, "iPhone sharing: \(error.localizedDescription)")
    }
}
