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
