import SwiftUI

/// Reorder providers and choose which ones the dashboard and the All Providers widget show.
struct CustomizeView: View {
    let model: ViewerModel
    @Environment(\.dismiss) private var dismiss

    private var providers: [ProviderRows] {
        model.layout.arranged(model.loaded?.snapshot.providerRows ?? [])
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(providers) { provider in
                        Toggle(isOn: visibility(provider.id)) {
                            Label { Text(provider.name) } icon: { ProviderIcon(id: provider.id, size: 20).foregroundStyle(.primary) }
                        }
                    }
                    .onMove(perform: move)
                } footer: {
                    Text("Drag to reorder. Hidden providers are also left out of the widgets.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Customize Panel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { model.updateLayout { $0.order = []; $0.hidden = [] } }
                        .disabled(model.layout.order.isEmpty && model.layout.hidden.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

    private func visibility(_ id: String) -> Binding<Bool> {
        Binding(
            get: { !model.layout.hidden.contains(id) },
            set: { shown in model.updateLayout { if shown { $0.hidden.remove(id) } else { $0.hidden.insert(id) } } }
        )
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ids = providers.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        model.updateLayout { $0.order = ids }
    }
}
