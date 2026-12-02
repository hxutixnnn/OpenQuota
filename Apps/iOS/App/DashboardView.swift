import SwiftUI

struct DashboardView: View {
    let model: ViewerModel
    @State private var confirmUnpair = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    if let error = model.error { StatusBanner(error: error, hasData: model.loaded != nil) }
                    if let loaded = model.loaded {
                        ForEach(loaded.snapshot.providerRows) { ProviderCard(provider: $0) }
                        ForEach(loaded.snapshot.errors, id: \.providerID) { failure in
                            Label("\(failure.providerID.capitalized): \(failure.message)", systemImage: "exclamationmark.triangle")
                                .font(.footnote).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Text(updatedText(loaded)).font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
                    } else if model.error == nil {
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
                        Button("Pair Again", systemImage: "qrcode.viewfinder") { confirmUnpair = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .confirmationDialog("Forget this Mac?", isPresented: $confirmUnpair, titleVisibility: .visible) {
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
    let hasData: Bool

    var body: some View {
        Label(hasData ? "\(error.message) Showing the last update." : error.message, systemImage: "wifi.exclamationmark")
            .font(.footnote)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct ProviderCard: View {
    let provider: ProviderRows

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(provider.name).font(.headline)
                if let plan = provider.plan {
                    Text(plan).font(.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.fill.tertiary, in: Capsule())
                }
                Spacer()
                if provider.stale { Image(systemName: "clock.badge.exclamationmark").foregroundStyle(.orange) }
            }
            ForEach(provider.rows) { row in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(row.title).font(.subheadline)
                        Spacer()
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
