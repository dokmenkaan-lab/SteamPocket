import SwiftUI
import WebKit

struct GameSessionView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var jitManager: JITManager
    @EnvironmentObject var containerManager: ContainerManager
    @EnvironmentObject var gamepadManager: GamepadManager
    @Environment(\.dismiss) private var dismiss

    let session: ActiveGameSession

    enum ViewportMode: String, CaseIterable {
        case console = "Konteyner Konsolu"
        case bridgeDisplay = "noVNC / UTM Ekranı"
    }

    @State private var viewportMode: ViewportMode = .console
    @State private var showVirtualGamepad = true
    @State private var showHUD = true
    @State private var logs: [String] = []
    @State private var reloadToken = UUID()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if viewportMode == .bridgeDisplay {
                BridgeDisplayWebView(urlString: session.container.bridgeDisplayURL, reloadToken: reloadToken)
                    .ignoresSafeArea()
            } else {
                consoleViewport
            }

            if showVirtualGamepad {
                VirtualGamepadOverlay(gamepad: gamepadManager, opacity: viewportMode == .bridgeDisplay ? 0.65 : 0.78)
            }

            // Top HUD bar
            VStack {
                HStack(spacing: 10) {
                    Button {
                        gamepadManager.disconnectBridge()
                        dismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundColor(SPTheme.danger)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        Text(session.game.name)
                            .font(.caption.weight(.bold))
                            .foregroundColor(SPTheme.textPrimary)
                            .lineLimit(1)
                        Text(showHUD ? hudLine : session.container.name)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(SPTheme.accent)
                            .lineLimit(1)
                    }

                    Spacer()

                    Picker("", selection: $viewportMode) {
                        Text("Konsol").tag(ViewportMode.console)
                        Text("Ekran").tag(ViewportMode.bridgeDisplay)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 135)

                    Button {
                        showVirtualGamepad.toggle()
                    } label: {
                        Image(systemName: showVirtualGamepad ? "gamecontroller.fill" : "gamecontroller")
                            .foregroundColor(showVirtualGamepad ? SPTheme.success : SPTheme.textSecondary)
                            .padding(6)
                            .background(SPTheme.surfaceElevated)
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(SPTheme.background.opacity(0.92))
                .overlay(Rectangle().frame(height: 1).foregroundColor(SPTheme.border), alignment: .bottom)

                Spacer()
            }
        }
        .statusBarHidden(true)
        .onAppear {
            runPreflightBootSequence()
            if session.container.backend != .wineBox64 {
                viewportMode = .bridgeDisplay
            }
            gamepadManager.connectBridge(urlString: session.container.bridgeGamepadWSURL)
        }
        .onDisappear {
            gamepadManager.disconnectBridge()
        }
    }

    private var hudLine: String {
        let jitTag = jitManager.snapshot.isJITEnabled ? "JIT:ON" : "JIT:OFF"
        let padTag = gamepadManager.connectedControllers.isEmpty ? "Touch" : "HWPad"
        let ram = String(format: "%.1fGB", jitManager.snapshot.availableMemoryGB > 0 ? jitManager.snapshot.availableMemoryGB : jitManager.snapshot.physicalMemoryGB)
        return "\(jitTag) | \(session.container.resolution.rawValue) | RAM:\(ram) | \(padTag) | \(gamepadManager.lastEventSummary)"
    }

    private var consoleViewport: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Spacer().frame(height: 52)

                HStack(spacing: 8) {
                    StatusBadge(
                        text: jitManager.snapshot.isJITEnabled ? "CS_DEBUGGED Aktif" : "JIT Gerekli",
                        color: jitManager.snapshot.isJITEnabled ? SPTheme.success : SPTheme.warning,
                        icon: "bolt.fill"
                    )
                    StatusBadge(
                        text: containerManager.runtimeStatus.isLocalRuntimeComplete ? "Runtime Hazır" : "Runtime Eksik",
                        color: containerManager.runtimeStatus.isLocalRuntimeComplete ? SPTheme.success : SPTheme.danger,
                        icon: "shippingbox"
                    )
                    if !gamepadManager.connectedControllers.isEmpty {
                        StatusBadge(text: gamepadManager.connectedControllers.first ?? "Kontrolcü", color: SPTheme.accent, icon: "gamecontroller.fill")
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(logs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(line.contains("[HATA]") || line.contains("[UYARI]") ? SPTheme.warning : SPTheme.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
                .background(SPTheme.surface.opacity(0.9))
                .cornerRadius(12)

                HStack(spacing: 10) {
                    if !jitManager.snapshot.isJITEnabled {
                        Button {
                            jitManager.triggerSelectedJITMethod()
                        } label: {
                            Label("StikDebug / JIT Aç", systemImage: "bolt.fill")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(SPTheme.accent)
                                .foregroundColor(.black)
                                .cornerRadius(10)
                        }
                    }

                    Button {
                        viewportMode = .bridgeDisplay
                        reloadToken = UUID()
                    } label: {
                        Label("UTM / noVNC Ekranına Geç", systemImage: "display")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(SPTheme.surfaceElevated)
                            .foregroundColor(SPTheme.textPrimary)
                            .cornerRadius(10)
                    }
                }

                Spacer().frame(height: 210)
            }
            .padding(.horizontal, 16)
        }
    }

    private func runPreflightBootSequence() {
        jitManager.refresh()
        containerManager.refreshRuntimeStatus()

        let snap = jitManager.snapshot
        let rt = containerManager.runtimeStatus
        let containerDir = containerManager.directoryURL(for: session.container)

        var entries: [String] = [
            "[SteamPocket] Oturum başlatılıyor: \(session.game.name) (AppID: \(session.game.appID))",
            "[Konteyner] \(session.container.name) • \(session.container.backend.rawValue)",
            "[Grafik] \(session.container.graphicsDriver.rawValue) • \(session.container.resolution.rawValue) • GPU: \(snap.gpuName)",
            "[Prefix] \(containerDir.path)/env.sh ve launch.sh oluşturuldu.",
            "[PID \(snap.pid)] csops flags=\(snap.csFlagsHex) | get-task-allow=\(snap.hasGetTaskAllow ? "YES" : "NO") | JIT=\(snap.isJITEnabled ? "ENABLED" : "DISABLED")"
        ]

        if let pe = session.peInfo {
            entries.append("[PE Analizi] \(pe.fileName): \(pe.architecture) | \(pe.subsystem)")
            if !pe.detectedFrameworks.isEmpty {
                entries.append("[DLL] \(pe.detectedFrameworks.joined(separator: ", "))")
            }
        } else {
            entries.append("[UYARI] Yerel .exe ikilisi atanmadı. Oyun Detayı üzerinden Documents/Games klasörüne .exe seçebilirsiniz.")
        }

        if !snap.isJITEnabled {
            entries.append("[UYARI] iOS JIT kapalı (CS_DEBUGGED=0). Box64/QEMU dinamik çevirisi için StikDebug veya AltJIT etkinleştirin.")
        } else {
            entries.append("[OK] JIT aktif! MAP_JIT testi: \(snap.mapJITProbeSucceeded ? "BAŞARILI" : "KISITLI").")
        }

        if !rt.isLocalRuntimeComplete {
            entries.append("[UYARI] Documents/Runtimes içinde yerel Wine/Box64/RootFS paketi bulunamadı.")
            entries.append("[BİLGİ] Alternatif: Konteynerler sekmesinden 'steampocket-utm-bootstrap.sh' betiğini UTM Linux VM içinde çalıştırıp üstten 'Ekran' (noVNC) moduna geçebilirsiniz.")
        } else {
            entries.append("[OK] Yerel Runtime paketi tespit edildi (\(rt.formattedSize)). launch.sh yürütme bağlamı hazır.")
        }

        entries.append("[Köprü] Display: \(session.container.bridgeDisplayURL)")
        entries.append("[Köprü] Gamepad WS: \(session.container.bridgeGamepadWSURL)")
        logs = entries
    }
}

private struct BridgeDisplayWebView: UIViewRepresentable {
    let urlString: String
    let reloadToken: UUID

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        loadTarget(in: webView)
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastToken != reloadToken {
            context.coordinator.lastToken = reloadToken
            loadTarget(in: uiView)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(lastToken: reloadToken)
    }

    private func loadTarget(in webView: WKWebView) {
        guard let url = URL(string: urlString) else { return }
        webView.load(URLRequest(url: url))
    }

    final class Coordinator {
        var lastToken: UUID
        init(lastToken: UUID) {
            self.lastToken = lastToken
        }
    }
}
