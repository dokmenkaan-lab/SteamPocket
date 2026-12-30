import Foundation

enum SteamLibraryError: LocalizedError {
    case privateProfile
    case invalidResponse
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .privateProfile:
            return "Steam oyun listeniz gizli görünüyor. Steam Ayarları → Gizlilik → Oyun Detayları'nı 'Herkese Açık' yapın veya Steam Web API Anahtarı ekleyin."
        case .invalidResponse:
            return "Steam kütüphane yanıtı işlenemedi."
        case .networkError(let msg):
            return "Steam kütüphanesi alınamadı: \(msg)"
        }
    }
}

final class SteamLibraryService {
    /// Fetches the user's owned Steam games using Steam Web API when an API key is available,
    /// falling back automatically to the keyless Steam Community public XML games feed.
    func fetchOwnedGames(steamID64: String, apiKey: String?) async throws -> [SteamGame] {
        if let key = apiKey, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            do {
                let apiGames = try await fetchOwnedGamesViaWebAPI(steamID64: steamID64, apiKey: key)
                if !apiGames.isEmpty {
                    return apiGames
                }
            } catch {
                // Fall back to Community XML if API key fails or is restricted
            }
        }
        return try await fetchOwnedGamesViaCommunityXML(steamID64: steamID64)
    }

    func fetchStoreDetails(appID: Int) async -> SteamStoreDetails? {
        guard appID > 0,
              let url = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(appID)&l=turkish") else {
            return nil
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let appNode = root["\(appID)"] as? [String: Any],
                  let success = appNode["success"] as? Bool, success,
                  let info = appNode["data"] as? [String: Any] else {
                return nil
            }

            let name = info["name"] as? String ?? "Steam App #\(appID)"
            let shortDescription = (info["short_description"] as? String ?? "")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&amp;", with: "&")
            let headerImage = info["header_image"] as? String
            let developers = info["developers"] as? [String] ?? []
            let genresArray = info["genres"] as? [[String: Any]] ?? []
            let genres = genresArray.compactMap { $0["description"] as? String }
            let platforms = info["platforms"] as? [String: Bool] ?? [:]

            var minReq: String?
            if let pcReq = info["pc_requirements"] as? [String: Any],
               let rawMin = pcReq["minimum"] as? String {
                minReq = rawMin.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                    .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }

            return SteamStoreDetails(
                appID: appID,
                name: name,
                shortDescription: shortDescription,
                headerImage: headerImage,
                developers: developers,
                genres: genres,
                supportsWindows: platforms["windows"] ?? true,
                supportsLinux: platforms["linux"] ?? false,
                supportsMac: platforms["mac"] ?? false,
                pcRequirementsMinText: minReq
            )
        } catch {
            return nil
        }
    }

    // MARK: - Web API

    private func fetchOwnedGamesViaWebAPI(steamID64: String, apiKey: String) async throws -> [SteamGame] {
        var components = URLComponents(string: "https://api.steampowered.com/IPlayerService/GetOwnedGames/v1/")!
        components.queryItems = [
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "steamid", value: steamID64),
            URLQueryItem(name: "include_appinfo", value: "true"),
            URLQueryItem(name: "include_played_free_games", value: "true"),
            URLQueryItem(name: "format", value: "json")
        ]

        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let decoded = try JSONDecoder().decode(OwnedGamesAPIResponse.self, from: data)
        guard let rawGames = decoded.response.games else {
            throw SteamLibraryError.privateProfile
        }

        return rawGames
            .map { item in
                SteamGame(
                    appID: item.appid,
                    name: item.name ?? "App \(item.appid)",
                    playtimeForeverMinutes: item.playtime_forever,
                    playtimeRecentMinutes: item.playtime_2weeks,
                    headerImageURL: nil,
                    capsuleImageURL: nil,
                    iconHash: item.img_icon_url,
                    isCustomLocalGame: false,
                    localExecutablePath: nil,
                    assignedContainerID: nil,
                    launchArguments: "",
                    compatibility: Self.heuristicCompatibility(appID: item.appid, title: item.name ?? "")
                )
            }
            .sorted { $0.playtimeForeverMinutes > $1.playtimeForeverMinutes }
    }

    // MARK: - Keyless Steam Community XML

    private func fetchOwnedGamesViaCommunityXML(steamID64: String) async throws -> [SteamGame] {
        guard let url = URL(string: "https://steamcommunity.com/profiles/\(steamID64)/games?tab=all&xml=1") else {
            throw SteamLibraryError.invalidResponse
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(from: url)
        } catch {
            throw SteamLibraryError.networkError(error.localizedDescription)
        }

        if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
            throw SteamLibraryError.networkError("HTTP \(http.statusCode)")
        }

        let parsed = SteamGamesXMLParser.parse(data: data)
        if parsed.errorMessage != nil && parsed.games.isEmpty {
            throw SteamLibraryError.privateProfile
        }
        if parsed.games.isEmpty {
            throw SteamLibraryError.privateProfile
        }

        return parsed.games.sorted { $0.playtimeForeverMinutes > $1.playtimeForeverMinutes }
    }

    static func heuristicCompatibility(appID: Int, title: String) -> CompatibilityTier {
        let lower = title.lowercased()
        let knownLightIDs: Set<Int> = [
            413150,  // Stardew Valley
            105600,  // Terraria
            367520,  // Hollow Knight
            504230,  // Celeste
            391540,  // Undertale
            1145360, // Hades
            1794680, // Vampire Survivors
            2379780, // Balatro
            646570,  // Slay the Spire
            250900,  // Binding of Isaac
            400,     // Portal
            220,     // Half-Life 2
            70       // Half-Life
        ]
        if knownLightIDs.contains(appID) {
            return .lightweight
        }
        let antiCheatTitles = ["counter-strike 2", "pubg", "rust", "apex legends", "valorant", "rainbow six", "destiny 2", "fortnite", "fc 25", "fc 26", "dead by daylight", "elden ring"]
        if antiCheatTitles.contains(where: { lower.contains($0) }) {
            return .restricted
        }
        let lightKeywords = ["pixel", "retro", "classic", "survivors", "card", "chess", "solitaire", "maker", "2d", "pocket", "mini"]
        if lightKeywords.contains(where: { lower.contains($0) }) {
            return .lightweight
        }
        return .jitRequired
    }
}

