import MWDATCore
import SwiftUI

@main
struct GlassBridgeApp: App {
    @State private var model: AppModel

    init() {
        var wearablesError: String?
        do {
            try Wearables.configure()
        } catch {
            wearablesError = "Glasses SDK failed to start: \(error.localizedDescription)"
        }
        _model = State(initialValue: AppModel(wearablesError: wearablesError))
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .onOpenURL { url in
                    model.handleIncomingURL(url)
                }
        }
    }
}
