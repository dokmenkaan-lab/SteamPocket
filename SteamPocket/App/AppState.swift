import Foundation
import SwiftUI

struct ActiveGameSession: Identifiable {
    let id = UUID()
    let game: SteamGame
    let container: WineContainer
    let peInfo: PEBinaryInfo?
}

@MainActor
final class AppState: ObservableObject {
    @Published var account: SteamAccount?
    @Published var games: [SteamGame] = []
    @Published var isSyncingLibrary = false
    @Published var libraryError: String?
    @Published var steamAPIKey: String = ""
    @Published var activeSession: ActiveGameSession?
    @Published var selectedTab: Int = 0

    let authService = SteamAuthService()
    let libraryService = SteamLibraryService()
    let jitManager = JITManager()
    let containerManager = ContainerManager()
    let gamepadManager = GamepadManager()

    private let accountKey = "sp_saved_steam_account_v1"
    private let gamesKey = "sp_saved_steam_games_v1"
    private let apiKeyKeychainKey = "steam_web_api_key"

    init() {
        // Configure generous cover art cache for smooth Steam library scrolling
        URLCache.shared = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 128 * 1024 * 1024,
            diskPath: "SteamPocketArtworkCache"
        )
        self.steamAPIKey = KeychainService.shared.load(forKey: apiKeyKeychainKey) ?? ""
        loadPersistedState()
    }

    func saveAPIKey(_ newKey: String) {
        let trimmed = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        steamAPIKey = trimmed
        if trimmed.isEmpty {
            KeychainService.shared.delete(forKey: apiKeyKeychainKey)
        } else {
            KeychainService.shared.save(trimmed, forKey: apiKeyKeychainKey)
        }
    }

    func completeOpenIDLogin(callbackURL: URL) async throws {
        let steamID64 = try await authService.verifyAndExtractSteamID(from: callbackURL)
        let profile = try await authService.fetchProfileSummary(
            steamID64: steamID64,
            apiKey: steamAPIKey.isEmpty ? nil : steamAPIKey,
            authMethod: .openID
        )
        self.account = profile
        persistAccount()
        await syncLibrary()
    }

    func connectWithProfileInput(_ input: String, optionalAPIKey: String) async throws {
        if !optionalAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            saveAPIKey(optionalAPIKey)
        }
        let profile = try await authService.resolveAccount(
            from: input,
            apiKey: steamAPIKey.isEmpty ? nil : steamAPIKey
        )
        self.account = profile
        persistAccount()
        await syncLibrary()
    }

    func signOut() {
        account = nil
        libraryError = nil
        games.removeAll { !$0.isCustomLocalGame }
        UserDefaults.standard.removeObject(forKey: accountKey)
        persistGames()
    }

    func syncLibrary() async {
        guard let account else { return }
        isSyncingLibrary = true
        libraryError = nil
        defer { isSyncingLibrary = false }

        do {
            let fetched = try await libraryService.fetchOwnedGames(
                steamID64: account.steamID64,
                apiKey: steamAPIKey.isEmpty ? nil : steamAPIKey
            )

            let existingByID = Dictionary(uniqueKeysWithValues: games.map { ($0.appID, $0) })
            let customGames = games.filter { $0.isCustomLocalGame }

            var merged: [SteamGame] = fetched.map { incoming in
                var item = incoming
                if let prev = existingByID[incoming.appID] {
                    item.localExecutablePath = prev.localExecutablePath
                    item.assignedContainerID = prev.assignedContainerID
                    item.launchArguments = prev.launchArguments
                    if prev.compatibility != .unknown {
                        item.compatibility = prev.compatibility
                    }
                }
                return item
            }
            merged.insert(contentsOf: customGames, at: 0)
            games = merged
            persistGames()
        } catch {
            libraryError = error.localizedDescription
        }
    }

    func addSteamGameByAppID(_ appID: Int) async -> Bool {
        guard appID > 0 else { return false }
        let details = await libraryService.fetchStoreDetails(appID: appID)
        let title = details?.name ?? "Steam App #\(appID)"
        let tier = details?.inferredCompatibility() ?? SteamLibraryService.heuristicCompatibility(appID: appID, title: title)

        let game = SteamGame(
            appID: appID,
            name: title,
            playtimeForeverMinutes: 0,
            playtimeRecentMinutes: nil,
            headerImageURL: details?.headerImage,
            capsuleImageURL: nil,
            iconHash: nil,
            isCustomLocalGame: true,
            localExecutablePath: nil,
            assignedContainerID: containerManager.containers.first?.id,
            launchArguments: "",
            compatibility: tier
        )
        updateGame(game)
        return true
    }

    func updateGame(_ updated: SteamGame) {
        if let idx = games.firstIndex(where: { $0.appID == updated.appID }) {
            games[idx] = updated
        } else {
            games.insert(updated, at: 0)
        }
        persistGames()
    }

    func addCustomLocalGame(from importedURL: URL) {
        let pe = PEBinaryInspector.inspect(url: importedURL)
        let syntheticID = -abs(importedURL.lastPathComponent.hashValue % 1_000_000 + 100)
        let baseName = importedURL.deletingPathExtension().lastPathComponent
        let tier: CompatibilityTier = {
            if pe.detectedFrameworks.contains("Easy Anti-Cheat") || pe.detectedFrameworks.contains("BattlEye Anti-Cheat") {
                return .restricted
            }
            return pe.isValidPE ? .jitRequired : .unknown
        }()

        let game = SteamGame(
            appID: syntheticID,
            name: baseName,
            playtimeForeverMinutes: 0,
            playtimeRecentMinutes: nil,
            headerImageURL: nil,
            capsuleImageURL: nil,
            iconHash: nil,
            isCustomLocalGame: true,
            localExecutablePath: importedURL.path,
            assignedContainerID: containerManager.containers.first?.id,
            launchArguments: "",
            compatibility: tier
        )
        updateGame(game)
    }

    func container(for game: SteamGame) -> WineContainer {
        if let assignedID = game.assignedContainerID,
           let match = containerManager.containers.first(where: { $0.id == assignedID }) {
            return match
        }
        return containerManager.containers.first ?? WineContainer.defaultWineContainer()
    }

    func launchGame(_ game: SteamGame) {
        let selectedContainer = container(for: game)
        containerManager.materializeContainerFiles(selectedContainer, forGame: game)
        jitManager.refresh()

        var peInfo: PEBinaryInfo?
        if let path = game.localExecutablePath, FileManager.default.fileExists(atPath: path) {
            peInfo = PEBinaryInspector.inspect(url: URL(fileURLWithPath: path))
        }

        activeSession = ActiveGameSession(
            game: game,
            container: selectedContainer,
            peInfo: peInfo
        )
    }

    private func loadPersistedState() {
        if let data = UserDefaults.standard.data(forKey: accountKey),
           let savedAccount = try? JSONDecoder().decode(SteamAccount.self, from: data) {
            account = savedAccount
        }
        if let data = UserDefaults.standard.data(forKey: gamesKey),
           let savedGames = try? JSONDecoder().decode([SteamGame].self, from: data) {
            games = savedGames
        }
    }

    private func persistAccount() {
        if let account, let data = try? JSONEncoder().encode(account) {
            UserDefaults.standard.set(data, forKey: accountKey)
        }
    }

    private func persistGames() {
        if let data = try? JSONEncoder().encode(games) {
            UserDefaults.standard.set(data, forKey: gamesKey)
        }
    }
}
