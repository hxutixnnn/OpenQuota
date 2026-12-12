import OpenQuotaCore
import SwiftUI

/// The dashboard: the Mac popover's provider sections in the Mac's order, each card drawn from the
/// layout's finished copy. The phone no longer derives its own row order, visibility or Always/On
/// Demand split; `layout.providers` carries all of that.
///
/// Tap a card or row to open its Customize detail, or press and hold for the context menu.
/// Only the provider list in Customize changes provider order.
struct DashboardView: View {
    let model: ViewerModel
    @State private var confirmUnpair = false
    @State private var editRemote = false
    @State private var remoteText = ""
    @State private var showCustomize = false
    @State private var refreshed = 0
    @State private var route: [CustomizeRoute] = []

    private var providers: [LimitsLayout.Provider] { model.layout?.enabledProviders ?? [] }

    /// One provider's Customize detail, pushed from a card tap.
    private struct CustomizeRoute: Hashable { let providerID: String }

    var body: some View {
        NavigationStack(path: $route) {
            ScrollView {
                VStack(alignment: .leading, spacing: RowMetrics.sectionSpacing) {
                    if let notice = model.notice {
                        NoticeBanner(notice: notice) { model.dismissNotice() }
                    }
                    if let error = model.error, error != .unreachable, model.loaded != nil {
                        StatusBanner(error: error) { confirmUnpair = true }
                    }
                    if let loaded = model.loaded {
                        StatusStrip(loaded: loaded, providerCount: providers.count)
                        content(loaded)
                    } else if let error = model.error {
                        ContentUnavailableView {
                            Label(error.title, systemImage: error.symbol)
                        } description: {
                            Text(error.message)
                        } actions: {
                            Button("Retry") { Task { await model.refresh() } }.buttonStyle(.borderedProminent)
                            Button("Pair Again") { confirmUnpair = true }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                    }
                }
                .padding(.horizontal, RowMetrics.pagePadding)
                .padding(.vertical, 12)
            }
            .background(Theme.tray)
            .navigationTitle("OpenQuota")
            .refreshable {
                await model.refresh()
                refreshed += 1
            }
            .sensoryFeedback(.success, trigger: refreshed)
            .navigationDestination(for: CustomizeRoute.self) { route in
                CustomizeProviderDetailView(model: model, providerID: route.providerID)
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if model.isSaving {
                        ProgressView().controlSize(.small).accessibilityLabel("Saving Layout")
                    }
                    Menu {
                        Button("Customize", systemImage: "slider.horizontal.3") { showCustomize = true }
                        Button("Remote Host", systemImage: "network") {
                            remoteText = model.pairing?.remoteHost ?? ""
                            editRemote = true
                        }
                        Button("Pair Again", systemImage: "qrcode.viewfinder") { confirmUnpair = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Menu")
                }
            }
            .alert("Remote Host", isPresented: $editRemote) {
                TextField("100.x.y.z or mac.ts.net", text: $remoteText)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Save") { model.setRemoteHost(remoteText) }
                if model.pairing?.remoteHost != nil {
                    Button("Clear", role: .destructive) { model.setRemoteHost("") }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Used when your Mac isn't reachable over Wi-Fi, for example through Tailscale.")
            }
            .sheet(isPresented: $showCustomize) { CustomizeView(model: model) }
            .confirmationDialog("Forget This Mac?", isPresented: $confirmUnpair, titleVisibility: .visible) {
                Button("Forget Mac", role: .destructive) { model.unpair() }
            }
        }
        .task { await model.refresh() }
    }

    @ViewBuilder
    private func content(_ loaded: LoadedSnapshot) -> some View {
        if model.layout == nil {
            ContentUnavailableView(
                "No Layout Yet",
                systemImage: "rectangle.3.group",
                description: Text("Refresh to read your Mac's dashboard layout.")
            )
        } else if providers.isEmpty {
            ContentUnavailableView(
                "No Providers Shown",
                systemImage: "eye.slash",
                description: Text("Turn one on in Customize.")
            )
        }
        ForEach(providers) { provider in
            ProviderCard(
                provider: provider,
                plan: loaded.snapshot.providers[provider.id]?.plan,
                stale: loaded.snapshot.providers[provider.id]?.stale ?? false,
                isExpanded: model.isExpanded(provider.id),
                onToggleExpanded: { model.toggleExpanded(provider.id) },
                onCustomize: { openCustomize(provider.id) },
                onHideProvider: { model.edit { $0.setEnabled(false, for: provider.id) } },
                onRefresh: { Task { await model.refresh() } },
                onHideRow: { row in model.edit { $0.setRowEnabled(false, rowID: row.id, in: provider.id) } },
                onToggleRowPin: { row in togglePin(row, in: provider.id) }
            )
        }
        ForEach(loaded.snapshot.errors, id: \.providerID) { failure in
            Label("\(failure.providerID.capitalized): \(failure.message)", systemImage: "exclamationmark.triangle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if loaded.isCached, let route = SharedStore.lastLiveRoute {
            Text("Last live update came over \(route.label).")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
    }

    // MARK: - Card actions

    /// Pushes one provider's Customize detail. A tap is the phone's stand-in for the Mac's
    /// "Customize…" menu item, so the row you tapped is the row you land on.
    private func openCustomize(_ providerID: String) {
        route.append(CustomizeRoute(providerID: providerID))
    }

    /// Stars or unstars a row, holding the same two-per-provider cap the Mac enforces.
    private func togglePin(_ row: LimitsLayout.Row, in providerID: String) {
        if row.pinned {
            model.edit { $0.setPinned(false, rowID: row.id, in: providerID) }
        } else if model.layout?.pinnedCount(in: providerID) ?? 0 >= 2 {
            model.showPinCap()
        } else {
            model.edit { $0.setPinned(true, rowID: row.id, in: providerID) }
        }
    }

}

private struct StatusStrip: View {
    let loaded: LoadedSnapshot
    let providerCount: Int

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout())
        layout {
            Label(loaded.statusText, systemImage: loaded.route.symbol)
                .font(.caption.weight(.medium)).lineLimit(1)
                .foregroundStyle(loaded.isCached ? Color.orange : Color.secondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background((loaded.isCached ? Color.orange : Color.secondary).opacity(0.14), in: Capsule())
            if !dynamicTypeSize.isAccessibilitySize { Spacer() }
            Text(providerCount == 1 ? "1 provider" : "\(providerCount) providers")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct StatusBanner: View {
    let error: LimitsError
    let pairAgain: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("\(error.message) Showing the last update.")
            } icon: {
                Image(systemName: error.symbol).foregroundStyle(.orange)
            }
            if error == .unauthorized { Button("Pair Again", action: pairAgain).font(.footnote.weight(.semibold)) }
        }
        .font(.footnote)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }
}
