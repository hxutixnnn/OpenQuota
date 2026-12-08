import OpenQuotaCore
import SwiftUI

/// Everything about the Home Screen rectangular widget lives here, not in Edit Widget: a live preview,
/// the Combine or Focus mode, and what each shows. Every change is saved to the App Group and redraws
/// the widget straight away.
struct RectangularWidgetSettingsView: View {
    let model: ViewerModel

    private var config: RectangularWidgetConfig { model.rectangularWidget }

    private var providers: [ProviderRows] {
        model.loaded?.snapshot.widgetProviders(layout: model.layout) ?? []
    }

    var body: some View {
        Form {
            Section { preview }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())

            Section {
                Picker("Widget Mode", selection: modeBinding) {
                    Text("Combine").tag(RectangularWidgetConfig.Mode.combine)
                    Text("Focus").tag(RectangularWidgetConfig.Mode.focus)
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Widget Mode")
            }

            if config.mode == .combine { combineSection } else { focusSection }
        }
        .navigationTitle("Rectangular Widget")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Preview

    private var preview: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.2, green: 0.36, blue: 0.62), Color(red: 0.47, green: 0.55, blue: 0.75)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            Group {
                if providers.isEmpty {
                    Text("Pair with your Mac to preview the widget.").font(.footnote).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    OverviewWidgetContent(providers: providers, config: config, loaded: model.loaded) {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 158, maxHeight: 158, alignment: .topLeading)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(14)
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Widget preview")
    }

    // MARK: Combine

    private var combineSection: some View {
        let selected = Set(config.combined(from: providers).map(\.id))
        return Section {
            ForEach(providers) { provider in
                let isOn = selected.contains(provider.id)
                Toggle(isOn: combineBinding(provider.id, current: selected)) {
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(provider.name).lineLimit(1)
                            if !provider.hasPercentMeter {
                                Text("No percentage meter").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        ProviderIcon(id: provider.id, size: 20).foregroundStyle(.primary)
                    }
                }
                .disabled(isOn ? selected.count <= 1 : selected.count >= RectangularWidgetConfig.maxCombined)
            }
        } header: {
            Text("Providers (Up To \(RectangularWidgetConfig.maxCombined) Shown)")
        } footer: {
            Text("At least one provider stays on. Drag in Customize to reorder or hide providers. Updates your Home Screen rectangular widget immediately.")
        }
    }

    private func combineBinding(_ id: String, current: Set<String>) -> Binding<Bool> {
        Binding(
            get: { current.contains(id) },
            set: { on in
                model.editRectangularWidget { config in
                    var ids = providers.map(\.id).filter { current.contains($0) }
                    if on { if !ids.contains(id) { ids.append(id) } } else { ids.removeAll { $0 == id } }
                    config.combineProviders = ids
                }
            }
        )
    }

    // MARK: Focus

    private var focusSection: some View {
        Section {
            Picker(selection: focusProviderBinding) {
                ForEach(providers) { provider in
                    Text(provider.name).tag(provider.id)
                }
            } label: {
                Label { Text("Provider") } icon: {
                    ProviderIcon(id: config.focused(from: providers)?.id ?? "", size: 20).foregroundStyle(.primary)
                }
            }
            .pickerStyle(.navigationLink)

            VStack(alignment: .leading, spacing: 8) {
                Text("Trackers Shown")
                Picker("Trackers Shown", selection: trackersBinding) {
                    Text("1").tag(1)
                    Text("2").tag(2)
                    Text("3").tag(3)
                    Text("All").tag(RectangularWidgetConfig.allTrackers)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(.vertical, 2)

            Toggle("Show Reset Countdown", isOn: showResetBinding)
        } header: {
            Text("Focused Provider")
        } footer: {
            Text("Focuses the rectangular widget on one provider's bars with full reset timers.")
        }
    }

    // MARK: Bindings

    private var modeBinding: Binding<RectangularWidgetConfig.Mode> {
        Binding(get: { config.mode }, set: { value in model.editRectangularWidget { $0.mode = value } })
    }

    private var focusProviderBinding: Binding<String> {
        Binding(
            get: { config.focused(from: providers)?.id ?? "" },
            set: { value in model.editRectangularWidget { $0.focusProvider = value } }
        )
    }

    private var trackersBinding: Binding<Int> {
        Binding(get: { config.focusTrackers }, set: { value in model.editRectangularWidget { $0.focusTrackers = value } })
    }

    private var showResetBinding: Binding<Bool> {
        Binding(get: { config.showReset }, set: { value in model.editRectangularWidget { $0.showReset = value } })
    }
}
