import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var jitManager: JITManager
    @EnvironmentObject var containerManager: ContainerManager

    @State private var searchText = ""
    @State private var filter: LibraryFilter = .all
    @State private var showSteamLogin = false
    @State private var selectedGame: SteamGame?
    @State private var showExeImporter = false
    @State private var importError: String?

    enum LibraryFilter: String, CaseIterable {
        case all = "Tümü"
        case lightweight = "Yüksek Uyum"
        case localInstalled = "Yerel .exe"
    }

    private var filteredGames: [SteamGame] {
        appState.games.filter { game in
            let matchesQuery = searchText.isEmpty || game.name.localizedCaseInsensitiveContains(searchText)
            let matchesFilter: Bool
            switch filter {
            case .all:
                matchesFilter = true
            case .lightweight:
                matchesFilter = game.compatibility == .lightweight
            case .localInstalled:
                matchesFilter = game.hasLocalBinary || game.isCustomLocalGame
            }
            return matchesQuery && matchesFilter
        }
    }

    private let gridColumns = [
        GridItem(.adaptive(minimum: 150, maximum: 210), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                SPTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        statusHeaderCard

                        if appState.account == nil {
                            connectSteamHeroCard
                        }

                        if let err = appState.libraryError {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "exclamationmark.circle.fill")
                                    .foregroundColor(SPTheme.warning)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Steam Kütüphanesi Uyarısı")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(SPTheme.warning)
                                    Text(err)
                                        .font(.caption)
                                        .foregroundColor(SPTheme.textPrimary)
                                }
                                Spacer()
                            }
                            .padding(12)
                            .spCard()
                            .padding(.horizontal)
                        }

                        if let importError {
                            Text(importError)
                                .font(.caption)
                                .foregroundColor(SPTheme.danger)
                                .padding(.horizontal)
                        }

                        // Filter bar
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(LibraryFilter.allCases, id: \.self) { item in
                                    Button {
                                        filter = item
                                    } label: {
                                        Text(item.rawValue)
                                            .font(.caption.weight(.semibold))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 8)
                                            .background(filter == item ? SPTheme.accent : SPTheme.surface)
                                            .foregroundColor(filter == item ? .black : SPTheme.textPrimary)
                                            .clipShape(Capsule())
                                    }
                                }

                                Button {
                                    showExeImporter = true
                                } label: {
                                    Label("Yerel .exe Ekle", systemImage: "plus.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .background(SPTheme.surfaceElevated)
                                        .foregroundColor(SPTheme.accent)
                                        .clipShape(Capsule())
                                }
                            }
                            .padding(.horizontal)
                        }

                        if appState.isSyncingLibrary {
                            VStack(spacing: 12) {
                                ProgressView()
                                    .tint(SPTheme.accent)
                                Text("Steam kütüphaneniz senkronize ediliyor...")
                                    .font(.subheadline)
                                    .foregroundColor(SPTheme.textSecondary)
                            }
                            .padding(.vertical, 40)
                        } else if filteredGames.isEmpty {
                            emptyLibraryState
                        } else {
                            LazyVGrid(columns: gridColumns, spacing: 14) {
                                ForEach(filteredGames) { game in
                                    GameCardView(game: game)
                                        .onTapGesture {
                                            selectedGame = game
                                        }
                                }
                            }
                            .padding(.horizontal)
                        }
                    }
                    .padding(.vertical, 12)
                }
                .refreshable {
                    jitManager.refresh()
                    await appState.syncLibrary()
                }
            }
            .navigationTitle("SteamPocket")
            .searchable(text: $searchText, prompt: "Oyun ara...")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSteamLogin = true
                    } label: {
                        Image(systemName: appState.account == nil ? "person.crop.circle.badge.plus" : "person.crop.circle.fill")
                            .foregroundColor(SPTheme.accent)
                    }
                }
            }
            .sheet(isPresented: $showSteamLogin) {
                SteamLoginSheet()
            }
            .sheet(item: $selectedGame) { game in
                GameDetailSheet(game: game)
            }
            .fileImporter(
                isPresented: $showExeImporter,
                allowedContentTypes: [.data, .item],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let first = urls.first {
                        do {
                            let dest = try containerManager.importGameExecutable(from: first)
                            appState.addCustomLocalGame(from: dest)
                            importError = nil
                        } catch {
                            importError = "Dosya aktarılamadı: \(error.localizedDescription)"
                        }
                    }
                case .failure(let err):
                    importError = err.localizedDescription
                }
            }
        }
    }

    private var statusHeaderCard: some View {
        HStack(spacing: 12) {
            if let account = appState.account {
                AsyncImage(url: account.avatarURL.flatMap(URL.init)) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Image(systemName: "person.crop.square.fill")
                            .resizable()
                            .scaledToFit()
                            .foregroundColor(SPTheme.accent)
                    }
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text(account.personaName)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(SPTheme.textPrimary)
                        .lineLimit(1)
                    Text("\(appState.games.count) oyun • \(account.authMethod.rawValue)")
                        .font(.caption)
                        .foregroundColor(SPTheme.textSecondary)
                }
            } else {
                Image(systemName: "gamecontroller.fill")
                    .font(.title2)
                    .foregroundColor(SPTheme.accent)
                    .frame(width: 44, height: 44)
                    .background(SPTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Steam Hesabı Bağlı Değil")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(SPTheme.textPrimary)
                    Text("OpenID veya SteamID64 ile bağlanın")
                        .font(.caption)
                        .foregroundColor(SPTheme.textSecondary)
                }
            }

            Spacer()

            Button {
                appState.selectedTab = 1
            } label: {
                StatusBadge(
                    text: jitManager.snapshot.isJITEnabled ? "JIT Aktif" : "JIT Kapalı",
                    color: jitManager.snapshot.isJITEnabled ? SPTheme.success : SPTheme.warning,
                    icon: jitManager.snapshot.isJITEnabled ? "bolt.fill" : "bolt.slash"
                )
            }
        }
        .padding(12)
        .spCard()
        .padding(.horizontal)
    }

    private var connectSteamHeroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "cloud.fill")
                    .foregroundColor(SPTheme.accent)
                Text("Steam Hesabına Bağlan")
                    .font(.headline)
                    .foregroundColor(SPTheme.textPrimary)
            }

            Text("Resmi Steam OpenID ile giriş yapın veya Steam profil bağlantınızı girin. Oyun kütüphaneniz, oynama süreleriniz ve yerel iOS JIT/Wine uyumluluk tahminleri anında yüklensin.")
                .font(.caption)
                .foregroundColor(SPTheme.textSecondary)

            Button {
                showSteamLogin = true
            } label: {
                HStack {
                    Image(systemName: "person.badge.key.fill")
                    Text("Steam ile Giriş Yap")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(SPTheme.accent)
                .foregroundColor(.black)
                .cornerRadius(11)
            }
        }
        .padding(16)
        .spCard(elevated: true)
        .padding(.horizontal)
    }

    private var emptyLibraryState: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 38))
                .foregroundColor(SPTheme.textSecondary)
            Text("Gösterilecek oyun yok")
                .font(.headline)
                .foregroundColor(SPTheme.textPrimary)
            Text("Steam hesabınızı bağlayın veya Dosyalar üzerinden yerel bir Windows .exe dosyası ekleyin.")
                .font(.caption)
                .foregroundColor(SPTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
        .padding(.vertical, 40)
    }
}

