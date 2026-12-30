import Foundation
import SwiftUI

struct SteamAccount: Codable, Equatable {
    let steamID64: String
    var personaName: String
    var avatarURL: String?
    var profileURL: String
    var authMethod: AuthMethod
    var connectedAt: Date

    enum AuthMethod: String, Codable {
        case openID = "Steam OpenID"
        case profileLookup = "Profil / SteamID64"
        case webAPI = "Steam Web API"
    }
}

enum CompatibilityTier: String, Codable, CaseIterable {
    case lightweight = "Hafif / 2D (Yüksek Uyum)"
    case jitRequired = "Orta / DX9-11 (JIT Gerekli)"
    case restricted = "Ağır / Anti-Cheat (Kısıtlı)"
    case unknown = "Analiz Bekliyor"

    var shortLabel: String {
        switch self {
        case .lightweight: return "Yüksek Uyum"
        case .jitRequired: return "JIT Gerekli"
        case .restricted: return "Ağır / Kısıtlı"
        case .unknown: return "Bilinmiyor"
        }
    }

    var badgeColor: Color {
        switch self {
        case .lightweight: return SPTheme.success
        case .jitRequired: return SPTheme.warning
        case .restricted: return SPTheme.danger
        case .unknown: return SPTheme.textSecondary
        }
    }

    var systemImage: String {
        switch self {
        case .lightweight: return "checkmark.seal.fill"
        case .jitRequired: return "bolt.fill"
        case .restricted: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle"
        }
    }
}

struct SteamGame: Identifiable, Codable, Hashable {
    let appID: Int
    var name: String
    var playtimeForeverMinutes: Int
    var playtimeRecentMinutes: Int?
    var headerImageURL: String?
    var capsuleImageURL: String?
    var iconHash: String?
    var isCustomLocalGame: Bool
    var localExecutablePath: String?
    var assignedContainerID: UUID?
    var launchArguments: String
    var compatibility: CompatibilityTier

    var id: Int { appID }

    var resolvedCapsuleURL: URL? {
        if let custom = capsuleImageURL, let url = URL(string: custom) {
            return url
        }
        guard appID > 0 else { return nil }
        return URL(string: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(appID)/library_600x900_2x.jpg")
    }

    var resolvedHeaderURL: URL? {
        if let custom = headerImageURL, let url = URL(string: custom) {
            return url
        }
        guard appID > 0 else { return nil }
        return URL(string: "https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/\(appID)/header.jpg")
    }

    var formattedPlaytime: String {
        if playtimeForeverMinutes <= 0 {
            return "Henüz oynanmadı"
        }
        let hours = Double(playtimeForeverMinutes) / 60.0
        if hours < 1.0 {
            return "\(playtimeForeverMinutes) dk"
        }
        return String(format: "%.1f saat", hours)
    }

    var hasLocalBinary: Bool {
        guard let path = localExecutablePath, !path.isEmpty else { return false }
        return FileManager.default.fileExists(atPath: path)
    }
}

struct SteamStoreDetails: Codable {
    let appID: Int
    let name: String
    let shortDescription: String
    let headerImage: String?
    let developers: [String]
    let genres: [String]
    let supportsWindows: Bool
    let supportsLinux: Bool
    let supportsMac: Bool
    let pcRequirementsMinText: String?

    func inferredCompatibility() -> CompatibilityTier {
        let lowerDesc = (shortDescription + " " + (pcRequirementsMinText ?? "") + " " + genres.joined(separator: " ")).lowercased()
        let antiCheatHints = ["easy anti-cheat", "battleye", "vanguard", "ricochet", "denuvo", "kernel-level", "anti-cheat"]
        if antiCheatHints.contains(where: { lowerDesc.contains($0) }) {
            return .restricted
        }
        let heavyHints = ["rtx", "directx 12", "dx12", "16 gb ram", "32 gb ram", "vulkan 1.3", "gtx 1080", "rx 6700"]
        if heavyHints.contains(where: { lowerDesc.contains($0) }) {
            return .restricted
        }
        let lightHints = ["2d", "pixel", "indie", "visual novel", "rpgmaker", "card", "retro", "2 gb ram", "4 gb ram", "opengl", "directx 9"]
        if lightHints.contains(where: { lowerDesc.contains($0) }) {
            return .lightweight
        }
        return .jitRequired
    }
}
