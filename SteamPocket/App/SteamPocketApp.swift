import SwiftUI

@main
struct SteamPocketApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(appState)
                .environmentObject(appState.jitManager)
                .environmentObject(appState.containerManager)
                .environmentObject(appState.gamepadManager)
                .preferredColorScheme(.dark)
                .fullScreenCover(item: $appState.activeSession) { session in
                    GameSessionView(session: session)
                        .environmentObject(appState)
                        .environmentObject(appState.jitManager)
                        .environmentObject(appState.containerManager)
                        .environmentObject(appState.gamepadManager)
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .active {
                        appState.jitManager.refresh()
                        appState.containerManager.refreshRuntimeStatus()
                        appState.gamepadManager.refreshConnectedControllers()
                    }
                }
                .onOpenURL { url in
                    // Handle steampocket:// deep links (e.g. returning from StikDebug / SideStore)
                    appState.jitManager.refresh()
                    if url.host == "jit" {
                        appState.selectedTab = 1
                    }
                }
        }
    }
}
