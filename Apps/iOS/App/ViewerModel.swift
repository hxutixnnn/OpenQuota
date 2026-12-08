import Foundation
import Observation
import OpenQuotaCore
import WidgetKit

/// A transient line above the content: the 409 recovery, a refusal, or a pin-cap denial. The message
/// is what happened; the detail says what it means for the edit the user just made.
struct LayoutNotice: Identifiable, Equatable {
    enum Tone: Equatable { case info, notice }

    let id = UUID()
    let message: String
    let detail: String?
    let tone: Tone
}

/// Pairing, the last snapshot and the Mac's layout. Layout edits are optimistic, serialized, and sent
/// as the whole `LimitsLayout` the phone decoded with the user's change applied. The Mac owns the
/// revision: a 409 means the snapshot is behind, so the model refetches and surfaces that instead of
/// retrying the same body.
///
/// Card expansion is the one thing that stays on this device: the phone remembers which cards it has
/// open, starts from the Mac's caret state the first time it sees a provider, and never writes that
/// back, so opening a card here never moves the Mac's popover.
@MainActor
@Observable
final class ViewerModel {
    private(set) var pairing: Pairing?
    private(set) var loaded: LoadedSnapshot?
    private(set) var layout: LimitsLayout?
    private(set) var error: LimitsError?
    private(set) var isRefreshing = false
    private(set) var isSaving = false
    private(set) var notice: LayoutNotice?
    private(set) var rectangularWidget = SharedStore.rectangularWidget
    /// Which cards this phone has open, by provider id.
    private(set) var expandedProviders: [String: Bool]

    private var writeChain: Task<Void, Never>?
    private var writeScheduled = false
    private var editGeneration = 0

    init() {
        pairing = SharedStore.pairing
        expandedProviders = SharedStore.expandedProviders
        let cached = LimitsClient.cached()
        loaded = cached
        layout = cached?.snapshot.layout ?? SharedStore.cachedLayout
    }

    /// Whether this card is open on the phone. Until the phone has a choice of its own, it follows the
    /// Mac's published caret state so the first paint matches.
    func isExpanded(_ providerID: String) -> Bool {
        expandedProviders[providerID] ?? layout?.provider(id: providerID)?.expanded ?? false
    }

    /// Opens or closes one card on this phone only — a local preference, never a layout write.
    func setExpanded(_ expanded: Bool, for providerID: String) {
        guard isExpanded(providerID) != expanded else { return }
        expandedProviders[providerID] = expanded
        SharedStore.expandedProviders = expandedProviders
    }

    func toggleExpanded(_ providerID: String) {
        setExpanded(!isExpanded(providerID), for: providerID)
    }

    /// Saves a change to the rectangular widget's settings and redraws the Home Screen widget.
    func editRectangularWidget(_ change: (inout RectangularWidgetConfig) -> Void) {
        var updated = rectangularWidget
        change(&updated)
        guard updated != rectangularWidget else { return }
        rectangularWidget = updated
        SharedStore.rectangularWidget = updated
        WidgetCenter.shared.reloadAllTimelines()
    }

    func pair(_ pairing: Pairing) {
        SharedStore.pairing = pairing
        self.pairing = pairing
        loaded = nil
        layout = nil
        error = nil
        notice = nil
        Task { await refresh() }
    }

    func unpair() {
        SharedStore.pairing = nil
        pairing = nil
        loaded = nil
        layout = nil
        error = nil
        notice = nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    func refresh() async {
        guard let pairing, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let live = try await LimitsClient.fetch(pairing)
            loaded = live
            error = nil
            if let macLayout = live.snapshot.layout {
                layout = macLayout
                seedExpansion(from: macLayout)
                SharedStore.cacheLayout(macLayout)
            } else if layout == nil {
                // A Mac that predates the layout contract: keep the dashboard usable, never blank.
                layout = SharedStore.cachedLayout ?? LimitsLayout.legacy(from: live.snapshot)
            }
            WidgetCenter.shared.reloadAllTimelines()
        } catch let failure as LimitsError {
            error = failure
            if layout == nil { layout = SharedStore.cachedLayout }
        } catch {
            self.error = .invalidResponse
        }
    }

    /// Adopts the Mac's caret state for providers this phone has never opened or closed itself.
    private func seedExpansion(from layout: LimitsLayout) {
        var seeded = expandedProviders
        for provider in layout.providers where seeded[provider.id] == nil {
            seeded[provider.id] = provider.expanded
        }
        guard seeded != expandedProviders else { return }
        expandedProviders = seeded
        SharedStore.expandedProviders = seeded
    }

    // MARK: - Layout edits

    /// Applies an edit locally, then PUTs the whole layout. The closure returns whether anything
    /// actually changed so a no-op tap never writes.
    func edit(_ change: (inout LimitsLayout) -> Bool) {
        guard var current = layout, change(&current) else { return }
        layout = current
        editGeneration += 1
        SharedStore.cacheLayout(current)
        WidgetCenter.shared.reloadAllTimelines()
        scheduleWrite()
    }

    func dismissNotice() {
        notice = nil
    }

    func showPinCap() {
        notice = LayoutNotice(
            message: "Up to 2 stars per provider",
            detail: "Unstar one of this provider's metrics first.",
            tone: .notice
        )
    }

    private func scheduleWrite() {
        guard !writeScheduled else { return }
        writeScheduled = true
        let previous = writeChain
        writeChain = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            self.writeScheduled = false
            await self.writeCurrentLayout()
        }
    }

    private func writeCurrentLayout() async {
        guard let pairing, let candidate = layout else { return }
        isSaving = true
        defer { isSaving = false }
        let generation = editGeneration
        do {
            let updated = try await LimitsClient.writeLayout(candidate, pairing: pairing)
            if editGeneration == generation {
                layout = updated
            } else if var merged = layout {
                // Edits landed while this write was in flight. Keep them, but move the revision
                // forward so the queued write is not stale.
                merged.revision = updated.revision
                layout = merged
            }
            if let layout { SharedStore.cacheLayout(layout) }
            notice = nil
            WidgetCenter.shared.reloadAllTimelines()
        } catch let failure as LayoutWriteError {
            await handle(failure)
        } catch {
            await handle(.invalidResponse)
        }
    }

    private func handle(_ failure: LayoutWriteError) async {
        switch failure {
        case .staleRevision:
            await refresh()
            notice = LayoutNotice(
                message: "The Mac changed; pulled the latest.",
                detail: "Your change wasn't applied. Review the new layout and try again.",
                tone: .notice
            )
        case .rejected:
            await refresh()
            notice = LayoutNotice(
                message: failure.message,
                detail: "Nothing was changed on your Mac.",
                tone: .notice
            )
        case .unauthorized:
            await refresh()
            notice = LayoutNotice(message: failure.message, detail: nil, tone: .notice)
        case .unreachable, .invalidResponse:
            notice = LayoutNotice(message: failure.message, detail: nil, tone: .notice)
        }
    }

    // MARK: - Pairing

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
