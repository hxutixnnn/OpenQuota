import SwiftUI
import WidgetKit

@main
struct OpenQuotaApp: App {
    @State private var model = ViewerModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            Group {
                if model.pairing == nil {
                    PairingView(model: model)
                } else {
                    DashboardView(model: model)
                }
            }
            .onOpenURL { url in
                if let pairing = Pairing(link: url.absoluteString) {
                    Task { if await model.validate(pairing) == nil { model.pair(pairing) } }
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
    }
}

@MainActor
@Observable
final class ViewerModel {
    private(set) var pairing = SharedStore.pairing
    private(set) var loaded = LimitsClient.cached()
    private(set) var error: LimitsError?
    private(set) var isRefreshing = false
    private(set) var layout = ProviderLayout.stored

    func pair(_ pairing: Pairing) {
        SharedStore.pairing = pairing
        self.pairing = pairing
        loaded = nil
        error = nil
        Task { await refresh() }
    }

    func unpair() {
        SharedStore.pairing = nil
        pairing = nil
        loaded = nil
        error = nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    func refresh() async {
        guard let pairing, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            loaded = try await LimitsClient.fetch(pairing)
            error = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch let failure as LimitsError {
            error = failure
        } catch {
            self.error = .invalidResponse
        }
    }

    func updateLayout(_ change: (inout ProviderLayout) -> Void) {
        change(&layout)
        layout.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func setRemoteHost(_ remote: String) {
        guard var updated = pairing else { return }
        let trimmed = remote.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.remoteHost = trimmed.isEmpty ? nil : trimmed
        SharedStore.pairing = updated
        pairing = updated
        Task { await refresh() }
    }

    /// Checks a candidate pairing before saving it so a typo never replaces a working one.
    func validate(_ candidate: Pairing) async -> LimitsError? {
        do {
            _ = try await LimitsClient.fetch(candidate)
            return nil
        } catch let failure as LimitsError {
            return failure
        } catch {
            return .invalidResponse
        }
    }
}
