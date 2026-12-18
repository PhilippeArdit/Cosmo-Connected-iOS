import SwiftUI

@main
struct CosmoConnectedApp: App {
    @StateObject private var appModel = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appModel)
                .environmentObject(appModel.ble)
                .environmentObject(appModel.tripTracker)
                .tint(CosmoTheme.controlActive)
        }
    }
}
