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
        case console = "Konsol"
        case bridgeDisplay = "Ekran"
    }

    enum OverlayMode: String, CaseIterable {
        case gamepad = "Oyun Kolu"
        case trackpad = "Fare & Klavye"
        case hidden = "Gizli"
    }

    @State private var viewportMode: ViewportMode = .console
    @State private var overlayMode: OverlayMode = .gamepad
    @State private var overlayOpacity: Double = 0.72
    @State private var showQuickDrawer = false
    @State private var logs: [String] = []
    @State private var reloadToken = UUID()
    @State private var lastDragLocation: CGPoint?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if viewportMode == .bridgeDisplay {
                BridgeDisplayWebView(urlString: session.container.bridgeDisplayURL, reloadToken: reloadToken)
                    .ignoresSafeArea()
            } else {
                consoleViewport
            }

            if overlayMode == .gamepad {
                VirtualGamepadOverlay(gamepad: gamepadManager, opacity: overlayOpacity)
            } else if overlayMode == .trackpad {
                trackpadAndKeyboardOverlay
            }

            // Top HUD bar + optional Quick Drawer
            VStack(spacing: 0) {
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
                        Text(hudLine)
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
                    .frame(width: 132)

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showQuickDrawer.toggle()
                        }
                    } label: {
                        Image(systemName: showQuickDrawer ? "slider.horizontal.below.rectangle" : "slider.horizontal.3")
                            .foregroundColor(SPTheme.accent)
                            .padding(6)
                            .background(SPTheme.surfaceElevated)
                            .clipShape(Circle())
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(SPTheme.background.opacity(0.94))
                .overlay(Rectangle().frame(height: 1).foregroundColor(SPTheme.border), alignment: .bottom)

                if showQuickDrawer {
                    quickControlsDrawer
                }

                Spacer()
            }
        }
        .statusBarHidden(true)
        .onAppear {
            if session.container.backend != .wineBox64 {
                viewportMode = .bridgeDisplay
            }
            gamepadManager.connectBridge(urlString: session.container.bridgeGamepadWSURL)
            Task {
                await runAutoJITAndPreflight()
            }
        }
        .onDisappear {
            gamepadManager.disconnectBridge()
        }
    }

    private var hudLine: String {
        let jitTag = jitManager.isJITReadyForWorkload ? "JIT:\(jitManager.snapshot.pool.sizeMB)MB" : (jitManager.snapshot.isJITEnabled ? "JIT:ON" : "JIT:OFF")
        let padTag = gamepadManager.connectedControllers.isEmpty ? overlayMode.rawValue : "HWPad"
        let ram = String(format: "%.1fGB", jitManager.snapshot.availableMemoryGB > 0 ? jitManager.snapshot.availableMemoryGB : jitManager.snapshot.physicalMemoryGB)
        return "\(jitTag) | \(session.container.resolution.rawValue) | RAM:\(ram) | \(padTag) | \(gamepadManager.lastEventSummary)"
    }

    private var quickControlsDrawer: some View {
        VStack(spacing: 10) {
            HStack {
                Picker("Kontrol Modu", selection: $overlayMode) {
                    ForEach(OverlayMode.allCases, id: \.self) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
            }

            HStack(spacing: 12) {
                Text("Şeffaflık")
                    .font(.caption2)
                    .foregroundColor(SPTheme.textSecondary)
                Slider(value: $overlayOpacity, in: 0.25...1.0)
                    .tint(SPTheme.accent)

                Button {
                    reloadToken = UUID()
                } label: {
                    Label("Yenile", systemImage: "arrow.clockwise")
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(SPTheme.surfaceElevated)
                        .foregroundColor(SPTheme.accent)
                        .cornerRadius(8)
                }

                if !jitManager.isJITReadyForWorkload {
                    Button {
                        Task {
                            logs.append("[SteamPocket] Dahili StikJIT tetikleniyor...")
                            let ok = await jitManager.enableBuiltInJIT()
                            logs.append(ok ? "[OK] JIT ve ARM64 havuzu hazır!" : "[UYARI] \(jitManager.lastActionMessage ?? "JIT açılamadı")")
                        }
                    } label: {
                        Label("JIT Aç", systemImage: "bolt.fill")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(SPTheme.accent)
                            .foregroundColor(.black)
                            .cornerRadius(8)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(SPTheme.surface.opacity(0.95))
        .overlay(Rectangle().frame(height: 1).foregroundColor(SPTheme.border), alignment: .bottom)
    }

    private var trackpadAndKeyboardOverlay: some View {
        VStack {
            Spacer()

            // Quick PC keys strip
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(["Escape", "Tab", "Return", "space", "Control_L", "Alt_L", "Shift_L", "F11", "w", "a", "s", "d"], id: \.self) { key in
                        Button {
                            gamepadManager.sendKeyTap(key)
                        } label: {
                            Text(key.uppercased())
                                .font(.caption2.weight(.bold).monospaced())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(SPTheme.surfaceElevated.opacity(0.9))
                                .foregroundColor(SPTheme.textPrimary)
                                .cornerRadius(8)
                                .overlay(RoundedRectangle(cornerRadius: 8).stroke(SPTheme.border, lineWidth: 1))
                        }
                    }
                }
                .padding(.horizontal, 14)
            }
            .padding(.bottom, 8)

            // Touchpad surface + left/right click buttons
            HStack(spacing: 10) {
                VStack(spacing: 8) {
                    Button {
                        gamepadManager.sendMouseClick(button: 1)
                    } label: {
                        Text("SOL TIK")
                            .font(.caption2.weight(.bold))
                            .frame(width: 82, height: 50)
                            .background(SPTheme.accent.opacity(0.85))
                            .foregroundColor(.black)
                            .cornerRadius(12)
                    }

                    Button {
                        gamepadManager.sendMouseClick(button: 3)
                    } label: {
                        Text("SAĞ TIK")
                            .font(.caption2.weight(.bold))
                            .frame(width: 82, height: 50)
                            .background(SPTheme.surfaceElevated.opacity(0.9))
                            .foregroundColor(SPTheme.textPrimary)
                            .cornerRadius(12)
                    }
                }

                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(SPTheme.surface.opacity(0.62))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(SPTheme.accent.opacity(0.4), lineWidth: 1.2)
                    )
                    .overlay(
                        VStack(spacing: 4) {
                            Image(systemName: "hand.draw.fill")
                                .foregroundColor(SPTheme.accent)
                            Text("FARE DOKUNMATİK ALANI (Sürükle: İmleç • Dokun: Sol Tık)")
                                .font(.caption2.weight(.semibold))
                                .foregroundColor(SPTheme.textSecondary)
                        }
                    )
                    .frame(height: 112)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        gamepadManager.sendMouseClick(button: 1)
                    }
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                if let prev = lastDragLocation {
                                    let dx = Int((value.location.x - prev.x) * 1.8)
                                    let dy = Int((value.location.y - prev.y) * 1.8)
                                    if dx != 0 || dy != 0 {
                                        gamepadManager.sendMouseDelta(dx: dx, dy: dy)
                                    }
                                }
                                lastDragLocation = value.location
                            }
                            .onEnded { _ in
                                lastDragLocation = nil
                            }
                    )
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 16)
        }
        .opacity(overlayOpacity)
    }

    private var consoleViewport: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Spacer().frame(height: 54)

                HStack(spacing: 8) {
                    StatusBadge(
                        text: jitManager.isJITReadyForWorkload ? "JIT Havuzu: \(jitManager.snapshot.pool.sizeMB) MB" : (jitManager.snapshot.isJITEnabled ? "CS_DEBUGGED Aktif" : "JIT Bekleniyor"),
                        color: jitManager.isJITReadyForWorkload ? SPTheme.success : SPTheme.warning,
                        icon: "bolt.fill"
                    )
                    StatusBadge(
                        text: containerManager.runtimeStatus.isLocalRuntimeComplete ? "Runtime Hazır" : "UTM/Bridge Modu",
                        color: containerManager.runtimeStatus.isLocalRuntimeComplete ? SPTheme.success : SPTheme.accent,
                        icon: "shippingbox"
                    )
                    if !gamepadManager.connectedControllers.isEmpty {
                        StatusBadge(text: gamepadManager.connectedControllers.first ?? "Kol", color: SPTheme.accent, icon: "gamecontroller.fill")
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(logs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(
                                line.contains("[OK]") ? SPTheme.success :
                                (line.contains("[HATA]") || line.contains("[UYARI]") ? SPTheme.warning : SPTheme.textPrimary)
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
                .background(SPTheme.surface.opacity(0.92))
                .cornerRadius(12)

                HStack(spacing: 10) {
                    if !jitManager.isJITReadyForWorkload {
                        Button {
                            jitManager.triggerSelectedJITMethod()
                        } label: {
                            Label(jitManager.isBuiltInBusy ? "JIT Açılıyor..." : "JIT'i Etkinleştir", systemImage: "bolt.fill")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(SPTheme.accent)
                                .foregroundColor(.black)
                                .cornerRadius(10)
                        }
                        .disabled(jitManager.isBuiltInBusy)
                    } else {
                        Button {
                            jitManager.runARM64SmokeTest()
                            if let summary = jitManager.lastSmokeTestSummary {
                                logs.append("[ARM64 Test] \(summary)")
                            }
                        } label: {
                            Label("ARM64 JIT Testi", systemImage: "cpu")
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(SPTheme.success)
                                .foregroundColor(.black)
                                .cornerRadius(10)
                        }
                    }

                    Button {
                        viewportMode = .bridgeDisplay
                        reloadToken = UUID()
                    } label: {
                        Label("UTM / noVNC Ekranı", systemImage: "display")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(SPTheme.surfaceElevated)
                            .foregroundColor(SPTheme.textPrimary)
                            .cornerRadius(10)
                    }
                }

                Spacer().frame(height: 220)
            }
            .padding(.horizontal, 16)
        }
    }

    private func runAutoJITAndPreflight() async {
        jitManager.refresh()
        containerManager.refreshRuntimeStatus()

        let containerDir = containerManager.directoryURL(for: session.container)
        logs = [
            "[SteamPocket v2.0] Oturum başlatılıyor: \(session.game.name) (AppID: \(session.game.appID))",
            "[Konteyner] \(session.container.name) • \(session.container.backend.rawValue)",
            "[Grafik] \(session.container.graphicsDriver.rawValue) • \(session.container.resolution.rawValue) • GPU: \(jitManager.snapshot.gpuName)",
            "[Prefix] \(containerDir.path)/env.sh ve launch.sh hazırlandı."
        ]

        // Automatic Built-in StikJIT acquisition on game launch when pairing file is ready
        if !jitManager.isJITReadyForWorkload && jitManager.selectedMethod == .builtInStikJIT && jitManager.pairingValidation.isUsable && jitManager.isBuiltInSupported {
            logs.append("[StikJIT] Dahili StikJIT otomatik etkinleştiriliyor (pairingFile.plist doğruluğu onaylandı)...")
            let ok = await jitManager.enableBuiltInJIT()
            for line in jitManager.helperLogs.suffix(6) {
                logs.append(line)
            }
            if ok {
                logs.append("[OK] Dahili StikJIT hazır! Havuz: \(jitManager.snapshot.pool.sizeMB) MB (\(jitManager.snapshot.pool.rxHex))")
            } else {
                logs.append("[UYARI] Otomatik JIT etkinleştirme tamamlanamadı: \(jitManager.lastActionMessage ?? "Bilinmeyen hata")")
            }
        }

        let snap = jitManager.snapshot
        let rt = containerManager.runtimeStatus
        logs.append("[PID \(snap.pid)] csops=\(snap.csFlagsHex) | get-task-allow=\(snap.hasGetTaskAllow ? "YES" : "NO") | JIT=\(snap.isJITEnabled ? "ON" : "OFF") | Havuz=\(snap.pool.isReady ? "\(snap.pool.sizeMB)MB" : "YOK")")

        if let pe = session.peInfo {
            logs.append("[PE Analizi] \(pe.fileName): \(pe.architecture) | \(pe.subsystem)")
            if !pe.detectedFrameworks.isEmpty {
                logs.append("[DLL] \(pe.detectedFrameworks.joined(separator: ", "))")
            }
        } else {
            logs.append("[BİLGİ] Yerel .exe atanmadı; UTM/Linux köprüsü AppID \(session.game.appID) veya noVNC ekranı üzerinden başlatılabilir.")
        }

        if rt.isLocalRuntimeComplete {
            logs.append("[OK] Documents/Runtimes paketi hazır (\(rt.formattedSize)).")
        } else {
            logs.append("[BİLGİ] Yerel Wine/Box64 paketi yerine UTM/Linux köprüsü için üstten 'Ekran' moduna geçin.")
        }

        logs.append("[Köprü] Display: \(session.container.bridgeDisplayURL)")
        logs.append("[Köprü] Gamepad/Mouse WS: \(session.container.bridgeGamepadWSURL)")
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
