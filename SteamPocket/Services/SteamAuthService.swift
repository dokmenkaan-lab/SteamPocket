import Foundation

enum SteamAuthError: LocalizedError {
    case invalidInput
    case invalidOpenIDCallback
    case openIDVerificationFailed
    case vanityResolutionFailed(String)
    case networkFailure(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput:
            return "Geçerli bir Steam profil linki, kullanıcı adı veya 17 haneli SteamID64 girin."
        case .invalidOpenIDCallback:
            return "Steam OpenID yanıtından SteamID64 okunamadı."
        case .openIDVerificationFailed:
            return "Steam OpenID imza doğrulaması başarısız oldu. Lütfen tekrar giriş yapın."
        case .vanityResolutionFailed(let name):
            return "'\(name)' profili bulunamadı veya gizli. 17 haneli SteamID64 ile deneyin."
        case .networkFailure(let detail):
            return "Steam sunucularına bağlanılamadı: \(detail)"
        }
    }
}

final class SteamAuthService {
    static let callbackHost = "steampocket.local"
    static let callbackURLString = "https://steampocket.local/auth/callback"
    static let realmURLString = "https://steampocket.local"

    /// Builds the official Steam OpenID 2.0 authentication URL.
    func buildOpenIDLoginURL() -> URL {
        var components = URLComponents(string: "https://steamcommunity.com/openid/login")!
        components.queryItems = [
            URLQueryItem(name: "openid.ns", value: "http://specs.openid.net/auth/2.0"),
            URLQueryItem(name: "openid.mode", value: "checkid_setup"),
            URLQueryItem(name: "openid.return_to", value: Self.callbackURLString),
            URLQueryItem(name: "openid.realm", value: Self.realmURLString),
            URLQueryItem(name: "openid.identity", value: "http://specs.openid.net/auth/2.0/identifier_select"),
            URLQueryItem(name: "openid.claimed_id", value: "http://specs.openid.net/auth/2.0/identifier_select")
        ]
        return components.url!
    }

    /// Parses the intercepted OpenID redirect URL, verifies the assertion with Steam, and returns SteamID64.
    func verifyAndExtractSteamID(from callbackURL: URL) async throws -> String {
        guard let components = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems else {
            throw SteamAuthError.invalidOpenIDCallback
        }

        let params = Dictionary(
            queryItems.compactMap { item -> (String, String)? in
                guard let value = item.value else { return nil }
                return (item.name, value)
            },
            uniquingKeysWith: { _, latest in latest }
        )

        guard let claimedID = params["openid.claimed_id"],
              let steamID64 = extractSteamID64(fromClaimedID: claimedID) else {
            throw SteamAuthError.invalidOpenIDCallback
        }

        // Verify signature directly against Steam's OpenID endpoint (openid.mode = check_authentication)
        var verifyBodyItems: [URLQueryItem] = []
        for (key, value) in params where key.hasPrefix("openid.") {
            if key == "openid.mode" {
                verifyBodyItems.append(URLQueryItem(name: key, value: "check_authentication"))
            } else {
                verifyBodyItems.append(URLQueryItem(name: key, value: value))
            }
        }

        var bodyComponents = URLComponents()
        bodyComponents.queryItems = verifyBodyItems

        var request = URLRequest(url: URL(string: "https://steamcommunity.com/openid/login")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyComponents.percentEncodedQuery?.data(using: .utf8)
        request.timeoutInterval = 15

        let (data, _) = try await URLSession.shared.data(for: request)
        let responseText = String(data: data, encoding: .utf8) ?? ""
        guard responseText.contains("is_valid:true") else {
            throw SteamAuthError.openIDVerificationFailed
        }

        return steamID64
    }

    /// Accepts a SteamID64, full Steam profile URL, or custom vanity name and resolves it to a SteamAccount.
    func resolveAccount(from rawInput: String, apiKey: String?) async throws -> SteamAccount {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SteamAuthError.invalidInput
        }

        let steamID64: String
        if let directID = parseDirectSteamID64(trimmed) {
            steamID64 = directID
        } else {
            let vanity = extractVanityName(from: trimmed)
            guard !vanity.isEmpty else {
                throw SteamAuthError.invalidInput
            }
            steamID64 = try await resolveVanityURL(vanity, apiKey: apiKey)
        }

        return try await fetchProfileSummary(steamID64: steamID64, apiKey: apiKey, authMethod: (apiKey?.isEmpty == false) ? .webAPI : .profileLookup)
    }

    /// Fetches display name and avatar using either Steam Web API (if key provided) or Steam Community public XML.
    func fetchProfileSummary(steamID64: String, apiKey: String?, authMethod: SteamAccount.AuthMethod) async throws -> SteamAccount {
        if let key = apiKey, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let apiAccount = try? await fetchProfileViaWebAPI(steamID64: steamID64, apiKey: key, authMethod: authMethod) {
                return apiAccount
            }
        }

        // Keyless fallback via Steam Community Profile XML
        guard let xmlURL = URL(string: "https://steamcommunity.com/profiles/\(steamID64)/?xml=1") else {
            throw SteamAuthError.invalidInput
        }

