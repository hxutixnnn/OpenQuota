import OpenQuotaCore
import SwiftUI

/// The phone's Customize screen, mirroring the Mac's: every provider the Mac knows, in its order, with
/// an enable toggle that writes back to the Mac, drag-to-reorder, and a detail per provider. The
/// display settings live behind one row, matching the Mac's Settings screen.
struct CustomizeView: View {
    let model: ViewerModel
    @Environment(\.dismiss) private var dismiss
    @State private var path: [String] = []

    private var providers: [LimitsLayout.Provider] { model.layout?.providers ?? [] }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(providers) { provider in
                        providerRow(provider)
                    }
                    .onMove { source, destination in
                        model.edit { layout in
                            layout.moveProviders(fromOffsets: source, toOffset: destination)
                        }
                    }
                } footer: {
                    Text("Drag to reorder. Turning a provider off hides it from the dashboard and the widgets.")
                }

                Section {
                    NavigationLink {
                        DisplaySettingsView(model: model)
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Usage Display")
                                Text("Used/Left, reset times, pacing")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "slider.horizontal.3")
                        }
                    }
                } footer: {
                    Text("These change what every row says. The Mac restamps the copy on its next publish.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Customize")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                if let notice = model.notice {
                    NoticeBanner(notice: notice) { model.dismissNotice() }
                        .padding(.horizontal, RowMetrics.pagePadding)
                        .padding(.bottom, 8)
                        .background(Theme.tray)
                }
            }
            .navigationDestination(for: String.self) { providerID in
                CustomizeProviderDetailView(model: model, providerID: providerID)
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func providerRow(_ provider: LimitsLayout.Provider) -> some View {
        HStack(spacing: 10) {
            Button {
                path.append(provider.id)
            } label: {
                HStack(spacing: 10) {
                    ProviderIcon(id: provider.id, size: 18)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(provider.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Text(provider.rows.count == 1 ? "1 metric" : "\(provider.rows.count) metrics")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens this provider's metrics")

            Toggle("", isOn: enabledBinding(provider))
                .labelsHidden()
                .accessibilityLabel("Enable \(provider.displayName)")
            Button {
                path.append(provider.id)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: 28, height: RowMetrics.touchTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Open \(provider.displayName)")
        }
        .padding(.vertical, 2)
        .opacity(provider.enabled ? 1 : 0.55)
    }

    private func enabledBinding(_ provider: LimitsLayout.Provider) -> Binding<Bool> {
        Binding(
            get: { model.layout?.provider(id: provider.id)?.enabled ?? provider.enabled },
            set: { enabled in
                model.edit { $0.setEnabled(enabled, for: provider.id) }
            }
        )
    }
}
