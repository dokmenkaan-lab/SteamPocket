import Foundation
import StikJIT

private enum SPJITHelperWorker {
    /// Dedicated serial background queue per StikJIT integration guidelines.
    static let queue = DispatchQueue(label: "com.dokmenkaan.steampocket.jithelper.serial")

    static func handle(_ request: SPJITHelperRequest) -> SPJITHelperResponse {
#if targetEnvironment(simulator)
        return SPJITHelperResponse(
            success: false,
            readiness: .notReady,
            message: "Dahili StikJIT yalnızca fiziksel iPhone veya iPad cihazlarda çalışır.",
            txmPresent: nil,
            logs: ["[Helper] Simülatör ortamında StikJIT desteklenmez."]
        )
#else
        var logs: [String] = []
        let fm = FileManager.default
        let libraryURL = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let cacheRoot = libraryURL.appendingPathComponent("StikJIT", isDirectory: true)
        let ddiPaths = DDIPaths.default(in: cacheRoot)

        do {
            try fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)

            switch request.operation {
            case .queryStatus:
                let txm = StikJIT.isTXMPresent
                let txmLabel = txm == true ? "Present" : (txm == false ? "Not Present" : "Unknown")
                return SPJITHelperResponse(
                    success: true,
                    readiness: .unknown,
                    message: "TXM/SPTM durumu okundu: \(txmLabel)",
                    txmPresent: txm,
                    logs: ["[Helper] TXM/SPTM: \(txmLabel)"]
                )

            case .resetDDI:
                try StikJIT.resetCachedDDI(at: ddiPaths)
                return SPJITHelperResponse(
                    success: true,
                    readiness: .unknown,
                    message: "Developer Disk Image (DDI) önbelleği temizlendi. Bir sonraki hazırlıkta yeniden indirilecek.",
                    txmPresent: StikJIT.isTXMPresent,
                    logs: ["[Helper] DDI önbelleği sıfırlandı."]
                )

            case .prepare:
                guard let pairingData = request.pairingData, !pairingData.isEmpty else {
                    return SPJITHelperResponse(
                        success: false,
                        readiness: .notReady,
                        message: "Pairing dosyası verisi boş. Önce geçerli bir pairingFile.plist içe aktarın.",
                        txmPresent: StikJIT.isTXMPresent,
                        logs: ["[Helper] Eksik pairing verisi."]
                    )
                }

                let tempPairingURL = cacheRoot.appendingPathComponent("tmp-\(UUID().uuidString).plist")
                try pairingData.write(to: tempPairingURL, options: .atomic)
                defer { try? fm.removeItem(at: tempPairingURL) }

                let config = StikJIT.Configuration(
                    deviceAddress: "10.7.0.1",
                    rsdPort: 49152,
                    automaticallyDiscoverRSDPort: true,
                    connectionTimeout: max(3.0, request.connectionTimeout)
                )

                let readiness = try retryOnCryptexAlreadyExists(
                    verifyMounted: { try StikJIT.isDDIMounted(pairingFile: tempPairingURL, configuration: config) }
                ) {
                    let result = StikJIT.prepareDevice(
                        pairingFile: tempPairingURL,
                        paths: ddiPaths,
                        configuration: config
                    ) { stage in
                        logs.append("[Hazırlık] \(Self.describe(stage: stage))")
                    }
                    if case .preparationFailed(let reason) = result {
                        throw NSError(domain: "SteamPocketJITHelper", code: 10, userInfo: [NSLocalizedDescriptionKey: reason])
                    }
                    return result
                }

                switch readiness {
                case .ready(let secState):
                    return SPJITHelperResponse(
                        success: true,
                        readiness: .ready,
                        message: "Cihaza erişildi ve Developer Disk Image (DDI) hazır.",
                        txmPresent: secState.isTXMPresent,
                        logs: logs
                    )
                case .unreachable(let reason):
                    return SPJITHelperResponse(
                        success: false,
                        readiness: .unreachable,
                        message: "Cihaza ulaşılamadı (LocalDevVPN açık mı?): \(reason)",
                        txmPresent: StikJIT.isTXMPresent,
                        logs: logs
                    )
                case .preparationFailed(let reason):
                    return SPJITHelperResponse(
                        success: false,
                        readiness: .notReady,
                        message: "Hazırlık başarısız: \(reason)",
                        txmPresent: StikJIT.isTXMPresent,
                        logs: logs
                    )
                @unknown default:
                    return SPJITHelperResponse(
                        success: false,
                        readiness: .notReady,
                        message: "Bilinmeyen StikJIT hazırlık durumu döndü.",
                        txmPresent: StikJIT.isTXMPresent,
                        logs: logs
                    )
                }

            case .enable:
                guard let targetPID = request.targetPID, targetPID > 0 else {
                    return SPJITHelperResponse(
                        success: false,
                        readiness: .notReady,
                        message: "Geçerli hedef PID bilgisi gelmedi.",
                        txmPresent: StikJIT.isTXMPresent,
                        logs: ["[Helper] Geçersiz targetPID."]
                    )
                }
                guard let pairingData = request.pairingData, !pairingData.isEmpty else {
                    return SPJITHelperResponse(
                        success: false,
                        readiness: .notReady,
                        message: "Pairing dosyası bulunamadı. Lütfen pairingFile.plist dosyanızı seçin.",
                        txmPresent: StikJIT.isTXMPresent,
                        logs: ["[Helper] Eksik pairing verisi."]
                    )
                }

                let tempPairingURL = cacheRoot.appendingPathComponent("tmp-\(UUID().uuidString).plist")
                try pairingData.write(to: tempPairingURL, options: .atomic)
                defer { try? fm.removeItem(at: tempPairingURL) }

                let config = StikJIT.Configuration(
                    deviceAddress: "10.7.0.1",
                    rsdPort: 49152,
                    automaticallyDiscoverRSDPort: true,
                    connectionTimeout: max(3.0, request.connectionTimeout)
                )

                try retryOnCryptexAlreadyExists(
                    verifyMounted: { try StikJIT.isDDIMounted(pairingFile: tempPairingURL, configuration: config) }
                ) {
                    try StikJIT.enableJIT(
                        targetPID: targetPID,
                        pairingFile: tempPairingURL,
                        ddiPaths: ddiPaths,
                        configuration: config,
                        script: .universal,
                        forceScript: request.forceScript,
                        preparationProgress: { stage in
                            logs.append("[Hazırlık] \(Self.describe(stage: stage))")
                        },
                        progress: { msg in
                            logs.append("[StikJIT] \(msg)")
                        }
                    )
                }

                return SPJITHelperResponse(
                    success: true,
                    readiness: .ready,
                    message: "Dahili StikJIT başarıyla bağlandı ve temiz biçimde ayrıldı (PID \(targetPID)).",
                    txmPresent: StikJIT.isTXMPresent,
                    logs: logs
                )
            }
        } catch {
            logs.append("[Hata] \(error.localizedDescription)")
            let lower = error.localizedDescription.lowercased()
            let kind: SPJITReadinessKind = (lower.contains("unreachable") || lower.contains("timed out") || lower.contains("refused") || lower.contains("10.7.0.1"))
                ? .unreachable
                : .notReady
            return SPJITHelperResponse(
                success: false,
                readiness: kind,
                message: error.localizedDescription,
                txmPresent: StikJIT.isTXMPresent,
                logs: logs
            )
        }
#endif
    }

    private static func retryOnCryptexAlreadyExists<T>(
        verifyMounted: () throws -> Bool,
        operation: () throws -> T
    ) throws -> T {
        do {
            return try operation()
        } catch {
            let lower = error.localizedDescription.lowercased()
            if lower.contains("cryptex") && lower.contains("already exists"),
               (try? verifyMounted()) == true {
                return try operation()
            }
            throw error
        }
    }

    private static func describe(stage: StikJIT.PreparationStage) -> String {
        switch stage {
        case .checkingReachability:
            return "Remote Pairing tüneli kontrol ediliyor (LocalDevVPN)..."
        case .checkingDDI:
            return "Developer Disk Image (DDI) durumu denetleniyor..."
        case .downloadingDDI(let fraction, let status):
            return String(format: "DDI indiriliyor (%.0f%%): %@", fraction * 100.0, status)
        case .mountingDDI(let fraction):
            return String(format: "DDI bağlanıyor (%.0f%%)...", fraction * 100.0)
        case .verifyingDDI:
            return "DDI bağlantısı doğrulanıyor..."
        case .ready:
            return "Cihaz JIT için hazır."
        @unknown default:
            return "Hazırlık devam ediyor..."
        }
    }
}

@objc(SteamPocketJITHelperHandler)
final class SteamPocketJITHelperHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let userInfo = (context.inputItems.first as? NSExtensionItem)?.userInfo
        let rawData = userInfo?[SPJITHelperRequest.itemKey] as? Data
        let decoded = rawData.flatMap { try? JSONDecoder().decode(SPJITHelperRequest.self, from: $0) }

        SPJITHelperWorker.queue.async {
            let response: SPJITHelperResponse
            if let decoded {
                response = SPJITHelperWorker.handle(decoded)
            } else {
                response = SPJITHelperResponse(
                    success: false,
                    readiness: .notReady,
                    message: "JIT Helper geçersiz bir istek aldı.",
                    txmPresent: nil,
                    logs: ["[Helper] JSON isteği çözümlenemedi."]
                )
            }

            let outItem = NSExtensionItem()
            outItem.userInfo = [
                SPJITHelperResponse.itemKey: (try? JSONEncoder().encode(response)) ?? Data()
            ]
            context.completeRequest(returningItems: [outItem], completionHandler: nil)
        }
    }
}