        do {
            let (data, _) = try await URLSession.shared.data(from: xmlURL)
            let parsed = SteamProfileXMLParser.parse(data: data)
            return SteamAccount(
                steamID64: parsed.steamID64 ?? steamID64,
                personaName: parsed.personaName ?? "Steam Oyuncusu (\(steamID64.suffix(4)))",
                avatarURL: parsed.avatarFull,
                profileURL: "https://steamcommunity.com/profiles/\(steamID64)",
                authMethod: authMethod,
                connectedAt: Date()
            )
        } catch {
            return SteamAccount(
                steamID64: steamID64,
                personaName: "Steam Oyuncusu (\(steamID64.suffix(4)))",
                avatarURL: nil,
                profileURL: "https://steamcommunity.com/profiles/\(steamID64)",
                authMethod: authMethod,
                connectedAt: Date()
            )
        }
    }

    // MARK: - Private Helpers

    private func fetchProfileViaWebAPI(steamID64: String, apiKey: String, authMethod: SteamAccount.AuthMethod) async throws -> SteamAccount {
        var components = URLComponents(string: "https://api.steampowered.com/ISteamUser/GetPlayerSummaries/v2/")!
        components.queryItems = [
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "steamids", value: steamID64)
        ]

        let (data, _) = try await URLSession.shared.data(from: components.url!)
        let decoded = try JSONDecoder().decode(PlayerSummariesResponse.self, from: data)
        guard let player = decoded.response.players.first else {
            throw SteamAuthError.invalidInput
        }

        return SteamAccount(
            steamID64: player.steamid,
            personaName: player.personaname,
            avatarURL: player.avatarfull,
            profileURL: player.profileurl ?? "https://steamcommunity.com/profiles/\(player.steamid)",
            authMethod: authMethod,
            connectedAt: Date()
        )
    }

    private func resolveVanityURL(_ vanity: String, apiKey: String?) async throws -> String {
        if let key = apiKey, !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var components = URLComponents(string: "https://api.steampowered.com/ISteamUser/ResolveVanityURL/v1/")!
            components.queryItems = [
                URLQueryItem(name: "key", value: key),
                URLQueryItem(name: "vanityurl", value: vanity)
            ]
            if let (data, _) = try? await URLSession.shared.data(from: components.url!),
               let decoded = try? JSONDecoder().decode(VanityResponse.self, from: data),
               decoded.response.success == 1,
               let id = decoded.response.steamid {
                return id
            }
        }

        guard let encoded = vanity.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://steamcommunity.com/id/\(encoded)/?xml=1") else {
            throw SteamAuthError.vanityResolutionFailed(vanity)
        }

        let (data, _) = try await URLSession.shared.data(from: url)
        let parsed = SteamProfileXMLParser.parse(data: data)
        guard let steamID64 = parsed.steamID64, steamID64.count == 17 else {
            throw SteamAuthError.vanityResolutionFailed(vanity)
        }
        return steamID64
    }

    private func extractSteamID64(fromClaimedID claimedID: String) -> String? {
        let digits = claimedID.split(separator: "/").last.map(String.init) ?? ""
        return parseDirectSteamID64(digits)
    }

    private func parseDirectSteamID64(_ input: String) -> String? {
        if input.count == 17, input.allSatisfy({ $0.isNumber }), input.hasPrefix("7656") {
            return input
        }
        if let range = input.range(of: "steamcommunity.com/profiles/") {
            let tail = String(input[range.upperBound...])
            let candidate = tail.split(separator: "/").first.map(String.init) ?? ""
            if candidate.count == 17, candidate.allSatisfy({ $0.isNumber }) {
                return candidate
            }
        }
        return nil
    }

    private func extractVanityName(from input: String) -> String {
        if let range = input.range(of: "steamcommunity.com/id/") {
            let tail = String(input[range.upperBound...])
            return tail.split(separator: "/").first.map(String.init) ?? ""
        }
        return input.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }
}

private struct PlayerSummariesResponse: Decodable {
    struct Inner: Decodable {
        struct Player: Decodable {
            let steamid: String
            let personaname: String
            let avatarfull: String?
            let profileurl: String?
        }
        let players: [Player]
    }
    let response: Inner
}

private struct VanityResponse: Decodable {
    struct Inner: Decodable {
        let success: Int
        let steamid: String?
    }
    let response: Inner
}

// MARK: - Lightweight Steam Community Profile XML Parser

private final class SteamProfileXMLParser: NSObject, XMLParserDelegate {
    struct Result {
        var steamID64: String?
        var personaName: String?
        var avatarFull: String?
    }

    private var currentElement = ""
    private var currentText = ""
    private var result = Result()

    static func parse(data: Data) -> Result {
        let handler = SteamProfileXMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = handler
        parser.parse()
        return handler.result
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        currentElement = elementName
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        switch elementName {
        case "steamID64":
            if result.steamID64 == nil, !trimmed.isEmpty { result.steamID64 = trimmed }
        case "steamID":
            if result.personaName == nil, !trimmed.isEmpty { result.personaName = trimmed }
        case "avatarFull":
            if result.avatarFull == nil, !trimmed.isEmpty { result.avatarFull = trimmed }
        default:
            break
        }
        currentElement = ""
        currentText = ""
    }
}
