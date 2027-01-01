import Foundation
import Metal
import UIKit

@MainActor
final class JITManager: ObservableObject {
    @Published private(set) var snapshot: JITStatusSnapshot
    @Published var selectedMethod: JITMethod {
        didSet {
            UserDefaults.standard.set(selectedMethod.rawValue, forKey: "sp_jit_method_v2")
        }
    }
    @Published var forceJITScript: Bool {
        didSet {
            UserDefaults.standard.set(forceJITScript, forKey: "sp_force_jit_script")
        }
    }
    @Published var jitPoolSizeMB: Int {
        didSet {
            UserDefaults.standard.set(jitPoolSizeMB, forKey: "sp_jit_pool_size_mb")
        }
    }

    @Published private(set) var txmStatus: TXMStatus = .unknown
    @Published private(set) var builtInReadiness: BuiltInReadinessState = .idle
    @Published private(set) var pairingValidation: PairingFileValidationResult
    @Published private(set) var isBuiltInBusy = false
    @Published private(set) var isWaitingForDebugger = false
    @Published var lastActionMessage: String?
    @Published private(set) var helperLogs: [String] = []
    @Published private(set) var lastSmokeTestSummary: String?

    private var pollTimer: Timer?
    private let gpuName: String
    private let pairingFileURL: URL

    init() {
        self.gpuName = MTLCreateSystemDefaultDevice()?.name ?? "Apple GPU (Metal)"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let pairingURL = docs
            .appendingPathComponent("StikJIT", isDirectory: true)
            .appendingPathComponent("pairingFile.plist")
        self.pairingFileURL = pairingURL
        self.pairingValidation = SPPairingFileValidator.validate(url: pairingURL)

        let savedPool = UserDefaults.standard.integer(forKey: "sp_jit_pool_size_mb")
        self.jitPoolSizeMB = [32, 64, 128, 256].contains(savedPool) ? savedPool : 64
        self.forceJITScript = UserDefaults.standard.bool(forKey: "sp_force_jit_script")

        let builtInAllowed = SPBuiltInJITClient.shared.isAvailable
        if let savedMethod = UserDefaults.standard.string(forKey: "sp_jit_method_v2"),
           let parsed = JITMethod(rawValue: savedMethod) {
            if parsed == .builtInStikJIT && !builtInAllowed {
                self.selectedMethod = .stikDebug
            } else {
                self.selectedMethod = parsed
            }
        } else {
            self.selectedMethod = builtInAllowed ? .builtInStikJIT : .stikDebug
        }

        self.snapshot = Self.captureSnapshot(gpuName: self.gpuName)
    }

    var builtInAvailabilityError: String? {
        SPBuiltInJITClient.shared.availabilityError
    }

    var isBuiltInSupported: Bool {
        SPBuiltInJITClient.shared.isAvailable
    }

    var isJITReadyForWorkload: Bool {
        if snapshot.pool.isReady { return true }
        if snapshot.isJITEnabled && txmStatus == .absent && !forceJITScript { return true }
        return false
    }

    func refresh() {
        pairingValidation = SPPairingFileValidator.validate(url: pairingFileURL)
        snapshot = Self.captureSnapshot(gpuName: gpuName)

        if snapshot.isJITEnabled && !snapshot.pool.isReady && txmStatus == .absent && !forceJITScript {
            _ = sp_jit_prepare_standard_pool(jitPoolSizeMB * 1024 * 1024)
            snapshot = Self.captureSnapshot(gpuName: gpuName)
        }

        if snapshot.isJITEnabled && isWaitingForDebugger {
            if txmStatus == .present || forceJITScript {
                if !snapshot.pool.isReady && snapshot.supportsTXMHooks {
                    let ok = sp_jit_prepare_txm_pool(jitPoolSizeMB * 1024 * 1024)
                    snapshot = Self.captureSnapshot(gpuName: gpuName)
                    if ok {
                        stopWaitingForDebugger()
                        lastActionMessage = "TXM RX+RW JIT havuzu (\(snapshot.pool.sizeMB) MB) hazırlandı ve hata ayıklayıcı ayrıldı!"
                        runARM64SmokeTest()
                    }
                }
            } else {
                stopWaitingForDebugger()
                lastActionMessage = "JIT aktif edildi! CS_DEBUGGED (\(snapshot.csFlagsHex)) doğrulandı."
                runARM64SmokeTest()
            }
        }
    }

