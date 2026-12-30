import Foundation

enum EmulationBackend: String, Codable, CaseIterable, Identifiable {
    case wineBox64 = "Wine + Box64 (Yerel Konteyner)"
    case utmQemuBridge = "UTM / QEMU VM Köprüsü"
    case hybridDisplayBridge = "Yerel Linux/Wine Ağ Köprüsü (noVNC)"

    var id: String { rawValue }

    var summary: String {
        switch self {
        case .wineBox64:
            return "Documents/Runtimes içindeki Wine + Box64 + MoltenVK/DXVK paketiyle yerel Windows konteyneri hazırlar."
        case .utmQemuBridge:
            return "UTM / UTM SE için hazır .utm yapılandırması ve Linux+Wine+Steam başlatma betiği üretir, localhost görüntü köprüsüne bağlanır."
        case .hybridDisplayBridge:
            return "Aynı cihazda (UTM/iSH) veya yerel ağda çalışan Wine/Steam noVNC + WebSocket kontrolcü köprüsünü tam ekran açar."
        }
    }
}

enum GraphicsDriver: String, Codable, CaseIterable, Identifiable {
    case dxvkMoltenVK = "DXVK + MoltenVK (Metal)"
    case wineD3DAngle = "WineD3D (OpenGL ES / ANGLE)"
    case llvmpipeSoftware = "llvmpipe (CPU Yazılım — Güvenli Mod)"

    var id: String { rawValue }
}

enum ResolutionPreset: String, Codable, CaseIterable, Identifiable {
    case w480p = "854x480"
    case w720p = "1280x720"
    case w900p = "1600x900"
    case w1080p = "1920x1080"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .w480p: return "854×480 (En Yüksek FPS)"
        case .w720p: return "1280×720 (720p Dengeli)"
        case .w900p: return "1600×900 (HD+)"
        case .w1080p: return "1920×1080 (Full HD)"
        }
    }
}

struct WineContainer: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var backend: EmulationBackend
    var graphicsDriver: GraphicsDriver
    var resolution: ResolutionPreset
    var memoryCapMB: Int
    var box64DynarecBigBlock: Int
    var enableESync: Bool
    var enableDXVKHud: Bool
    var windowsVersion: String
    var bridgeDisplayURL: String
    var bridgeGamepadWSURL: String
    var customEnvironment: [String: String]
    var createdAt: Date

    static func defaultWineContainer() -> WineContainer {
        WineContainer(
            id: UUID(),
            name: "SteamOS Wine64 (Varsayılan)",
            backend: .wineBox64,
            graphicsDriver: .dxvkMoltenVK,
            resolution: .w720p,
            memoryCapMB: 2560,
            box64DynarecBigBlock: 1,
            enableESync: true,
            enableDXVKHud: true,
            windowsVersion: "win10",
            bridgeDisplayURL: "http://127.0.0.1:6080/vnc.html?autoconnect=1&resize=scale",
            bridgeGamepadWSURL: "ws://127.0.0.1:6081/gamepad",
            customEnvironment: [
                "WINEDEBUG": "-all",
                "BOX64_DYNAREC_SAFEFLAGS": "1",
                "DXVK_ASYNC": "1",
                "MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS": "1"
            ],
            createdAt: Date()
        )
    }

    static func defaultUTMContainer() -> WineContainer {
        WineContainer(
            id: UUID(),
            name: "UTM Linux x86_64 + Wine Köprüsü",
            backend: .utmQemuBridge,
            graphicsDriver: .dxvkMoltenVK,
            resolution: .w720p,
            memoryCapMB: 3072,
            box64DynarecBigBlock: 1,
            enableESync: true,
            enableDXVKHud: true,
            windowsVersion: "win10",
            bridgeDisplayURL: "http://127.0.0.1:6080/vnc.html?autoconnect=1&resize=scale",
            bridgeGamepadWSURL: "ws://127.0.0.1:6081/gamepad",
            customEnvironment: [
                "DISPLAY": ":1",
                "WINEDEBUG": "-all",
                "MESA_GL_VERSION_OVERRIDE": "4.5"
            ],
            createdAt: Date()
        )
    }
}

struct RuntimePackStatus: Equatable {
    let runtimesDirectory: URL
    let hasWineRuntime: Bool
    let hasBox64Runtime: Bool
    let hasMoltenVK: Bool
    let hasRootFS: Bool
    let hasPairingFile: Bool
    let totalBytes: Int64

    var isLocalRuntimeComplete: Bool {
        hasWineRuntime && hasBox64Runtime && hasRootFS
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }
}

struct PEBinaryInfo: Identifiable, Equatable {
    let id = UUID()
    let fileURL: URL
    let fileName: String
    let fileSizeBytes: Int64
    let isValidPE: Bool
    let architecture: String
    let is64Bit: Bool
    let subsystem: String
    let sectionNames: [String]
    let detectedFrameworks: [String]
    let recommendation: String
}
