import SwiftUI

struct RootView: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        Group {
            if appModel.preferences.hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingView()
            }
        }
        .fullScreenCover(isPresented: $appModel.showCrashAlert) {
            CrashAlertView()
                .environmentObject(appModel)
                .environmentObject(appModel.ble)
        }
    }
}

struct MainTabView: View {
    @EnvironmentObject private var appModel: AppModel

    var body: some View {
        TabView(selection: $appModel.selectedTab) {
            HomeView()
                .tabItem { Label("Accueil", systemImage: "house.fill") }
                .tag(AppModel.AppTab.home)

            DevicesView()
                .tabItem { Label("Mes Cosmo", systemImage: "lightbulb.max.fill") }
                .tag(AppModel.AppTab.devices)

            GoView()
                .tabItem { Label("Go", systemImage: "bicycle") }
                .tag(AppModel.AppTab.go)

            AngelsView()
                .tabItem { Label("Anges", systemImage: "heart.fill") }
                .tag(AppModel.AppTab.angels)

            MoreView()
                .tabItem { Label("Plus", systemImage: "ellipsis.circle.fill") }
                .tag(AppModel.AppTab.more)
        }
    }
}