    func invalidateReadinessAfterPairingChange() {
        pairingValidation = SPPairingFileValidator.validate(url: pairingFileURL)
        builtInReadiness = .idle
        helperLogs.append("[Pairing] Yeni pairingFile.plist algılandı; hazırlık durumu sıfırlandı.")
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

    // MARK: - Built-in StikJIT Operations

    func queryTXMStatusFromHelper() async {
        guard isBuiltInSupported else { return }
        do {
            let response = try await SPBuiltInJITClient.shared.send(
                SPJITHelperRequest(operation: .queryStatus)
            )
            txmStatus = TXMStatus(boolValue: response.txmPresent)
        } catch {
            // Leave TXM status as unknown if helper couldn't be queried
        }
    }

    func prepareBuiltInJIT() async {
        refresh()
        guard let pairingData = preflightBuiltInPairingData() else { return }

        isBuiltInBusy = true
        builtInReadiness = .checking
        lastActionMessage = "LocalDevVPN ve Developer Disk Image (DDI) kontrol ediliyor..."
        defer { isBuiltInBusy = false }

        do {
            let response = try await SPBuiltInJITClient.shared.send(
                SPJITHelperRequest(
                    operation: .prepare,
                    pairingData: pairingData,
                    forceScript: forceJITScript,
                    connectionTimeout: 8.0
                )
            )
            applyHelperResponse(response)
        } catch {
            builtInReadiness = .notReady(error.localizedDescription)
            lastActionMessage = error.localizedDescription
            helperLogs.append("[Hata] \(error.localizedDescription)")
        }
    }

    func enableBuiltInJIT() async -> Bool {
        refresh()
        if isJITReadyForWorkload {
            lastActionMessage = "JIT ve bellek havuzu zaten hazır (\(snapshot.pool.sizeMB) MB)."
            return true
        }

        guard let pairingData = preflightBuiltInPairingData() else { return false }

        isBuiltInBusy = true
        builtInReadiness = .checking
        lastActionMessage = "Dahili StikJIT başlatılıyor (PID \(sp_get_pid()))..."
        defer {
            isBuiltInBusy = false
            refresh()
        }

        // Resolve TXM status before spawning breakpoint waiter so non-TXM devices never hit brk #0xf00d.
        if txmStatus == .unknown {
            await queryTXMStatusFromHelper()
        }

        let needsTXMProtocol = (txmStatus == .present || forceJITScript) && snapshot.supportsTXMHooks
        let targetPoolBytes = jitPoolSizeMB * 1024 * 1024
        let cancelFlag = SPAtomicFlag()

        if needsTXMProtocol {
            DispatchQueue.global(qos: .userInitiated).async {
                let deadline = Date().addingTimeInterval(45.0)
                while !cancelFlag.get() && Date() < deadline {
                    if sp_is_jit_enabled() {
                        _ = sp_jit_prepare_txm_pool(targetPoolBytes)
                        return
                    }
                    usleep(40_000) // 40ms poll
                }
            }
        }

        do {
            let response = try await SPBuiltInJITClient.shared.send(
                SPJITHelperRequest(
                    operation: .enable,
                    targetPID: sp_get_pid(),
                    pairingData: pairingData,
                    forceScript: forceJITScript,
                    connectionTimeout: 8.0
                ),
                onHelperStarted: { [weak self] helperPID in
                    self?.helperLogs.append("[Host] SteamPocketJITHelper başlatıldı (PID \(helperPID)).")
                }
            )
            cancelFlag.set(true)
            applyHelperResponse(response)

            if response.success {
                if !needsTXMProtocol && sp_is_jit_enabled() {
                    _ = sp_jit_prepare_standard_pool(targetPoolBytes)
                }
                refresh()
                if snapshot.pool.isReady {
                    runARM64SmokeTest()
                    return true
                }
                return snapshot.isJITEnabled
            }
            return false
        } catch {
            cancelFlag.set(true)
            builtInReadiness = .notReady(error.localizedDescription)
            lastActionMessage = error.localizedDescription
            helperLogs.append("[Hata] \(error.localizedDescription)")
            return false
        }
    }

    func resetBuiltInDDICache() async {
        guard isBuiltInSupported else {
            lastActionMessage = builtInAvailabilityError
            return
        }
        isBuiltInBusy = true
        defer { isBuiltInBusy = false }

        do {
            let response = try await SPBuiltInJITClient.shared.send(
                SPJITHelperRequest(operation: .resetDDI)
            )
            builtInReadiness = .idle
            helperLogs.append(contentsOf: response.logs)
            lastActionMessage = response.message
        } catch {
            lastActionMessage = "DDI önbelleği sıfırlanamadı: \(error.localizedDescription)"
        }
    }

    private func preflightBuiltInPairingData() -> Data? {
        if let reason = builtInAvailabilityError {
            builtInReadiness = .notReady(reason)
            lastActionMessage = reason
            return nil
        }
        guard snapshot.hasGetTaskAllow else {
            let msg = "Bu kurulumda get-task-allow yetkisi yok. SideStore, AltStore veya Sideloadly ile yeniden imzalayın."
            builtInReadiness = .notReady(msg)
            lastActionMessage = msg
            return nil
        }
        guard let data = try? Data(contentsOf: pairingFileURL), !data.isEmpty else {
            let msg = "Documents/StikJIT/pairingFile.plist bulunamadı. Lütfen önce pairing dosyanızı içe aktarın."
            builtInReadiness = .notReady(msg)
            lastActionMessage = msg
            return nil
        }
        return data
    }

    private func applyHelperResponse(_ response: SPJITHelperResponse) {
        if let txm = response.txmPresent {
            txmStatus = TXMStatus(boolValue: txm)
        }
        helperLogs.append(contentsOf: response.logs)
        if helperLogs.count > 80 {
            helperLogs = Array(helperLogs.suffix(80))
        }

        switch response.readiness {
        case .ready:
            builtInReadiness = .ready(response.message)
        case .unreachable:
            builtInReadiness = .unreachable(response.message)
        case .notReady:
            builtInReadiness = .notReady(response.message)
        case .unknown:
            builtInReadiness = response.success ? .ready(response.message) : .notReady(response.message)
        }
        lastActionMessage = response.message
    }

    // MARK: - Unified Coordinator Trigger

    func buildStikDebugURL() -> URL? {
        guard let bundleID = Bundle.main.bundleIdentifier else { return nil }
        var components = URLComponents()
        components.scheme = "stikdebug"
        components.host = "enable-jit"
        var items = [
            URLQueryItem(name: "bundle-id", value: bundleID),
            URLQueryItem(name: "pid", value: String(sp_get_pid()))
        ]
        if txmStatus == .present || forceJITScript {
            items.append(URLQueryItem(name: "script-name", value: "universal.js"))
        }
        components.queryItems = items
        return components.url
    }

    func triggerSelectedJITMethod() {
        refresh()

        if isJITReadyForWorkload {
            lastActionMessage = "JIT ve bellek havuzu zaten etkin (\(snapshot.csFlagsHex))."
            return
        }

        if !snapshot.hasGetTaskAllow {
            lastActionMessage = "Uyarı: Bu kurulumda get-task-allow yetkisi yok. SideStore, AltStore veya Sideloadly ile yeniden imzalayın."
            return
        }

        switch selectedMethod {
        case .builtInStikJIT:
            Task {
                _ = await enableBuiltInJIT()
            }

        case .stikDebug:
            guard let url = buildStikDebugURL() else {
                lastActionMessage = "StikDebug URL'si oluşturulamadı."
                return
            }
            startWaitingForDebugger()
            UIApplication.shared.open(url) { [weak self] accepted in
                Task { @MainActor in
                    if accepted {
                        self?.lastActionMessage = "StikDebug'a istek gönderildi (PID \(sp_get_pid())). SteamPocket'a dönüldüğünde JIT doğrulanacak."
                    } else {
                        self?.lastActionMessage = "StikDebug açılamadı. Cihazınızda StikDebug kurulu olduğundan emin olun."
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
                lastActionMessage = "AltStore JIT tetiklemesi gönderildi."
            } else {
                lastActionMessage = "SideStore veya AltStore'da SteamPocket üzerine uzun basıp 'Enable JIT' seçin. CS_DEBUGGED sinyali bekleniyor..."
            }

        case .waitForDebugger:
            startWaitingForDebugger()
            lastActionMessage = "Harici hata ayıklayıcı bekleniyor (PID \(sp_get_pid())). Xcode, StikDebug veya pymobiledevice3 bağlandığında algılanacak."
        }
    }

    func startWaitingForDebugger() {
        stopWaitingForDebugger()
        isWaitingForDebugger = true
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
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

    func runARM64SmokeTest() {
        refresh()
        if !snapshot.pool.isReady && snapshot.isJITEnabled {
            if txmStatus == .present || forceJITScript {
                _ = sp_jit_prepare_txm_pool(jitPoolSizeMB * 1024 * 1024)
            } else {
                _ = sp_jit_prepare_standard_pool(jitPoolSizeMB * 1024 * 1024)
            }
            snapshot = Self.captureSnapshot(gpuName: gpuName)
        }

        let result = sp_jit_run_arm64_smoke_test(21, 21)
        snapshot = Self.captureSnapshot(gpuName: gpuName)
        if result == 42 {
            lastSmokeTestSummary = "BAŞARILI: Dinamik ARM64 makine kodu (add w0, w0, w1; ret) yürütüldü → 21 + 21 = 42"
            helperLogs.append("[ARM64 Test] Dinamik kod yürütme doğrulandı (21 + 21 = 42).")
        } else {
            lastSmokeTestSummary = "Test çalıştırılamadı (önce JIT ve RX+RW havuzunu etkinleştirin)."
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

        let cPool = sp_jit_get_pool_info()
        let poolSnap = JITPoolSnapshot(
            isReady: cPool.isReady,
            isTXMDualMapped: cPool.isTXMDualMapped,
            rxAddress: cPool.rxAddress,
            rwAddress: cPool.rwAddress,
            sizeBytes: cPool.sizeBytes,
            lastSmokeTestResult: cPool.lastSmokeTestResult
        )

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
            pool: poolSnap,
            checkedAt: Date()
        )
    }
}

private final class SPAtomicFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false

    func get() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Bool) {
        lock.lock()
        value = newValue
        lock.unlock()
    }
}
