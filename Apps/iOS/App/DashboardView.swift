import SwiftUI

struct DashboardView: View {
    let model: ViewerModel
    @State private var confirmUnpair = false
    @State private var editRemote = false
    @State private var remoteText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let error = model.error, model.loaded != nil {
                        StatusBanner(error: error) { confirmUnpair = true }
                    }
                    if let loaded = model.loaded {
                        if loaded.snapshot.providerRows.isEmpty {
                            ContentUnavailableView("No Providers Yet", systemImage: "tray",
                                description: Text("Turn on a provider in OpenQuota on your Mac."))
                        }
                        ForEach(loaded.snapshot.providerRows) { ProviderCard(provider: $0) }
                        ForEach(loaded.snapshot.errors, id: \.providerID) { failure in
                            Label("\(failure.providerID.capitalized): \(failure.message)", systemImage: "exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Text(updatedText(loaded)).font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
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
            .refreshable { await model.refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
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
            .confirmationDialog("Forget This Mac?", isPresented: $confirmUnpair, titleVisibility: .visible) {
                Button("Forget Mac", role: .destructive) { model.unpair() }
            }
        }
        .task { await model.refresh() }
    }

    private func updatedText(_ loaded: LoadedSnapshot) -> String {
        let time = loaded.fetchedAt.formatted(.relative(presentation: .named))
        return loaded.isCached ? "Offline. Last updated \(time)" : "Updated \(time)"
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

private struct ProviderCard: View {
    let provider: ProviderRows
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(provider.name).font(.headline)
                if let plan = provider.plan { Text(plan).font(.subheadline).foregroundStyle(.secondary) }
                Spacer()
                if provider.stale { Image(systemName: "clock.badge.exclamationmark").foregroundStyle(.orange) }
            }
            ForEach(provider.rows) { row in
                VStack(alignment: .leading, spacing: 6) {
                    let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                    layout {
                        Text(row.title).font(.subheadline)
                        if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                        Text(row.headline).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if row.fractionUsed != nil { QuotaBar(row: row) }
                    if let reset = row.resetText { Text(reset).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}
