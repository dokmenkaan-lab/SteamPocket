import Foundation
import Metal
import UIKit

@MainActor
final class JITManager: ObservableObject {
    @Published private(set) var snapshot: JITStatusSnapshot
    @Published var selectedMethod: JITMethod {
        didSet {
            UserDefaults.standard.set(selectedMethod.rawValue, forKey: "sp_jit_method")
        }
    }
    @Published var enableTXMUniversalScript: Bool {
        didSet {
            UserDefaults.standard.set(enableTXMUniversalScript, forKey: "sp_txm_universal_script")
        }
    }
    @Published private(set) var isWaitingForDebugger = false
    @Published var lastActionMessage: String?

    private var pollTimer: Timer?
    private let gpuName: String

    init() {
        self.gpuName = MTLCreateSystemDefaultDevice()?.name ?? "Apple GPU (Metal)"

        if let savedMethod = UserDefaults.standard.string(forKey: "sp_jit_method"),
           let parsed = JITMethod(rawValue: savedMethod) {
            self.selectedMethod = parsed
        } else {
            self.selectedMethod = .stikDebug
        }

        self.enableTXMUniversalScript = UserDefaults.standard.bool(forKey: "sp_txm_universal_script")
        self.snapshot = Self.captureSnapshot(gpuName: self.gpuName)
    }

    func refresh() {
        snapshot = Self.captureSnapshot(gpuName: gpuName)
        if snapshot.isJITEnabled && isWaitingForDebugger {
            stopWaitingForDebugger()
            lastActionMessage = "JIT aktif edildi! CS_DEBUGGED (\(snapshot.csFlagsHex)) doğrulandı."
        }
    }

