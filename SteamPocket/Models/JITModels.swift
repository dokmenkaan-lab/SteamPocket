import Foundation

enum JITMethod: String, Codable, CaseIterable, Identifiable {
    case builtInStikJIT = "Dahili StikJIT (Önerilen — Pairing File)"
    case stikDebug = "StikDebug (Harici Uygulama)"
    case altStoreSideStore = "AltStore / SideStore (AltJIT)"
    case waitForDebugger = "Hata Ayıklayıcı Bekle (Wait for Debugger)"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .builtInStikJIT:
            return "pairingFile.plist ve LocalDevVPN ile doğrudan SteamPocket içindeki yardımcı uzantı üzerinden tek dokunuşla JIT açar."
        case .stikDebug:
            return "StikDebug uygulamasına URL şeması göndererek JIT açar (LiveContainer veya yardımcı uzantısız kurulumlar için ideal)."
        case .altStoreSideStore:
            return "AltStore Classic veya SideStore üzerinden uygulamaya uzun basıp 'Enable JIT' ile bağlanır."
        case .waitForDebugger:
            return "Harici bir hata ayıklayıcı (Xcode, pymobiledevice3, SideJITServer) bağlanana kadar CS_DEBUGGED bayrağını dinler."
        }
    }
}

enum TXMStatus: String, Equatable {
    case present = "Mevcut (TXM/SPTM)"
    case absent = "Yok (Standart JIT)"
    case unknown = "Bilinmiyor"

    init(boolValue: Bool?) {
        switch boolValue {
        case .some(true): self = .present
        case .some(false): self = .absent
        case .none: self = .unknown
        }
    }
}

enum BuiltInReadinessState: Equatable {
    case idle
    case checking
    case ready(String)
    case unreachable(String)
    case notReady(String)

    var badgeText: String {
        switch self {
        case .idle: return "Kontrol Edilmedi"
        case .checking: return "Hazırlanıyor..."
        case .ready: return "Hazır"
        case .unreachable: return "Erişilemiyor"
        case .notReady: return "Hazır Değil"
        }
    }

    var detailMessage: String? {
        switch self {
        case .idle, .checking: return nil
        case .ready(let m), .unreachable(let m), .notReady(let m): return m
        }
    }
}

struct JITPoolSnapshot: Equatable {
    let isReady: Bool
    let isTXMDualMapped: Bool
    let rxAddress: UInt64
    let rwAddress: UInt64
    let sizeBytes: UInt64
    let lastSmokeTestResult: Int32

    var rxHex: String { String(format: "0x%llX", rxAddress) }
    var rwHex: String { String(format: "0x%llX", rwAddress) }
    var sizeMB: Int { Int(sizeBytes / (1024 * 1024)) }
}

struct JITStatusSnapshot: Equatable {
    let pid: Int32
    let csFlags: UInt32
    let isJITEnabled: Bool
    let hasGetTaskAllow: Bool
    let mapJITProbeSucceeded: Bool
    let isLiveContainer: Bool
    let supportsTXMHooks: Bool
    let availableMemoryBytes: UInt64
    let physicalMemoryBytes: UInt64
    let gpuName: String
    let processorCount: Int
    let osVersion: String
    let pool: JITPoolSnapshot
    let checkedAt: Date

    var csFlagsHex: String {
        String(format: "0x%08X", csFlags)
    }

    var availableMemoryGB: Double {
        Double(availableMemoryBytes) / (1024.0 * 1024.0 * 1024.0)
    }

    var physicalMemoryGB: Double {
        Double(physicalMemoryBytes) / (1024.0 * 1024.0 * 1024.0)
    }

    var memorySummary: String {
        if availableMemoryBytes > 0 {
            return String(format: "%.2f GB boş / %.1f GB toplam", availableMemoryGB, physicalMemoryGB)
        }
        return String(format: "%.1f GB fiziksel RAM", physicalMemoryGB)
    }
}
