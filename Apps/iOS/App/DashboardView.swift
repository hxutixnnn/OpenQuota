import SwiftUI

struct DashboardView: View {
    let model: ViewerModel
    @State private var confirmUnpair = false
    @State private var editRemote = false
    @State private var remoteText = ""
    @State private var showCustomize = false
    @State private var refreshed = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let error = model.error, error != .unreachable, model.loaded != nil {
                        StatusBanner(error: error) { confirmUnpair = true }
                    }
                    if let loaded = model.loaded {
                        let providers = model.layout.visible(loaded.snapshot.providerRows)
                        StatusStrip(loaded: loaded, providers: providers)
                        if loaded.snapshot.providerRows.isEmpty {
                            ContentUnavailableView("No Providers Yet", systemImage: "tray",
                                description: Text("Turn on a provider in OpenQuota on your Mac."))
                        } else if providers.isEmpty {
                            ContentUnavailableView("All Providers Hidden", systemImage: "eye.slash",
                                description: Text("Turn some back on in Customize Panel."))
                        }
                        ForEach(providers) { provider in
                            ProviderCard(provider: provider, isCollapsed: model.layout.collapsed.contains(provider.id)) {
                                model.updateLayout {
                                    if !$0.collapsed.insert(provider.id).inserted { $0.collapsed.remove(provider.id) }
                                }
                            }
                        }
                        ForEach(loaded.snapshot.errors, id: \.providerID) { failure in
                            Label("\(failure.providerID.capitalized): \(failure.message)", systemImage: "exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if loaded.isCached, let route = SharedStore.lastLiveRoute {
                            Text("Last live update came over \(route.label).").font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
                        }
                    } else if let error = model.error {
                        ContentUnavailableView {
                            Label(error.title, systemImage: error.symbol)
                        } description: {
                            Text(error.message)
                        } actions: {
                            Button("Retry") { Task { await model.refresh() } }.buttonStyle(.borderedProminent)
                            Button("Pair Again") { confirmUnpair = true }
                        }
                    } else {
                        ProgressView().padding(.top, 80)
                    }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("OpenQuota")
            .refreshable {
                await model.refresh()
                refreshed += 1
            }
            .sensoryFeedback(.success, trigger: refreshed)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Customize Panel", systemImage: "slider.horizontal.3") { showCustomize = true }
                        Button("Remote Host", systemImage: "network") {
                            remoteText = model.pairing?.remoteHost ?? ""
                            editRemote = true
                        }
                        Button("Pair Again", systemImage: "qrcode.viewfinder") { confirmUnpair = true }
                    } label: { Image(systemName: "ellipsis.circle") }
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
}

private struct StatusStrip: View {
    let loaded: LoadedSnapshot
    let providers: [ProviderRows]

    private var depleted: Int { providers.filter(\.isDepleted).count }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout())
        layout {
            Label(loaded.statusText, systemImage: loaded.route.symbol)
                .font(.caption.weight(.medium)).lineLimit(1)
                .foregroundStyle(loaded.isCached ? Color.orange : Color.secondary)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background((loaded.isCached ? Color.orange : Color.secondary).opacity(0.14), in: Capsule())
            if !dynamicTypeSize.isAccessibilitySize { Spacer() }
            if !providers.isEmpty {
                Text(depleted == 0 ? "\(providers.count) active" : "\(providers.count - depleted) active · \(depleted) depleted")
                    .font(.caption).lineLimit(2).foregroundStyle(depleted == 0 ? Color.secondary : QuotaSeverity.critical.color)
            }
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
