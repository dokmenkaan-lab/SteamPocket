import Foundation

enum JITMethod: String, Codable, CaseIterable, Identifiable {
    case stikDebug = "StikDebug (Önerilen)"
    case altStoreSideStore = "AltStore / SideStore (AltJIT)"
    case waitForDebugger = "Hata Ayıklayıcı Bekle (Wait for Debugger)"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .stikDebug:
            return "iOS 17.4–26+ cihazlarda bilgisayarsız (LocalDevVPN + Pairing) tek dokunuşla JIT açar."
        case .altStoreSideStore:
            return "AltStore Classic veya SideStore üzerinden uygulamaya uzun basıp 'Enable JIT' ile bağlanır."
        case .waitForDebugger:
            return "Harici bir JIT aracı (Xcode, pymobiledevice3, SideJITServer) bağlanana kadar CS_DEBUGGED bayrağını dinler."
        }
    }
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
