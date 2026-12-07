import OpenQuotaCore
import SwiftUI

/// The Mac's Settings > Usage Display, on the phone: the three values that change what a row says.
/// Each change is one immediate `PUT /v1/layout`; the Mac owns the values and restamps the row copy.
struct DisplaySettingsView: View {
    let model: ViewerModel

    private var settings: LimitsLayout.Settings? { model.layout?.settings }

    var body: some View {
        Form {
            Section {
                Picker("Show Usage As", selection: meterStyle) {
                    Text("Used").tag("used")
                    Text("Left").tag("remaining")
                }
                .pickerStyle(.segmented)

                Picker("Reset Times", selection: resetDisplay) {
                    Text("Countdown").tag("relative")
                    Text("Exact Time").tag("absolute")
                }
                .pickerStyle(.segmented)

                Toggle("Always Show Pacing", isOn: alwaysShowPacing)
            } header: {
                Text("Usage Display")
            } footer: {
                Text("Show how you're pacing on every metric, not just ones near their limit.")
            }
        }
        .navigationTitle("Usage Display")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(settings == nil)
    }

    private var meterStyle: Binding<String> {
        Binding(
            get: { settings?.meterStyle ?? "remaining" },
            set: { value in
                model.edit { layout in
                    guard layout.settings.meterStyle != value else { return false }
                    layout.settings.meterStyle = value
                    return true
                }
            }
        )
    }

    private var resetDisplay: Binding<String> {
        Binding(
            get: { settings?.resetDisplay ?? "relative" },
            set: { value in
                model.edit { layout in
                    guard layout.settings.resetDisplay != value else { return false }
                    layout.settings.resetDisplay = value
                    return true
                }
            }
        )
    }

    private var alwaysShowPacing: Binding<Bool> {
        Binding(
            get: { settings?.alwaysShowPacing ?? false },
            set: { value in
                model.edit { layout in
                    guard layout.settings.alwaysShowPacing != value else { return false }
                    layout.settings.alwaysShowPacing = value
                    return true
                }
            }
        )
    }
}
