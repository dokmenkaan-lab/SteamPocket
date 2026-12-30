import SwiftUI
import UIKit

struct MainTabView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var jitManager: JITManager

    var body: some View {
        TabView(selection: $appState.selectedTab) {
            LibraryView()
                .tabItem {
                    Label("Kütüphane", systemImage: "square.grid.2x2.fill")
                }
                .tag(0)

            JITDashboardView()
                .tabItem {
                    Label("JIT & Motor", systemImage: jitManager.snapshot.isJITEnabled ? "bolt.circle.fill" : "bolt.slash.circle")
                }
                .tag(1)

            ContainersView()
                .tabItem {
                    Label("Konteynerler", systemImage: "shippingbox.fill")
                }
                .tag(2)

            SettingsView()
                .tabItem {
                    Label("Ayarlar", systemImage: "gearshape.fill")
                }
                .tag(3)
        }
        .tint(SPTheme.accent)
        .onAppear {
            let appearance = UITabBarAppearance()
            appearance.configureWithOpaqueBackground()
            appearance.backgroundColor = UIColor(SPTheme.background)
            UITabBar.appearance().standardAppearance = appearance
            UITabBar.appearance().scrollEdgeAppearance = appearance

            let navAppearance = UINavigationBarAppearance()
            navAppearance.configureWithOpaqueBackground()
            navAppearance.backgroundColor = UIColor(SPTheme.background)
            navAppearance.titleTextAttributes = [.foregroundColor: UIColor(SPTheme.textPrimary)]
            navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor(SPTheme.textPrimary)]
            UINavigationBar.appearance().standardAppearance = navAppearance
            UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
        }
    }
}