    var isStikDebugInstalled: Bool {
        guard let url = URL(string: "stikdebug://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    var isSideStoreInstalled: Bool {
        guard let url = URL(string: "sidestore://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    var isAltStoreInstalled: Bool {
        guard let url = URL(string: "altstore://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    var isUTMInstalled: Bool {
        guard let url = URL(string: "utm://") else { return false }
        return UIApplication.shared.canOpenURL(url)
    }

    func buildStikDebugURL() -> URL? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        var components = URLComponents()
        components.scheme = "stikdebug"
        components.host = "enable-jit"
        var items = [
            URLQueryItem(name: "bundle-id", value: bundleID),
            URLQueryItem(name: "pid", value: String(sp_get_pid()))
        ]
        if enableTXMUniversalScript {
            items.append(URLQueryItem(name: "script-name", value: "universal.js"))
        }
        components.queryItems = items
        return components.url
    }

    func triggerSelectedJITMethod() {
        refresh()

        if snapshot.isJITEnabled {
            lastActionMessage = "JIT zaten aktif (\(snapshot.csFlagsHex))."
            return
        }

        if !snapshot.hasGetTaskAllow {
            lastActionMessage = "Uyarı: Bu kurulumda get-task-allow yetkisi yok. SideStore, AltStore veya Sideloadly ile yeniden imzalayın."
        }

        switch selectedMethod {
        case .stikDebug:
            guard let url = buildStikDebugURL() else {
                lastActionMessage = "StikDebug URL'si oluşturulamadı."
                return
            }
            startWaitingForDebugger()
            UIApplication.shared.open(url) { [weak self] accepted in
                Task { @MainActor in
                    if accepted {
                        self?.lastActionMessage = "StikDebug'a istek gönderildi (PID \(sp_get_pid())). Uygulamaya döndüğünüzde JIT durumu otomatik doğrulanacak."
                    } else {
                        self?.lastActionMessage = "StikDebug açılamadı. Cihazınızda StikDebug kurulu olduğundan ve LocalDevVPN'in açık olduğundan emin olun."
                    }
                }
            }

        case .altStoreSideStore:
            startWaitingForDebugger()
            let bundleID = Bundle.main.bundleIdentifier ?? "com.dokmenkaan.steampocket"
            let sideURL = URL(string: "sidestore://enable-jit?appid=\(bundleID)")
            let altURL = URL(string: "altstore://enable-jit?appid=\(bundleID)")

            if let sideURL, UIApplication.shared.canOpenURL(sideURL) {
                UIApplication.shared.open(sideURL)
                lastActionMessage = "SideStore JIT tetiklemesi gönderildi. Alternatif olarak SideStore → My Apps → SteamPocket uzun bas → Enable JIT kullanın."
            } else if let altURL, UIApplication.shared.canOpenURL(altURL) {
                UIApplication.shared.open(altURL)
                lastActionMessage = "AltStore JIT tetiklemesi gönderildi. AltJIT aktif olunca durum yeşile dönecektir."
            } else {
                lastActionMessage = "SideStore veya AltStore'u açıp SteamPocket üzerine uzun basarak 'Enable JIT' seçin. SteamPocket CS_DEBUGGED sinyalini bekliyor..."
            }

        case .waitForDebugger:
            startWaitingForDebugger()
            lastActionMessage = "Harici hata ayıklayıcı bekleniyor (PID \(sp_get_pid())). Xcode, StikDebug veya pymobiledevice3 bağlandığında JIT otomatik algılanacak."
        }
    }

    func startWaitingForDebugger() {
        stopWaitingForDebugger()
        isWaitingForDebugger = true
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    func stopWaitingForDebugger() {
        pollTimer?.invalidate()
        pollTimer = nil
        isWaitingForDebugger = false
    }

    /// Executes the iOS 26 TXM universal.js prepare + detach handshake ONLY when CS_DEBUGGED is confirmed
    /// and the user has enabled TXM universal script mode.
    func runTXMUniversalHandshake(regionSizeBytes: Int = 64 * 1024 * 1024) {
        refresh()
        guard snapshot.isJITEnabled else {
            lastActionMessage = "TXM el sıkışması için önce StikDebug (universal.js) bağlı olmalıdır (CS_DEBUGGED=0)."
            return
        }
        guard snapshot.supportsTXMHooks && enableTXMUniversalScript else {
            lastActionMessage = "iOS 26 TXM universal.js modu kapalı veya bu cihaz desteklemiyor."
            return
        }

        let prepared = sp_jit26_prepare_region(nil, regionSizeBytes)
        sp_jit26_detach()
        refresh()

        if prepared != nil {
            lastActionMessage = "TXM RX JIT bölgesi hazırlandı (\(regionSizeBytes / (1024 * 1024)) MB) ve hata ayıklayıcı güvenle ayrıldı."
        } else {
            lastActionMessage = "TXM el sıkışması tamamlandı ancak RX adres dönmedi; StikDebug universal.js betiğini kontrol edin."
        }
    }

    private static func captureSnapshot(gpuName: String) -> JITStatusSnapshot {
        let pid = sp_get_pid()
        let flags = sp_get_cs_flags()
        let jit = sp_is_jit_enabled()
        let getTaskAllow = sp_has_get_task_allow()
        let mapProbe = sp_probe_map_jit_allocation()
        let liveContainer = sp_is_running_in_live_container()
        let txm = sp_supports_ios26_txm_hooks()
        let availMem = sp_available_memory_bytes()
        let physMem = ProcessInfo.processInfo.physicalMemory
        let cores = ProcessInfo.processInfo.processorCount
        let osVer = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"

        return JITStatusSnapshot(
            pid: pid,
            csFlags: flags,
            isJITEnabled: jit,
            hasGetTaskAllow: getTaskAllow,
            mapJITProbeSucceeded: mapProbe,
            isLiveContainer: liveContainer,
            supportsTXMHooks: txm,
            availableMemoryBytes: availMem,
            physicalMemoryBytes: physMem,
            gpuName: gpuName,
            processorCount: cores,
            osVersion: osVer,
            checkedAt: Date()
        )
    }
}