private struct OwnedGamesAPIResponse: Decodable {
    struct Inner: Decodable {
        struct GameItem: Decodable {
            let appid: Int
            let name: String?
            let playtime_forever: Int
            let playtime_2weeks: Int?
            let img_icon_url: String?
        }
        let game_count: Int?
        let games: [GameItem]?
    }
    let response: Inner
}

private final class SteamGamesXMLParser: NSObject, XMLParserDelegate {
    struct Result {
        var games: [SteamGame] = []
        var errorMessage: String?
    }

    private var result = Result()
    private var inGame = false
    private var currentElement = ""
    private var currentText = ""

    private var appID: Int = 0
    private var name: String = ""
    private var logoURL: String?
    private var hoursOnRecord: Double = 0
    private var hoursLast2Weeks: Double?

    static func parse(data: Data) -> Result {
        let delegate = SteamGamesXMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.result
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        currentText = ""
        if elementName == "game" {
            inGame = true
            appID = 0
            name = ""
            logoURL = nil
            hoursOnRecord = 0
            hoursLast2Weeks = nil
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let text = currentText.trimmingCharacters(in: .whitespacesAndNewlines)

        if elementName == "error" && !text.isEmpty {
            result.errorMessage = text
        }

        if inGame {
            switch elementName {
            case "appID":
                appID = Int(text) ?? 0
            case "name":
                name = text
            case "logo":
                logoURL = text.isEmpty ? nil : text
            case "hoursOnRecord":
                let normalized = text.replacingOccurrences(of: ",", with: "")
                hoursOnRecord = Double(normalized) ?? 0
            case "hoursLast2Weeks":
                let normalized = text.replacingOccurrences(of: ",", with: "")
                hoursLast2Weeks = Double(normalized)
            case "game":
                if appID > 0 && !name.isEmpty {
                    let game = SteamGame(
                        appID: appID,
                        name: name,
                        playtimeForeverMinutes: Int(hoursOnRecord * 60.0),
                        playtimeRecentMinutes: hoursLast2Weeks.map { Int($0 * 60.0) },
                        headerImageURL: logoURL,
                        capsuleImageURL: nil,
                        iconHash: nil,
                        isCustomLocalGame: false,
                        localExecutablePath: nil,
                        assignedContainerID: nil,
                        launchArguments: "",
                        compatibility: SteamLibraryService.heuristicCompatibility(appID: appID, title: name)
                    )
                    result.games.append(game)
                }
                inGame = false
            default:
                break
            }
        }
        currentElement = ""
        currentText = ""
    }
}