private struct GameCardView: View {
    let game: SteamGame

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                AsyncImage(url: game.resolvedCapsuleURL ?? game.resolvedHeaderURL) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable().scaledToFill()
                    default:
                        ZStack {
                            SPTheme.surfaceElevated
                            VStack(spacing: 6) {
                                Image(systemName: game.isCustomLocalGame ? "doc.badge.gearshape" : "gamecontroller.fill")
                                    .font(.title2)
                                    .foregroundColor(SPTheme.accent)
                                Text(game.name)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(SPTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(2)
                                    .padding(.horizontal, 8)
                            }
                        }
                    }
                }
                .frame(height: 190)
                .clipped()

                StatusBadge(
                    text: game.hasLocalBinary ? "Yerel Hazır" : game.compatibility.shortLabel,
                    color: game.hasLocalBinary ? SPTheme.accent : game.compatibility.badgeColor,
                    icon: game.hasLocalBinary ? "internaldrive.fill" : game.compatibility.systemImage
                )
                .padding(8)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(game.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(SPTheme.textPrimary)
                    .lineLimit(1)

                HStack {
                    Text(game.formattedPlaytime)
                        .font(.caption2)
                        .foregroundColor(SPTheme.textSecondary)
                    Spacer()
                    if game.appID > 0 {
                        Text("#\(game.appID)")
                            .font(.caption2.monospaced())
                            .foregroundColor(SPTheme.textSecondary.opacity(0.75))
                    }
                }
            }
            .padding(10)
        }
        .spCard(cornerRadius: 14)
    }
}
